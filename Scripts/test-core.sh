#!/bin/sh
set -eu
if [ "$#" -lt 1 ] || [ -z "$1" ]; then
    echo 'Usage: Scripts/test-core.sh SIMULATOR_UDID [xcodebuild options]' >&2
    exit 64
fi
IAD_SIMULATOR_UDID=$1
shift
IAD_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$IAD_ROOT/.build/results"
xcodegen generate --spec "$IAD_ROOT/Examples/project.yml"
exec xcodebuild test \
  -project "$IAD_ROOT/Examples/iAdExamples.xcodeproj" \
  -scheme iAdVerification \
  -destination "platform=iOS Simulator,id=$IAD_SIMULATOR_UDID" \
  -derivedDataPath "$IAD_ROOT/.build/xcode-core" \
  -resultBundlePath "$IAD_ROOT/.build/results/core-$(date +%s).xcresult" \
  "$@"
