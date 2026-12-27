#!/bin/bash
# Runs built UI tests on a simulator: touch-tests.sh <simulator id> <name of the result> <tests>
# Expects the build in $RUNNER_TEMP/build and leaves $RUNNER_TEMP/<name>.xcresult.
set -euo pipefail
cd "$(dirname "$0")/.."
log="$RUNNER_TEMP/$2.log"

run() {
  rm -rf "$RUNNER_TEMP/$2.xcresult"
  xcodebuild test-without-building -project App/PocketCAD.xcodeproj -scheme PocketCAD \
    -destination "id=$1" -derivedDataPath "$RUNNER_TEMP/build" -only-testing:"$3" \
    -parallel-testing-enabled NO -resultBundlePath "$RUNNER_TEMP/$2.xcresult" | tee "$log"
}

if run "$@"; then exit 0; fi
# Now and then Xcode does not even start the test runner. Only then is there a second try.
if grep -q "^Test Case .* started" "$log"; then exit 1; fi
echo "No test started. Trying once more."
run "$@"
