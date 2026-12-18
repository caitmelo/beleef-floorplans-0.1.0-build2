#!/bin/bash
# Local builds only. No archive, provisioning, keychain, account or distribution commands.
set -eu
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]] || ! command -v xcodebuild >/dev/null 2>&1; then
    printf '%s\n' "Use a Mac with full Xcode and an iOS 17 or later simulator runtime."
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/BeleefChecks.XXXXXXXX")
echo "Local build output: $work"
xcodebuild -version
xcodebuild -list -project Beleef.xcodeproj
swift test --package-path "$PWD" --scratch-path "$work/core"
xcodebuild -project Beleef.xcodeproj -scheme Beleef -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/device" CODE_SIGNING_ALLOWED=NO build
if [[ -z "${1:-}" ]]; then
    echo 'Supply an iPhone simulator UDID as the first argument to run the app-hosted tests.'
    xcrun simctl list devices available
    exit 0
fi
xcodebuild -project Beleef.xcodeproj -scheme Beleef -configuration Debug \
    -destination "platform=iOS Simulator,id=$1" -derivedDataPath "$work/simulator" \
    -resultBundlePath "$work/Beleef.xcresult" -parallel-testing-enabled NO test
echo "Finished. Review the device build and simulator test logs in $work."
