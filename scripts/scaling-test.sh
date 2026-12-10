#!/usr/bin/env bash
# M8 scaling test: time each algorithm on 10,000 and on 40,000 lines and
# fail if the larger run takes more than 8 times as long. Linear work on 4x
# the lines costs about 4x the time; quadratic work costs about 16x.
set -euo pipefail

cd "$(dirname "$0")/.."

swift build -c release

SMALL=10000
LARGE=40000
LIMIT=8

echo "==> scaling test (${SMALL} vs ${LARGE} lines, limit ${LIMIT}x)"

for algo in myers patience histogram gnu; do
    t_small=$(.build/release/DiffBench --scale "$algo" "$SMALL" 2>/dev/null | tail -1)
    t_large=$(.build/release/DiffBench --scale "$algo" "$LARGE" 2>/dev/null | tail -1)
    ratio=$(echo "$t_small $t_large" | awk '{printf "%.2f", $2/$1}')
    ok=$(echo "$t_small $t_large $LIMIT" | awk '{print ($2 <= $1 * $3) ? "ok" : "FAIL"}')
    echo "    $algo: ${t_small}s -> ${t_large}s (x${ratio}) $ok"
    if [ "$ok" != "ok" ]; then
        echo "scaling test FAILED: $algo took more than ${LIMIT}x on 4x the lines"
        exit 1
    fi
done

echo "==> scaling test: OK"