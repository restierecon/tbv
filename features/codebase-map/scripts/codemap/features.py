import re
import subprocess
import sys

from codemap.graphs import glob_regex
from codemap.repo import git

MAP = "FEATURES.md"
FIELDS = ("code", "tests", "docs", "verify", "uses")
PATHS = ("code", "tests", "docs", "verify")
HEADING = re.compile(r"^## ([a-z0-9]+(?:-[a-z0-9]+)*) - \S")
FIELD = re.compile(r"^- ([a-z]+):(.*)$")


def parse(text):
    features, problems, current = {}, [], None
    for number, line in enumerate(text.splitlines(), 1):
        line = line.rstrip()
        if line.startswith("## "):
            match = HEADING.match(line)
            current = match.group(1) if match else None
            if not match:
                problems.append("line %d: a feature heading is '## <lowercase-id> - <Name>', not '%s'" % (number, line))
            elif current in features:
                problems.append("line %d: feature '%s' is listed twice" % (number, current))
            else:
                features[current] = {name: [] for name in FIELDS}
            continue
        match = FIELD.match(line)
        if not current or not match:
            continue
        if match.group(1) not in FIELDS:
            problems.append("line %d: '%s' is not a feature line (one of: %s)" % (number, match.group(1), ", ".join(FIELDS)))
            continue
        features[current][match.group(1)] += [v.strip() for v in match.group(2).split(",") if v.strip()]
    return features, problems


def matcher(token):
    path = token.split("#")[0]
    return glob_regex(path + "**" if path.endswith("/") else path)


def coverage(features, files):
    covered, problems = set(), []
    for name, feature in features.items():
        paths = [t for field in PATHS for t in feature[field]]
        if not paths:
            problems.append("feature '%s' lists no code, tests or docs" % name)
        for token in paths:
            regex = matcher(token)
            hits = {p for p in files if regex.match(p)}
            if not hits:
                problems.append("feature '%s': %s matches no tracked file" % (name, token))
            covered |= hits
        problems += ["feature '%s' uses unknown feature '%s'" % (name, used) for used in feature["uses"] if used not in features]
    return covered, problems


def mapped(path):
    return path != MAP and not path.startswith("vault/")


def added_since(base, rev):
    return set(git("diff", "--name-only", "--no-renames", "--diff-filter=A", "%s...%s" % (base, rev)).splitlines())


def has_map(rev):
    return subprocess.run(["git", "cat-file", "-e", "%s:%s" % (rev, MAP)], capture_output=True).returncode == 0


def check(rev, base=None):
    if not has_map(rev):
        print("no %s at %s" % (MAP, rev))
        return 3
    features, problems = parse(git("show", "%s:%s" % (rev, MAP)))
    files = {p for p in git("ls-tree", "-r", "--name-only", rev).splitlines() if mapped(p)}
    covered, found = coverage(features, files)
    problems += found
    unmapped = files - covered
    new = added_since(base, rev) if base else files
    problems += ["%s is in no feature; add it to the feature it belongs to" % p for p in sorted(unmapped & new)]
    if problems:
        print("FAIL %d problem(s) in %s:" % (len(problems), MAP))
        for line in problems:
            print("  " + line)
        return 1
    older = len(unmapped - new)
    print("PASS %d features cover %d of %d files%s" % (len(features), len(covered), len(files), "; %d older files are in no feature yet" % older if older else ""))
    return 0


def changed_since(base):
    tracked = git("diff", "--name-only", "--no-renames", base).splitlines()
    untracked = git("ls-files", "--others", "--exclude-standard").splitlines()
    return {p for p in tracked + untracked if mapped(p) and not p.startswith(".gate/")}


def owners(features, path):
    return {name for name, feature in features.items() if any(matcher(t).match(path) for field in PATHS for t in feature[field])}


def dependents(features, names):
    found = set(names)
    while True:
        more = {name for name, feature in features.items() if name not in found and found & set(feature["uses"])}
        if not more:
            return found
        found |= more


def field_paths(features, names, files, field):
    paths = set()
    for name in names:
        for token in features[name][field]:
            path = token.split("#")[0]
            paths |= {p for p in files if matcher(path).match(p)} if "*" in path else {path}
    return sorted(paths)


def touched(features, base):
    names = set()
    for path in changed_since(base):
        names |= owners(features, path) or set(features)
    return dependents(features, names)


def paths(field, base=None):
    try:
        text = open(MAP, encoding="utf-8").read()
    except FileNotFoundError:
        print("no %s in the working tree" % MAP, file=sys.stderr)
        return 3
    features, _ = parse(text)
    names = sorted(features) if base is None else sorted(touched(features, base))
    print("%s features: %s" % ("all" if base is None else "affected", ", ".join(names) or "none"), file=sys.stderr)
    for path in field_paths(features, names, git("ls-files").splitlines(), field):
        print(path)
    return 0
