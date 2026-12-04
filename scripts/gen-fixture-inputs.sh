#!/usr/bin/env bash
# Create the fixture input pairs under Tests/Fixtures/<case>/{old,new}.txt.
# Content is deterministic (fixed seeds) so the committed inputs are stable.
set -euo pipefail
cd "$(dirname "$0")/.."
FIX=Tests/Fixtures

mk() { # mk <case> <old-content> <new-content>
    local c="$1"; shift
    mkdir -p "$FIX/$c"
    printf '%s' "$1" > "$FIX/$c/old.txt"
    printf '%s' "$2" > "$FIX/$c/new.txt"
}

# Empty files: both empty.
mkdir -p "$FIX/empty-files"
: > "$FIX/empty-files/old.txt"
: > "$FIX/empty-files/new.txt"

# No trailing newline on the changed line.
mk no-trailing-newline \
  "line one
line two
line three" \
  "line one
line two
line three changed"

# CRLF line endings.
mk crlf \
  $'alpha\r\nbeta\r\ngamma\r\n' \
  $'alpha\r\nbeta changed\r\ngamma\r\n'

# Only additions.
mk only-additions \
  "keep one
keep two" \
  "keep one
added a
added b
keep two"

# Only deletions.
mk only-deletions \
  "keep one
drop a
drop b
keep two" \
  "keep one
keep two"

# A moved block (same lines relocated).
mk moved-block \
  "header
block A
block A
block A
middle
footer" \
  "header
middle
block A
block A
block A
footer"

# Repeated lines (ambiguity for patience/histogram).
mk repeated-lines \
  "x
y
x
y
x
y
x" \
  "x
y
x
y
x
y
x
y
x"

# Unicode content.
mk unicode \
  "héllo wörld
日本語のテキスト
emoji 🚀 line" \
  "héllo wörld
日本語のテキスト changed
emoji 🚀 line
nueva línea"

# A larger, structured case with many changes.
mk structured \
  "func a() {
    let x = 1
    let y = 2
    return x + y
}
func b() {
    let x = 3
    let y = 4
    return x * y
}
func c() {
    return 0
}" \
  "func a() {
    let x = 1
    let y = 2
    return x - y
}
func b() {
    let x = 3
    let y = 4
    let z = 5
    return x * y + z
}
func d() {
    return 42
}"

# Seeded random pairs. Use a pure LCG in awk (no srand/rand) so the output is
# identical on every platform and run.
gen_random() { # gen_random <case> <seed> <lines>
    local c="$1" seed="$2" lines="$3"
    mkdir -p "$FIX/$c"
    awk -v seed="$seed" -v n="$lines" 'BEGIN {
        s = seed % 2147483647;
        for (i = 0; i < n; i++) {
            s = (s * 48271) % 2147483647;
            r = s / 2147483647;
            if (r < 0.2) print "remove-me-" i;
            else if (r < 0.4) print "keep-" int(r * 1000);
            else {
                s = (s * 48271) % 2147483647;
                print "line-" i "-" int((s / 2147483647) * 10000);
            }
        }
    }' > "$FIX/$c/old.txt"
    awk -v seed="$((seed + 1))" -v n="$lines" 'BEGIN {
        s = seed % 2147483647;
        for (i = 0; i < n; i++) {
            s = (s * 48271) % 2147483647;
            r = s / 2147483647;
            if (r < 0.2) print "inserted-" i;
            else if (r < 0.4) print "keep-" int(r * 1000);
            else {
                s = (s * 48271) % 2147483647;
                print "line-" i "-" int((s / 2147483647) * 10000);
            }
        }
    }' > "$FIX/$c/new.txt"
}

gen_random random-001 1001 40
gen_random random-002 2002 40
gen_random random-003 3003 40

echo "==> fixture inputs created"
