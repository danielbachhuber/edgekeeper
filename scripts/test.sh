#!/bin/bash
# Runs the tests. With only Apple's command line tools installed, Swift Testing
# lives outside the default search path, and its Foundation add-on is incomplete,
# so point the compiler at the framework and skip the add-on.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  F="$(xcode-select -p)/Library/Developer/Frameworks"
  exec swift test \
    -Xswiftc -F -Xswiftc "$F" \
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
    -Xlinker -F -Xlinker "$F" \
    -Xlinker -rpath -Xlinker "$F" \
    "$@"
fi

exec swift test "$@"
