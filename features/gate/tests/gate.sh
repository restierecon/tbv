#!/bin/bash

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tests/lib.sh
. "$HERE/../../../tests/lib.sh"

fake_mem() { printf 'MemTotal: %s kB\nMemFree: 1 kB\nMemAvailable: %s kB\n' "$1" "$2" > "$hw/proc/meminfo"; }
workers_on() { PATH="$hw/bin:$PATH" TEST_WORKERS_OS="${os:-Linux}" TEST_WORKERS_PROC="$hw/proc" TEST_WORKERS_CGROUP="$hw/cg" "$WORKERS" "$@"; }
gate_in() { (cd "$1" && shift && GATE_WORKERS_DIR="$hw/gates" "$@" "$GATE" "${gate_args[@]}" 2>&1); }

echo "== gate.sh — quiet gate runner =="

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.lint: `true`
- gate.test: echo ok')
status=0
out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^lint PASS" && echo "$out" | grep -q "^types SKIP" \
   && echo "$out" | grep -q "^GATE: PASS"; then
  ok "passing steps report PASS, unconfigured steps SKIP"
else
  bad "passing steps report PASS, unconfigured steps SKIP" "exit $status: $out"
fi
rm -rf "$repo"

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: for i in $(seq 1 500); do echo "noise line $i"; done; echo "AssertionError: boom"; exit 3')
status=0
out=$(cd "$repo" && "$GATE" test 2>&1) || status=$?
lines=$(echo "$out" | wc -l)
if [ "$status" -eq 1 ] && echo "$out" | grep -q "AssertionError: boom" && [ "$lines" -lt 40 ] \
   && [ "$(wc -l < "$repo/.gate/test.log")" -gt 500 ]; then
  ok "failing step prints a short excerpt, keeps the full log on disk"
else
  bad "failing step prints a short excerpt, keeps the full log on disk" "exit $status, $lines lines"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: cat fixture.txt; exit 1')
cp "$REPO/features/context-firewall/tests/fixtures/pytest_fail.out" "$repo/fixture.txt"
git -C "$repo" add fixture.txt && git -C "$repo" commit -qm fixture
out=$(cd "$repo" && "$GATE" test 2>&1)
lines=$(echo "$out" | wc -l)
if echo "$out" | grep -q "^  \[tbv\] test | art-" && echo "$out" | grep -q "1. test_session_refresh" \
   && echo "$out" | grep -q "Passed: 60  Failed: 3  Skipped: 1" && [ "$lines" -le 33 ] && [ -d "$repo/.tbv" ] \
   && ! git -C "$repo" status --porcelain --untracked-files=all | grep -q '\.tbv'; then
  ok "failing test step excerpt goes through the context firewall, store stays out of git"
else
  bad "failing test step excerpt goes through the context firewall, store stays out of git" "$lines lines: $out"
fi
out=$(cd "$repo" && GATE_FIREWALL=0 "$GATE" test 2>&1)
if ! echo "$out" | grep -q "\[tbv\]" && echo "$out" | grep -q "AssertionError"; then
  ok "GATE_FIREWALL=0 keeps the plain grep excerpt"
else
  bad "GATE_FIREWALL=0 keeps the plain grep excerpt" "$out"
fi
out=$(cd "$repo" && GATE_EXCERPT_LINES=8 "$GATE" test 2>&1)
if [ "$(echo "$out" | grep -c '^  ')" -le 8 ] && echo "$out" | grep -q "^  \[tbv\] \(full output\|omitted\)"; then
  ok "firewall excerpt respects GATE_EXCERPT_LINES and keeps the retrieval line"
else
  bad "firewall excerpt respects GATE_EXCERPT_LINES and keeps the retrieval line" "$out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: seq 1 100; exit 1')
out=$(cd "$repo" && "$GATE" test 2>&1)
if echo "$out" | grep -q "  100$" && ! echo "$out" | grep -q "  1$"; then
  ok "falls back to the log tail when no line names the failure"
else
  bad "falls back to the log tail when no line names the failure" "$out"
fi
rm -rf "$repo"

repo=$(make_repo)
status=0
(cd "$repo" && "$GATE" >/dev/null 2>&1) || status=$?
if [ "$status" -eq 1 ]; then ok "fails without vault/project.md"; else bad "fails without vault/project.md" "exit $status"; fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.lint: true')
status=0; out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^test FAIL (no gate.test" && echo "$out" | grep -q "^GATE: FAIL (test)"; then
  ok "a project with no gate.test fails instead of passing on nothing"
else
  bad "a project with no gate.test fails instead of passing on nothing" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: none')
status=0; out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^test SKIP (gate.test: none)"; then
  ok "gate.test: none opts a project with no tests out of the test step"
else
  bad "gate.test: none opts a project with no tests out of the test step" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: echo ok')
status=0; out=$(cd "$repo" && "$GATE" tests 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "unknown step 'tests'"; then
  ok "a misspelled step fails instead of reporting SKIP and PASS"
else
  bad "a misspelled step fails instead of reporting SKIP and PASS" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: echo ok')
echo dirty >> "$repo/file.txt"
status=0; out=$(cd "$repo" && "$GATE" test 2>&1) || status=$?
status_allowed=0; (cd "$repo" && GATE_ALLOW_DIRTY=1 "$GATE" test >/dev/null 2>&1) || status_allowed=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "uncommitted changes" && [ "$status_allowed" -eq 0 ]; then
  ok "a dirty tree fails, so a PASS always describes the SHA it names"
else
  bad "a dirty tree fails, so a PASS always describes the SHA it names" "exit $status/$status_allowed: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: echo ok
- gate.a11y: echo "button#save: color-contrast violation (2.1:1)"; exit 1')
status=0; out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^a11y FAIL" && echo "$out" | grep -q "color-contrast" \
   && echo "$out" | grep -q "^GATE: FAIL (a11y)"; then
  ok "a failing gate.a11y fails the gate and shows the violation"
else
  bad "a failing gate.a11y fails the gate and shows the violation" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: echo ok')
out=$(cd "$repo" && "$GATE" a11y 2>&1)
if echo "$out" | grep -q "^a11y SKIP (no gate.a11y"; then
  ok "a project without gate.a11y skips the a11y step"
else
  bad "a project without gate.a11y skips the a11y step" "$out"
fi
rm -rf "$repo"

echo "== gate.sh — focused runs and the test budget =="
# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: touch full-suite-ran
- gate.test.focus: printf "<%s>" {}; echo')
echo wip >> "$repo/file.txt"
status=0
# shellcheck disable=SC2016
out=$(cd "$repo" && "$GATE" test -- 'tests/a b.py' -k 'x and $y' 2>&1) || status=$?
# shellcheck disable=SC2016
if [ "$status" -eq 0 ] && [ "$(cat "$repo/.gate/test.log")" = '<tests/a b.py><-k><x and $y>' ] && [ ! -e "$repo/full-suite-ran" ]; then
  ok "a focused run puts its targets, each one quoted, where gate.test.focus has {}"
else
  bad "a focused run puts its targets, each one quoted, where gate.test.focus has {}" "exit $status: $out / $(cat "$repo/.gate/test.log")"
fi
if echo "$out" | grep -q "^FOCUSED: PASS" && ! echo "$out" | grep -q "^GATE:"; then
  ok "a focused run works on a dirty tree because it never prints a GATE verdict"
else
  bad "a focused run works on a dirty tree because it never prints a GATE verdict" "$out"
fi
rm -rf "$repo"

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: touch full-suite-ran
- gate.test.focus: printf "<%s>" {}')
mkdir -p "$repo/src/cart" "$repo/tests/cart" "$repo/src/pay" "$repo/tests/pay"
printf '## cart - Cart\n- code: src/cart/, file.txt\n- tests: tests/cart/\n\n## pay - Pay\n- code: src/pay/\n- tests: tests/pay/\n' > "$repo/FEATURES.md"
touch "$repo/src/cart/c.py" "$repo/tests/cart/t.py" "$repo/src/pay/p.py" "$repo/tests/pay/t.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m map
echo wip >> "$repo/src/cart/c.py"
status=0; out=$(cd "$repo" && "$GATE" test --affected 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ "$(cat "$repo/.gate/test.log")" = "<tests/cart/>" ] && echo "$out" | grep -q "^affected features: cart" && echo "$out" | grep -q "^FOCUSED: PASS" && [ ! -e "$repo/full-suite-ran" ]; then
  ok "test --affected runs only the changed features' tests through gate.test.focus, never as a GATE verdict"
else
  bad "test --affected runs only the changed features' tests through gate.test.focus, never as a GATE verdict" "exit $status: $out"
fi
git -C "$repo" checkout -q src/cart/c.py
status=0; out=$(cd "$repo" && "$GATE" test --affected 2>&1) || status=$?
s2=0; (cd "$repo" && "$GATE" lint --affected >/dev/null 2>&1) || s2=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no feature tests cover this change" && [ "$s2" -eq 1 ] && [ ! -e "$repo/full-suite-ran" ]; then
  ok "test --affected with nothing to run sends the builder to the full suite, and --affected goes with test alone"
else
  bad "test --affected with nothing to run sends the builder to the full suite, and --affected goes with test alone" "exit $status/$s2: $out"
fi
rm -rf "$repo"

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: echo ok
- gate.test.focus: printf "<%s>"')
(cd "$repo" && "$GATE" test -- one two >/dev/null 2>&1)
if [ "$(cat "$repo/.gate/test.log")" = "<one><two>" ]; then
  ok "a focused run appends its targets when gate.test.focus has no {}"
else
  bad "a focused run appends its targets when gate.test.focus has no {}" "$(cat "$repo/.gate/test.log")"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: echo ok
- gate.test.focus: false {}')
status=0; out=$(cd "$repo" && "$GATE" test -- tests/x 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^test FAIL" && echo "$out" | grep -q "^FOCUSED: FAIL" && ! echo "$out" | grep -q "^GATE:"; then
  ok "a failing focused run exits 1, still without a GATE verdict"
else
  bad "a failing focused run exits 1, still without a GATE verdict" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: touch full-suite-ran')
status=0; out=$(cd "$repo" && "$GATE" test -- tests/x 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "no gate.test.focus" && [ ! -e "$repo/full-suite-ran" ]; then
  ok "a focused run without gate.test.focus is an error, never a silent full-suite run"
else
  bad "a focused run without gate.test.focus is an error, never a silent full-suite run" "exit $status: $out"
fi
s1=0; (cd "$repo" && "$GATE" lint -- x >/dev/null 2>&1) || s1=$?
s2=0; (cd "$repo" && "$GATE" -- x >/dev/null 2>&1) || s2=$?
s3=0; out=$(cd "$repo" && "$GATE" test -- 2>&1) || s3=$?
if [ "$s1" -eq 1 ] && [ "$s2" -eq 1 ] && [ "$s3" -eq 1 ] && echo "$out" | grep -q "no test targets"; then
  ok "targets after -- go with the test step alone, and -- needs at least one"
else
  bad "targets after -- go with the test step alone, and -- needs at least one" "exits $s1/$s2/$s3: $out"
fi
rm -rf "$repo"

clock=$(mktemp -d)
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/bash' 'n=$(cat "$(dirname "$0")/calls" 2>/dev/null || echo 0)' \
  'echo $((n + 1)) > "$(dirname "$0")/calls"' 'echo $((1000 + n * 600))' > "$clock/date"
chmod +x "$clock/date"
repo=$(make_gate_repo '- gate.test: echo ok
- gate.test.focus: echo {}
- gate.test.budget: 300')
status=0; out=$(cd "$repo" && PATH="$clock:$PATH" "$GATE" test 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -qx "test PASS (600s) — over gate.test.budget (300s)" && echo "$out" | grep -q "^STEPS: PASS"; then
  ok "a suite over gate.test.budget still passes, flagged, since the slice may not be what slowed it"
else
  bad "a suite over gate.test.budget still passes, flagged, since the slice may not be what slowed it" "exit $status: $out"
fi
out=$(cd "$repo" && PATH="$clock:$PATH" "$GATE" test -- tests/x 2>&1)
if echo "$out" | grep -qx "test PASS (600s)"; then
  ok "a focused run is never held to gate.test.budget"
else
  bad "a focused run is never held to gate.test.budget" "$out"
fi
rm -rf "$repo"
repo=$(make_gate_repo '- gate.test: echo ok
- gate.test.budget: 3600')
out=$(cd "$repo" && PATH="$clock:$PATH" "$GATE" test 2>&1)
if echo "$out" | grep -qx "test PASS (600s)"; then ok "a suite within gate.test.budget is not flagged"; else bad "a suite within gate.test.budget is not flagged" "$out"; fi
rm -rf "$repo"
repo=$(make_gate_repo '- gate.test: touch full-suite-ran
- gate.test.budget: 5m')
status=0; out=$(cd "$repo" && "$GATE" test 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "gate.test.budget must be whole seconds" && [ ! -e "$repo/full-suite-ran" ]; then
  ok "a gate.test.budget that isn't whole seconds fails before the suite runs"
else
  bad "a gate.test.budget that isn't whole seconds fails before the suite runs" "exit $status: $out"
fi
rm -rf "$repo" "$clock"

repo=$(make_gate_repo '')
printf '# Project\r\n## Gate\r\n- gate.test: echo ok\r\n- gate.test.focus: printf "<%%s>" {}\r\n- gate.test.budget: 300\r\n' > "$repo/vault/project.md"
status=0; out=$(cd "$repo" && "$GATE" test 2>&1) || status=$?
(cd "$repo" && "$GATE" test -- one >/dev/null 2>&1)
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^STEPS: PASS" && [ "$(cat "$repo/.gate/test.log")" = "<one>" ]; then
  ok "gate reads a CRLF project.md, which is how Git for Windows checks one out"
else
  bad "gate reads a CRLF project.md, which is how Git for Windows checks one out" "exit $status: $out / $(od -c "$repo/.gate/test.log" | head -2)"
fi
rm -rf "$repo"

echo "== test-workers.sh — worker budget from CPUs, memory and running gates =="
hw=$(mktemp -d)
mkdir -p "$hw/bin" "$hw/proc/self" "$hw/cg"
printf '#!/bin/sh\necho 16\n' > "$hw/bin/nproc"
chmod +x "$hw/bin/nproc"
fake_mem 8388608 6291456
echo '0::/' > "$hw/proc/self/cgroup"
out=$(workers_on)
if [ "$out" = "5" ]; then ok "free memory, not CPU count, caps workers (16 CPUs, 6 GiB free − 1 GiB reserve → 5)"; else bad "free memory, not CPU count, caps workers (16 CPUs, 6 GiB free − 1 GiB reserve → 5)" "got $out"; fi
out=$(workers_on --share 2)
if [ "$out" = "3" ]; then ok "two running gates split the machine: half the memory each"; else bad "two running gates split the machine: half the memory each" "got $out"; fi
out=$(workers_on --mb 2048)
if [ "$out" = "2" ]; then ok "gate.workers.mb sizes each worker"; else bad "gate.workers.mb sizes each worker" "got $out"; fi
out=$(workers_on --max 2)
if [ "$out" = "2" ]; then ok "gate.workers.max caps the count"; else bad "gate.workers.max caps the count" "got $out"; fi
out=$(workers_on --claimed 2048 --explain)
if [ "${out%% *}" = "3" ] && echo "$out" | grep -q "2048 MiB claimed by other gates"; then ok "memory other gates claimed but haven't used yet is off the table (6 GiB free − 1 reserve − 2 claimed → 3)"; else bad "memory other gates claimed but haven't used yet is off the table (6 GiB free − 1 reserve − 2 claimed → 3)" "got $out"; fi
fake_mem 67108864 67108864
echo '0::/ci/job' > "$hw/proc/self/cgroup"
mkdir -p "$hw/cg/ci/job"
echo max > "$hw/cg/ci/memory.max"
echo 4294967296 > "$hw/cg/ci/job/memory.max"
echo 1073741824 > "$hw/cg/ci/job/memory.current"
out=$(workers_on)
if [ "$out" = "2" ]; then ok "a cgroup v2 memory limit beats the host's free memory (4 GiB limit, 1 GiB used → 2)"; else bad "a cgroup v2 memory limit beats the host's free memory (4 GiB limit, 1 GiB used → 2)" "got $out"; fi
rm -f "$hw/cg/ci/job/memory.max" "$hw/cg/ci/job/memory.current"
echo '300000 100000' > "$hw/cg/ci/cpu.max"
out=$(workers_on)
if [ "$out" = "3" ]; then ok "a cgroup CPU quota beats nproc (3 CPUs of quota on a 16-core host)"; else bad "a cgroup CPU quota beats nproc (3 CPUs of quota on a 16-core host)" "got $out"; fi
rm -f "$hw/cg/ci/cpu.max"
printf '4:memory:/runner\n0::/\n' > "$hw/proc/self/cgroup"
mkdir -p "$hw/cg/memory/runner"
echo 9223372036854771712 > "$hw/cg/memory/memory.limit_in_bytes"
echo 3221225472 > "$hw/cg/memory/runner/memory.limit_in_bytes"
echo 0 > "$hw/cg/memory/runner/memory.usage_in_bytes"
out=$(workers_on)
if [ "$out" = "2" ]; then ok "a cgroup v1 memory limit counts, and v1's unlimited sentinel doesn't"; else bad "a cgroup v1 memory limit counts, and v1's unlimited sentinel doesn't" "got $out"; fi
echo '0::/' > "$hw/proc/self/cgroup"
fake_mem 1048576 524288
out=$(workers_on --share 3)
if [ "$out" = "1" ]; then ok "a starved machine still gets one worker, never zero"; else bad "a starved machine still gets one worker, never zero" "got $out"; fi
status=0; workers_on --mb 1g >/dev/null 2>&1 || status=$?
if [ "$status" -eq 2 ]; then ok "a non-numeric worker size is a usage error"; else bad "a non-numeric worker size is a usage error" "exit $status"; fi
rm -f "$hw/proc/meminfo"
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/sh' 'case "$2" in' 'hw.memsize) echo 17179869184 ;; hw.physmem) echo 8589934592 ;; hw.pagesize) echo 16384 ;;' \
  'vm.stats.vm.v_free_count) echo 131072 ;; vm.stats.vm.v_inactive_count) echo 65536 ;; *) exit 1 ;;' 'esac' > "$hw/bin/sysctl"
printf '%s\n' '#!/bin/sh' 'echo "Mach Virtual Memory Statistics: (page size of 16384 bytes)"' 'echo "Pages free:          65536."' \
  'echo "Pages active:       500000."' 'echo "Pages inactive:     131072."' 'echo "Pages purgeable:    100000."' > "$hw/bin/vm_stat"
printf '%s\n' '#!/bin/sh' 'printf "16777216 7340032\r\n"' > "$hw/bin/powershell.exe"
chmod +x "$hw/bin/sysctl" "$hw/bin/vm_stat" "$hw/bin/powershell.exe"
out=$(os=Darwin workers_on --explain)
if [ "${out%% *}" = "2" ] && echo "$out" | grep -q "3072 MiB free of 16384"; then ok "macOS: hw.memsize and vm_stat free + inactive pages, purgeable not double-counted"; else bad "macOS: hw.memsize and vm_stat free + inactive pages, purgeable not double-counted" "got $out"; fi
out=$(os=FreeBSD workers_on --explain)
if [ "${out%% *}" = "2" ] && echo "$out" | grep -q "3072 MiB free of 8192"; then ok "FreeBSD: hw.physmem and the vm.stats free + inactive page counts"; else bad "FreeBSD: hw.physmem and the vm.stats free + inactive page counts" "got $out"; fi
out=$(os=MINGW64_NT-10.0 workers_on --explain)
if [ "${out%% *}" = "6" ] && echo "$out" | grep -q "7168 MiB free of 16384"; then ok "Windows without /proc/meminfo: PowerShell's Win32_OperatingSystem, CRLF and all"; else bad "Windows without /proc/meminfo: PowerShell's Win32_OperatingSystem, CRLF and all" "got $out"; fi
printf 'MemTotal:       16777216 kB\nMemFree:         4194304 kB\nHighTotal:             0 kB\n' > "$hw/proc/meminfo"
out=$(os=CYGWIN_NT-10.0 workers_on)
if [ "$out" = "3" ]; then ok "Git Bash/Cygwin /proc/meminfo has no MemAvailable: MemFree is used"; else bad "Git Bash/Cygwin /proc/meminfo has no MemAvailable: MemFree is used" "got $out"; fi
echo '0::/ci' > "$hw/proc/self/cgroup"
echo '100000 100000' > "$hw/cg/ci/cpu.max"
out=$(os=Darwin workers_on --explain)
if echo "$out" | grep -q "(16 CPUs"; then ok "cgroup quotas are read on Linux only"; else bad "cgroup quotas are read on Linux only" "got $out"; fi
rm -f "$hw/bin/sysctl" "$hw/bin/powershell.exe" "$hw/cg/ci/cpu.max" "$hw/proc/meminfo"
out=$(os=OpenBSD workers_on --explain)
if [ "${out%% *}" = "8" ] && echo "$out" | grep -q "memory unknown"; then ok "an OS with no memory source falls back to half the CPUs"; else bad "an OS with no memory source falls back to half the CPUs" "got $out"; fi
os=

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: echo "n={workers} xdist=$PYTEST_XDIST_AUTO_NUM_WORKERS env=$GATE_WORKERS"')
status=0; out=$(cd "$repo" && GATE_WORKERS=3 GATE_WORKERS_DIR="$hw/gates" "$GATE" test 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -qx "workers 3 (GATE_WORKERS)" \
   && [ "$(cat "$repo/.gate/test.log")" = "n=3 xdist=3 env=3" ]; then
  ok "gate.sh fills {workers} and exports the count to the runners' own knobs"
else
  bad "gate.sh fills {workers} and exports the count to the runners' own knobs" "exit $status: $out / $(cat "$repo/.gate/test.log")"
fi
sleep 30 & live=$!
mkdir -p "$hw/gates" && : > "$hw/gates/$live" && : > "$hw/gates/999999999"
out=$(cd "$repo" && GATE_WORKERS='' GATE_WORKERS_DIR="$hw/gates" "$GATE" test 2>&1)
left=$(ls "$hw/gates")
kill "$live" 2>/dev/null; wait "$live" 2>/dev/null
if echo "$out" | grep -q "^workers [0-9]* (.*2 gate(s) running)" && [ "$left" = "$live" ]; then
  ok "gate.sh counts live gates, drops dead ones, and deregisters on exit"
else
  bad "gate.sh counts live gates, drops dead ones, and deregisters on exit" "$out / $(ls "$hw/gates")"
fi
rm -rf "$repo"
repo=$(make_gate_repo '- gate.test: echo ok')
out=$(cd "$repo" && GATE_WORKERS='' GATE_WORKERS_DIR="$hw/gates" "$GATE" test 2>&1)
if ! echo "$out" | grep -q "^workers"; then ok "a command without {workers} prints no workers line"; else bad "a command without {workers} prints no workers line" "$out"; fi
rm -rf "$repo"
repo=$(make_gate_repo '- gate.test: touch full-suite-ran
- gate.workers.mb: 1g')
status=0; out=$(cd "$repo" && GATE_WORKERS_DIR="$hw/gates" "$GATE" test 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "must be whole numbers" && [ ! -e "$repo/full-suite-ran" ]; then
  ok "a gate.workers.mb that isn't whole MiB fails before the suite runs"
else
  bad "a gate.workers.mb that isn't whole MiB fails before the suite runs" "exit $status: $out"
fi
rm -rf "$repo" "$hw"

echo "== gate.sh — memory: claims, measured worker size, OOM recovery =="
hw=$(mktemp -d)
gate_args=(test)

sleep 30 & live=$!
mkdir -p "$hw/gates" && echo 4096 > "$hw/gates/$live"
# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: for f in "$GATE_WORKERS_DIR"/*; do echo "$(basename "$f")=$(cat "$f")"; done; echo "n={workers}"')
out=$(gate_in "$repo" env GATE_WORKERS='')
n=$(sed -n 's/^n=//p' "$repo/.gate/test.log")
own=$(grep -v "^$live=" "$repo/.gate/test.log" | grep -v '^n=' | cut -d= -f2)
kill "$live" 2>/dev/null; wait "$live" 2>/dev/null
if echo "$out" | grep -q "^workers .*MiB claimed by other gates" && [ "$own" = "$((n * 1024))" ]; then
  ok "a gate subtracts what other gates claimed and still haven't used, then claims its own workers × size"
else
  bad "a gate subtracts what other gates claimed and still haven't used, then claims its own workers × size" "$out / $(cat "$repo/.gate/test.log")"
fi
rm -rf "$repo"

# shellcheck disable=SC2016
repo=$(make_gate_repo '- gate.test: if [ {workers} -gt 2 ]; then exit 137; fi; echo "ran with $GATE_WORKERS"')
status=0; out=$(gate_in "$repo" env GATE_WORKERS=4) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^test OOM (exit 137) — killed for memory at 4 workers; re-running once with 2" \
   && echo "$out" | grep -q "^test PASS" && [ "$(cat "$repo/.gate/test.log")" = "ran with 2" ] \
   && [ "$(cat "$repo/.git/tbv-gate/worker-mb")" = "2048" ]; then
  ok "an OOM kill re-runs the step once at half the workers and remembers a doubled worker size"
else
  bad "an OOM kill re-runs the step once at half the workers and remembers a doubled worker size" "exit $status: $out"
fi
out=$(gate_in "$repo" env GATE_WORKERS='')
if echo "$out" | grep -q "^workers .*2048 MiB/worker, .*size measured on earlier runs"; then ok "the next gate sizes workers from the remembered size"; else bad "the next gate sizes workers from the remembered size" "$out"; fi
rm -rf "$repo"

repo=$(make_gate_repo '- gate.test: exit 137')
status=0; out=$(gate_in "$repo" env GATE_WORKERS=1) || status=$?
if [ "$status" -eq 1 ] && ! echo "$out" | grep -q "re-running" && echo "$out" | grep -q "^test FAIL (exit 137.*OOM: killed for memory at 1 worker(s), not a test verdict"; then
  ok "an OOM kill at one worker fails, labelled as memory rather than a test verdict"
else
  bad "an OOM kill at one worker fails, labelled as memory rather than a test verdict" "exit $status: $out"
fi
rm -rf "$repo"

printf 'low 0\noom 0\noom_kill 0\n' > "$hw/memory.events"
repo=$(make_gate_repo "- gate.test: printf 'oom_kill 1\\\\n' > $hw/memory.events; echo assertion failed; exit 1")
status=0; out=$(gate_in "$repo" env GATE_WORKERS=2 GATE_MEMORY_EVENTS="$hw/memory.events") || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^test OOM (exit 1) — killed for memory at 2 workers; re-running once with 1" \
   && echo "$out" | grep -q "^test FAIL (exit 1" && ! echo "$out" | grep -q "OOM: killed"; then
  ok "a cgroup oom_kill during the step counts as OOM; a retry with no new kill is a plain test failure"
else
  bad "a cgroup oom_kill during the step counts as OOM; a retry with no new kill is a plain test failure" "exit $status: $out"
fi
rm -rf "$repo"

repo=$(make_gate_repo "- gate.test: echo 'A jest worker process (pid=7) was terminated by another process: signal=SIGKILL'; exit 1")
out=$(gate_in "$repo" env GATE_WORKERS=2)
if echo "$out" | grep -q "re-running once with 1"; then ok "jest's report of a SIGKILLed worker counts as OOM"; else bad "jest's report of a SIGKILLed worker counts as OOM" "$out"; fi
rm -rf "$repo"
repo=$(make_gate_repo '- gate.test: echo "expected 2, got 3"; exit 1')
out=$(gate_in "$repo" env GATE_WORKERS=2)
if ! echo "$out" | grep -q "OOM"; then ok "an ordinary failing test is never retried"; else bad "an ordinary failing test is never retried" "$out"; fi
rm -rf "$repo"

for c in 'true jest --ci' 'true vitest run' 'true playwright test e2e' 'true stryker run'; do
  repo=$(make_gate_repo "- gate.test: $c")
  out=$(gate_in "$repo" env GATE_WORKERS=2)
  if echo "$out" | grep -q "^workers: gate.test runs .* without {workers}, so it starts a worker per core"; then ok "warns when a runner that takes every core runs without {workers}: $c"; else bad "warns when a runner that takes every core runs without {workers}: $c" "$out"; fi
  rm -rf "$repo"
done
for c in 'true jest --maxWorkers={workers}' 'true jest --runInBand' 'true vitest run --maxWorkers=2' 'echo ok'; do
  repo=$(make_gate_repo "- gate.test: $c")
  out=$(gate_in "$repo" env GATE_WORKERS=2)
  if ! echo "$out" | grep -q "^workers:"; then ok "no runner warning for: $c"; else bad "no runner warning for: $c" "$out"; fi
  rm -rf "$repo"
done

if ps -A -o pid= -o ppid= -o rss= >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
  repo=$(make_gate_repo "- gate.test: : {workers}; python3 -c 'import time; x = b\"x\" * (300 * 1024 * 1024); time.sleep(2.5)'
- gate.workers.mb: 128")
  gate_in "$repo" env GATE_WORKERS=1 >/dev/null
  size=$(cat "$repo/.git/tbv-gate/worker-mb" 2>/dev/null)
  out=$(gate_in "$repo" env GATE_WORKERS='')
  if [ "${size:-0}" -ge 300 ] && [ "${size:-0}" -le 600 ] && echo "$out" | grep -q "$size MiB/worker, .*size measured on earlier runs"; then
    ok "a full test run measures its peak memory per worker (+25%) and the next gate sizes workers by it ($size MiB)"
  else
    bad "a full test run measures its peak memory per worker (+25%) and the next gate sizes workers by it" "size ${size:-none}: $out"
  fi
  rm -rf "$repo"
  repo=$(make_gate_repo '- gate.test: sleep 1.5
- gate.test.focus: sleep 1.5; echo {}')
  mkdir -p "$repo/.git/tbv-gate" && echo 1000 > "$repo/.git/tbv-gate/worker-mb"
  gate_args=(test -- one); gate_in "$repo" env GATE_WORKERS=1 >/dev/null; gate_args=(test)
  focused_size=$(cat "$repo/.git/tbv-gate/worker-mb")
  gate_in "$repo" env GATE_WORKERS=1 >/dev/null
  if [ "$focused_size" = "1000" ] && [ "$(cat "$repo/.git/tbv-gate/worker-mb")" = "750" ]; then
    ok "a focused run never teaches the size; a lighter full run lowers it by a quarter at most"
  else
    bad "a focused run never teaches the size; a lighter full run lowers it by a quarter at most" "focused $focused_size, then $(cat "$repo/.git/tbv-gate/worker-mb")"
  fi
  rm -rf "$repo"
else
  echo "  SKIP  worker-size measurement (no ps -o rss or python3 here)"
fi
rm -rf "$hw"

echo "== gate.sh — built-in markers step =="
repo=$(make_gate_repo '')
git -C "$repo" checkout -q -b slice/S001
printf 'ok = 1\ncard = "XXXX-1234"\n' > "$repo/app.py"
mkdir -p "$repo/vault/flags" && echo "TODO: next slice" > "$repo/vault/flags/pending-review.md"
git -C "$repo" add -A && git -C "$repo" commit -q -m "feat: clean slice"
status=0; out=$(cd "$repo" && "$GATE" markers 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^markers PASS"; then
  ok "markers passes a clean diff (vault/ exempt, XXXX is not a marker)"
else
  bad "markers passes a clean diff (vault/ exempt, XXXX is not a marker)" "exit $status: $out"
fi
printf 'ok = 1\ncard = "XXXX-1234"\nx = 2  # TODO: handle None\n' > "$repo/app.py"
git -C "$repo" commit -q -am "feat: leave a marker"
status=0; out=$(cd "$repo" && "$GATE" markers 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "app.py:3: x = 2  # TODO" && echo "$out" | grep -q "^STEPS: FAIL (markers)"; then
  ok "markers fails on an added TODO and names file:line"
else
  bad "markers fails on an added TODO and names file:line" "exit $status: $out"
fi
out=$(cd "$repo" && GATE_BASE=trunk "$GATE" markers 2>&1)
if echo "$out" | grep -q "^markers SKIP"; then ok "markers skips when the base branch is missing"; else bad "markers skips when the base branch is missing" "$out"; fi
rm -rf "$repo"

echo "== gate.sh — verdict binds to sha + patch_id =="
repo=$(make_gate_repo '- gate.test: true')
git -C "$repo" checkout -q -b slice/S001
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
sha=$(git -C "$repo" rev-parse --short HEAD)
if [ "$out" = "GATE: PASS @ sha=$sha patch_id=none" ]; then ok "empty diff reports patch_id=none"; else bad "empty diff reports patch_id=none" "$out"; fi
echo change > "$repo/file.txt"
git -C "$repo" commit -q -am "slice work"
pid=$(git -C "$repo" diff main...HEAD | git patch-id --stable | cut -d' ' -f1)
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
sha=$(git -C "$repo" rev-parse --short HEAD)
if [ -n "$pid" ] && [ "$out" = "GATE: PASS @ sha=$sha patch_id=$pid" ]; then ok "result line carries sha and patch_id"; else bad "result line carries sha and patch_id" "$out"; fi
git -C "$repo" checkout -q main
echo other > "$repo/other.txt"
git -C "$repo" add other.txt && git -C "$repo" commit -q -m "sibling lands"
git -C "$repo" checkout -q slice/S001
git -C "$repo" rebase -q main
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
newsha=$(git -C "$repo" rev-parse --short HEAD)
if [ "$newsha" != "$sha" ] && [ "$out" = "GATE: PASS @ sha=$newsha patch_id=$pid" ]; then ok "a clean rebase changes sha, keeps patch_id"; else bad "a clean rebase changes sha, keeps patch_id" "$out"; fi
echo "- S001 shipped" > "$repo/vault/stories.md"
git -C "$repo" add vault/stories.md && git -C "$repo" commit -q -m "harvest a story"
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
case "$out" in
  *"patch_id=$pid") ok "a vault bookkeeping commit on the slice branch keeps patch_id" ;;
  *) bad "a vault bookkeeping commit on the slice branch keeps patch_id" "$out" ;;
esac
echo amended > "$repo/file.txt"
git -C "$repo" commit -q -am "amend slice"
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
case "$out" in
  *"patch_id=$pid"|*"patch_id=none") bad "a content change changes patch_id" "$out" ;;
  *) ok "a content change changes patch_id" ;;
esac
printf '# Project\n## Gate\n- gate.test: false\n' > "$repo/vault/project.md"
out=$(cd "$repo" && "$GATE" 2>&1 | tail -1 | sed "s/ skipped=.*//")
if [ "$out" = "GATE: FAIL (test) @ sha=$(git -C "$repo" rev-parse --short HEAD) patch_id=$(git -C "$repo" diff main...HEAD -- . ':(exclude)vault' | git patch-id --stable | cut -d' ' -f1)" ]; then
  ok "FAIL line carries sha and patch_id"
else
  bad "FAIL line carries sha and patch_id" "$out"
fi
printf '# Project\n## Gate\n- gate.test: true\n' > "$repo/vault/project.md"
status=0; out=$(cd "$repo" && GATE_BASE=no-such-branch "$GATE" 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | tail -1 | grep -qx "GATE: PASS @ sha=[0-9a-f]* patch_id=none skipped=.*"; then
  ok "a missing base reports patch_id=none without failing the gate"
else
  bad "a missing base reports patch_id=none without failing the gate" "exit $status: $out"
fi
rm -rf "$repo"

echo "== gate.sh — only a full gate on a clean tree is a verdict, and it leaves a receipt =="
repo=$(make_gate_repo '- gate.lint: true
- gate.test: true')
git -C "$repo" checkout -q -b slice/S001
echo change > "$repo/file.txt"
git -C "$repo" add file.txt && git -C "$repo" commit -q -m "slice work"
pid=$(git -C "$repo" diff main...HEAD | git patch-id --stable | cut -d' ' -f1)
receipt="$repo/.git/tbv/gate/$pid"
status=0; out=$(cd "$repo" && "$GATE" lint test 2>&1) || status=$?
if [ "$status" -eq 0 ] && [ "$(echo "$out" | tail -1)" = "STEPS: PASS — only lint test, not a gate verdict; gate.sh with no arguments on a clean checkout gives one" ] \
   && ! echo "$out" | grep -q "^GATE:" && [ ! -e "$receipt" ]; then
  ok "a run of named steps says it is not a gate verdict and leaves no receipt"
else
  bad "a run of named steps says it is not a gate verdict and leaves no receipt" "exit $status: $out"
fi
echo wip >> "$repo/file.txt"
status=0; out=$(cd "$repo" && GATE_ALLOW_DIRTY=1 "$GATE" 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | tail -1 | grep -q "^STEPS: PASS — every step, with uncommitted changes, not a gate verdict" && [ ! -e "$receipt" ]; then
  ok "GATE_ALLOW_DIRTY gives a look, not a verdict, and leaves no receipt"
else
  bad "GATE_ALLOW_DIRTY gives a look, not a verdict, and leaves no receipt" "exit $status: $out"
fi
git -C "$repo" checkout -q -- file.txt
status=0; out=$(cd "$repo" && "$GATE" 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | tail -1 | grep -q "^GATE: PASS @ sha=[0-9a-f]* patch_id=$pid skipped=types,build,a11y,crap,mutation,scope,contract,arch,features$" \
   && [ "$(cat "$receipt")" = "PASS $(git -C "$repo" rev-parse HEAD)" ]; then
  ok "a full gate names every skipped step on its line and writes a PASS receipt for the patch_id"
else
  bad "a full gate names every skipped step on its line and writes a PASS receipt for the patch_id" "exit $status: $out / $(cat "$receipt" 2>&1)"
fi
printf '# Project\n## Gate\n- gate.test: false\n' > "$repo/vault/project.md"
(cd "$repo" && "$GATE" >/dev/null 2>&1)
if [ "$(cut -d' ' -f1 "$receipt")" = "FAIL" ]; then ok "a later full FAIL at the same patch_id replaces the PASS receipt"; else bad "a later full FAIL at the same patch_id replaces the PASS receipt" "$(cat "$receipt")"; fi
rm -rf "$repo"

echo "== gate.sh — skips step: a diff that skips, focuses or deletes tests =="
skips_case "a JS it.skip fails" FAIL src/cart.test.js "it.skip('keeps the cart', () => {})"
skips_case "a JS test.only fails, since it silently runs one test" FAIL src/cart.test.ts "test.only('keeps the cart', () => {})"
skips_case "a Jasmine-style fit fails" FAIL spec/cart_spec.js "fit('keeps the cart', () => {})"
skips_case "pytest's skip mark fails" FAIL tests/test_cart.py "@pytest.mark.skip(reason='flaky')"
skips_case "pytest's xfail mark fails" FAIL tests/test_cart.py "@pytest.mark.xfail"
skips_case "a conditional skipif passes" PASS tests/test_cart.py "@pytest.mark.skipif(sys.platform == 'win32', reason='posix paths')"
skips_case "Go's t.Skip fails" FAIL cart_test.go "	t.Skip(\"later\")"
skips_case "Rust's #[ignore] fails" FAIL src/cart.rs "#[ignore]"
skips_case "JUnit's @Disabled fails" FAIL src/test/java/CartTest.java "@Disabled"
skips_case "xUnit's Skip = fails" FAIL tests/CartTests.cs '[Fact(Skip = "later")]'
skips_case "a word like skip in plain code passes" PASS src/cart.js "const skip = items.slice(1)"
skips_case "gate.skips.allow lets a human-reviewed skip through" PASS cart_test.go "	t.Skip(\"needs docker\")" 'cart_test\.go:.*needs docker'

repo=$(make_gate_repo '- gate.test: true')
mkdir -p "$repo/tests" && echo "def test_cart(): assert True" > "$repo/tests/test_cart.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "a test" && git -C "$repo" branch -q -f main HEAD
git -C "$repo" checkout -q -b slice/S001
git -C "$repo" rm -q tests/test_cart.py && git -C "$repo" commit -q -m "drop a test"
status=0; out=$(cd "$repo" && "$GATE" skips 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "^  tests/test_cart.py: deleted"; then ok "a deleted test file fails"; else bad "a deleted test file fails" "exit $status: $out"; fi
git -C "$repo" reset -q --hard main
git -C "$repo" mv tests/test_cart.py tests/test_basket.py && git -C "$repo" commit -q -m "rename a test"
status=0; out=$(cd "$repo" && "$GATE" skips 2>&1) || status=$?
if [ "$status" -eq 0 ]; then ok "a renamed test file is not a deletion"; else bad "a renamed test file is not a deletion" "exit $status: $out"; fi
rm -rf "$repo"

echo "== gate.sh — worktrees =="
repo=$(make_gate_repo '- gate.test: echo ok')
git -C "$repo" worktree add -q "$repo/.worktrees/S010" -b slice/S010
rm -f "$repo/.worktrees/S010/vault/project.md"
out=$(cd "$repo/.worktrees/S010" && "$GATE" test 2>&1)
if echo "$out" | grep -q "^test PASS"; then
  ok "gate reads the main checkout's project.md from a worktree that predates it"
else
  bad "gate reads the main checkout's project.md from a worktree that predates it" "$out"
fi
rm -rf "$repo"

echo "== find-comments.sh — no comments in any codebase =="
fc=$(mktemp -d)
cp "$HERE"/fixtures/* "$fc/"
out=$("$FIND_COMMENTS" "$fc/sample.py" | sed "s|$fc/||" | cut -d: -f1-2 | tr '\n' ' ')
if [ "$out" = "sample.py:3 sample.py:6 sample.py:8 sample.py:9 sample.py:10 sample.py:14 " ]; then
  ok "python: flags comments and docstrings, not strings, argument strings or directives"
else
  bad "python: flags comments and docstrings, not strings, argument strings or directives" "$out"
fi
out=$("$FIND_COMMENTS" "$fc/sample.sh" | sed "s|$fc/||" | cut -d: -f1-2 | tr '\n' ' ')
if [ "$out" = "sample.sh:2 sample.sh:4 " ]; then
  ok "shell: flags comments, not \$#, \${#}, quoted or escaped #, heredocs or shellcheck directives"
else
  bad "shell: flags comments, not \$#, \${#}, quoted or escaped #, heredocs or shellcheck directives" "$out"
fi
out=$("$FIND_COMMENTS" "$fc/sample.ts" | sed "s|$fc/||" | cut -d: -f1-2 | tr '\n' ' ')
if [ "$out" = "sample.ts:2 sample.ts:6 sample.ts:7 sample.ts:8 sample.ts:9 " ]; then
  ok "typescript: flags line, block and doc comments, not template literals, URLs or directives"
else
  bad "typescript: flags line, block and doc comments, not template literals, URLs or directives" "$out"
fi
out=$("$FIND_COMMENTS" "$fc/sample.go" "$fc/sample.rs" "$fc/sample.yml" "$fc/sample.html" | sed "s|$fc/||" | cut -d: -f1-2 | tr '\n' ' ')
if [ "$out" = "sample.go:2 sample.rs:1 sample.yml:3 sample.html:2 sample.html:3 " ]; then
  ok "go, rust, yaml, html: comments flagged; build tags, raw and multi-line strings, lifetimes left alone"
else
  bad "go, rust, yaml, html: comments flagged; build tags, raw and multi-line strings, lifetimes left alone" "$out"
fi
status=0; "$FIND_COMMENTS" "$fc/clean.py" "$fc/data.json" >/dev/null || status=$?
if [ "$status" -eq 0 ]; then ok "exits 0 on clean files and ignores unknown file types"; else bad "exits 0 on clean files and ignores unknown file types" "exit $status"; fi
rm -rf "$fc"

repo=$(make_gate_repo '- gate.comments.skip: migrations/
- gate.comments.directives: ^keep-me')
printf 'x = 1  # legacy comment stays\n' > "$repo/app.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "legacy"
git -C "$repo" checkout -q -b slice/S020
printf 'x = 1  # legacy comment stays\ny = 2\n' > "$repo/app.py"
mkdir -p "$repo/migrations" && printf '# Generated by the framework\n' > "$repo/migrations/0001.py"
printf 'z = 3  # keep-me: project directive\n' > "$repo/tool.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "feat: clean slice"
status=0; out=$(cd "$repo" && "$GATE" comments 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^comments PASS"; then
  ok "comments gate checks only added lines, honours gate.comments.skip and gate.comments.directives"
else
  bad "comments gate checks only added lines, honours gate.comments.skip and gate.comments.directives" "exit $status: $out"
fi
printf 'x = 1  # legacy comment stays\ny = 2  # explains y\n' > "$repo/app.py"
git -C "$repo" commit -q -am "feat: add a comment"
status=0; out=$(cd "$repo" && "$GATE" comments 2>&1) || status=$?
if [ "$status" -eq 1 ] && echo "$out" | grep -q "app.py:2: y = 2  # explains y" && ! echo "$out" | grep -q "legacy"; then
  ok "comments gate fails on an added comment and names file:line"
else
  bad "comments gate fails on an added comment and names file:line" "exit $status: $out"
fi
out=$(cd "$repo" && GATE_BASE=trunk "$GATE" comments 2>&1)
if echo "$out" | grep -q "^comments SKIP"; then ok "comments gate skips when the base branch is missing"; else bad "comments gate skips when the base branch is missing" "$out"; fi
rm -rf "$repo"

repo=$(make_gate_repo '')
printf '# Project\r\n## Gate\r\n- gate.comments.skip: migrations/\r\n- gate.comments.directives: ^keep-me\r\n' > "$repo/vault/project.md"
git -C "$repo" checkout -q -b slice/S021
mkdir -p "$repo/migrations" && printf '# Generated by the framework\n' > "$repo/migrations/0001.py"
printf 'z = 3  # keep-me: project directive\n' > "$repo/tool.py"
git -C "$repo" add -A && git -C "$repo" commit -q -m "feat: clean slice"
status=0; out=$(cd "$repo" && "$GATE" comments 2>&1) || status=$?
if [ "$status" -eq 0 ] && echo "$out" | grep -q "^comments PASS"; then
  ok "comments gate honours gate.comments.* lines from a CRLF project.md"
else
  bad "comments gate honours gate.comments.* lines from a CRLF project.md" "exit $status: $out"
fi
rm -rf "$repo"


summary
