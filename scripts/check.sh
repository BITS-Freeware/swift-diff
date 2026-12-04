#!/usr/bin/env bash
# Run exactly what CI runs: build the package and run the test suite.
# M0: build + test. Later milestones add a quick benchmark mode here.
set -euo pipefail

cd "$(dirname "$0")/.."

echo "==> swift build"
swift build

echo "==> swift test"
swift test

echo "==> check.sh: OK"
