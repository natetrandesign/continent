#!/usr/bin/env bash
# Runs the unit tests. With only the Command Line Tools installed (no Xcode), SwiftPM
# doesn't find Swift Testing on its own, so point it at the framework.
set -euo pipefail
cd "$(dirname "$0")/.."

clt="/Library/Developer/CommandLineTools/Library/Developer"
if [[ -d "$clt/Frameworks/Testing.framework" ]] && ! xcode-select -p | grep -q "Xcode"; then
  swift test \
    -Xswiftc -F -Xswiftc "$clt/Frameworks" \
    -Xlinker -F -Xlinker "$clt/Frameworks" \
    -Xlinker -rpath -Xlinker "$clt/Frameworks" \
    -Xlinker -rpath -Xlinker "$clt/usr/lib" \
    "$@"
else
  swift test "$@"
fi
