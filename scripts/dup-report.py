#!/usr/bin/env python3
import json
import os
import sys
import xml.etree.ElementTree as ET


def usage():
    sys.stderr.write("usage: dup-report.py <report: jscpd-report.json | PMD CPD xml>\n")
    sys.exit(2)


def norm(path, root):
    path = path.replace("\\", "/")
    base = root.replace("\\", "/").rstrip("/") + "/"
    if path.startswith(base):
        path = path[len(base):]
    elif os.path.isabs(path):
        try:
            path = os.path.relpath(path, root).replace("\\", "/")
        except ValueError:
            pass
    while path.startswith("./"):
        path = path[2:]
    return path


def span(path, start, end, root):
    start = int(start)
    end = max(int(end), start)
    return "%s:%d-%d" % (norm(path, root), start, end)


def from_jscpd(data, root):
    for clone in data.get("duplicates", []):
        first, second = clone.get("firstFile") or {}, clone.get("secondFile") or {}
        if not first.get("name") or not second.get("name"):
            continue
        yield (span(first["name"], first["start"], first["end"], root), "1.00",
               span(second["name"], second["start"], second["end"], root))


def local(tag):
    return tag.rsplit("}", 1)[-1]


def from_cpd(root_el, root):
    for dup in root_el.iter():
        if local(dup.tag) != "duplication":
            continue
        lines = int(dup.get("lines", "1"))
        files = []
        for f in dup:
            if local(f.tag) != "file" or not f.get("path"):
                continue
            start = int(f.get("line", "1"))
            end = int(f.get("endline") or start + lines - 1)
            files.append(span(f.get("path"), start, end, root))
        for other in files[1:]:
            yield (files[0], "1.00", other)


def load(path, root):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    stripped = text.lstrip()
    if stripped.startswith("{"):
        data = json.loads(text)
        if "duplicates" in data:
            return list(from_jscpd(data, root))
    elif stripped.startswith("<"):
        tree = ET.fromstring(text)
        if local(tree.tag) == "pmd-cpd":
            return list(from_cpd(tree, root))
    sys.stderr.write("dup-report.py: can't tell the format of %s (want jscpd's JSON report or PMD CPD's XML)\n" % path)
    sys.exit(1)


def main(argv):
    if len(argv) != 1 or argv[0] in ("-h", "--help"):
        usage()
    sys.stdout.reconfigure(encoding="utf-8")
    rows = load(argv[0], os.getcwd())
    if not rows:
        print("no-duplicates")
    for a, similarity, b in rows:
        print("%s %s %s" % (a, similarity, b))


if __name__ == "__main__":
    main(sys.argv[1:])
