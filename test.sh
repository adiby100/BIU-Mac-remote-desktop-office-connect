#!/bin/bash
# Runs the tests against the same optimized code that build.sh ships.
set -euo pipefail
cd "$(dirname "$0")"
chmod +x Tests/fake_ssh.py
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
swiftc -O -target "$(uname -m)-apple-macosx14.0" -D TESTING Sources/*.swift Tests/Tests.swift -o "$WORK/tests"
TEST_SSH="$PWD/Tests/fake_ssh.py" "$WORK/tests"
