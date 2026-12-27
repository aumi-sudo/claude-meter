#!/bin/zsh
# Builds the test copy and runs the checks. It keeps its own settings, apart from the real app's.
set -e
cd "${0:A:h}"
TEST=1 ./build.sh
"build/test/Claude Meter.app/Contents/MacOS/ClaudeMeter" --selftest
