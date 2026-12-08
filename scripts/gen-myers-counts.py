#!/usr/bin/env python3
"""Record how many lines git's default Myers diff changes on seeded random pairs.

Writes Tests/Fixtures/myers-counts.json. Each pair is two short lists of
small numbers (one number per line, so lines repeat often). `changed` is
the number of deleted plus inserted lines that
`git diff --no-index --diff-algorithm=myers` reports. The count does not
depend on where git slides each change, so it checks the line preparation
and the Myers search (spec sections 2 and 3) before compaction exists.

git's default Myers is not always minimal. Every pair in the search where
git changes more lines than the minimum is kept (`minimal` records the
minimum), plus the first 1,000 other pairs.

The tests never run git; they read the committed JSON. Run this script
from the repository root with git on PATH.
"""
import json
import os
import random
import subprocess
import tempfile

SEED = 20261208
SEARCH = 20000
PLAIN = 1000


def min_changed(a, b):
    prev = [0] * (len(b) + 1)
    for x in a:
        cur = [0] * (len(b) + 1)
        for j, y in enumerate(b):
            cur[j + 1] = prev[j] + 1 if x == y else max(prev[j + 1], cur[j])
        prev = cur
    return len(a) + len(b) - 2 * prev[len(b)]


def git_changed(tmp, a, b):
    for name, lines in (("old.txt", a), ("new.txt", b)):
        with open(os.path.join(tmp, name), "w") as f:
            f.write("".join(f"{v}\n" for v in lines))
    out = subprocess.run(
        ["git", "diff", "--no-index", "--numstat", "--diff-algorithm=myers",
         "old.txt", "new.txt"],
        cwd=tmp, capture_output=True, text=True).stdout.strip()
    if not out:
        return 0
    added, deleted, _ = out.split("\t")
    return int(added) + int(deleted)


def main():
    rng = random.Random(SEED)
    pairs = []
    plain = 0
    with tempfile.TemporaryDirectory() as tmp:
        for _ in range(SEARCH):
            a = [rng.randint(0, 8) for _ in range(rng.randint(0, 30))]
            b = [rng.randint(0, 8) for _ in range(rng.randint(0, 30))]
            g = git_changed(tmp, a, b)
            m = min_changed(a, b)
            if g != m or plain < PLAIN:
                pairs.append({"old": a, "new": b, "changed": g, "minimal": m})
                if g == m:
                    plain += 1
    version = subprocess.run(["git", "--version"], capture_output=True,
                             text=True).stdout.strip()
    data = {"generator": "scripts/gen-myers-counts.py", "git": version,
            "seed": SEED, "pairs": pairs}
    path = os.path.join("Tests", "Fixtures", "myers-counts.json")
    with open(path, "w") as f:
        f.write("{\n")
        for key in ("generator", "git", "seed"):
            f.write(f'  "{key}": {json.dumps(data[key])},\n')
        f.write('  "pairs": [\n')
        f.write(",\n".join("    " + json.dumps(p, separators=(",", ":"))
                           for p in pairs))
        f.write("\n  ]\n}\n")
    worse = sum(1 for p in pairs if p["changed"] != p["minimal"])
    print(f"wrote {len(pairs)} pairs ({worse} where git is not minimal)")


if __name__ == "__main__":
    main()
