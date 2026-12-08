#!/usr/bin/env python3
"""Record where git puts each changed line, after its compaction pass.

Writes Tests/Fixtures/compaction-vectors.json. Each vector is a pair of
short files built from a small vocabulary of lines (blank lines, braces,
and lines indented with spaces or a tab), so that changes can slide and
the indent heuristic matters. For each of git's three algorithms, the
vector records the 0-based indices of the changed lines in the old and
the new file, read from `git diff --no-index -U0`.

The tests never run git; they read the committed JSON. Run this script
from the repository root with git on PATH.
"""
import json
import os
import random
import re
import subprocess
import tempfile

SEED = 20261208
COUNT = 400
VOCAB = ["\n", "{\n", "}\n", "x\n", "  x\n", "  y\n", "    z\n", "\tw\n",
         "  }\n", "a\n"]
HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", re.M)


def changed(tmp, old, new, algo):
    for name, lines in (("old.txt", old), ("new.txt", new)):
        with open(os.path.join(tmp, name), "w") as f:
            f.write("".join(lines))
    out = subprocess.run(
        ["git", "diff", "--no-index", "-U0", "--diff-algorithm=" + algo,
         "old.txt", "new.txt"],
        cwd=tmp, capture_output=True, text=True).stdout
    a, b = [], []
    for m in HUNK.finditer(out):
        start1, n1 = int(m.group(1)), int(m.group(2) or 1)
        start2, n2 = int(m.group(3)), int(m.group(4) or 1)
        a += range(start1 - 1, start1 - 1 + n1)
        b += range(start2 - 1, start2 - 1 + n2)
    return {"old": a, "new": b}


def main():
    rng = random.Random(SEED)
    vectors = []
    with tempfile.TemporaryDirectory() as tmp:
        for _ in range(COUNT):
            old = [rng.choice(VOCAB) for _ in range(rng.randint(0, 25))]
            new = list(old)
            for _ in range(rng.randint(1, 4)):
                p = rng.randint(0, len(new))
                if rng.random() < 0.5:
                    new[p:p] = [rng.choice(VOCAB)
                                for _ in range(rng.randint(1, 4))]
                elif new:
                    del new[p:p + rng.randint(1, 3)]
            v = {"old": old, "new": new}
            for algo in ("myers", "patience", "histogram"):
                v[algo] = changed(tmp, old, new, algo)
            vectors.append(v)
    version = subprocess.run(["git", "--version"], capture_output=True,
                             text=True).stdout.strip()
    path = os.path.join("Tests", "Fixtures", "compaction-vectors.json")
    with open(path, "w") as f:
        f.write("{\n")
        f.write(f'  "generator": "scripts/gen-compaction-vectors.py",\n')
        f.write(f'  "git": {json.dumps(version)},\n')
        f.write(f'  "seed": {SEED},\n')
        f.write('  "vectors": [\n')
        f.write(",\n".join("    " + json.dumps(v, separators=(",", ":"))
                           for v in vectors))
        f.write("\n  ]\n}\n")
    print(f"wrote {len(vectors)} vectors")


if __name__ == "__main__":
    main()
