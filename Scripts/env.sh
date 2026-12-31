# Sourced by the other scripts. Without Xcode, SDK 27 lacks the SwiftUI macro plug-in,
# so the Command Line Tools have to build against SDK 26.
if [ -z "${SDKROOT:-}" ] && ! xcodebuild -version >/dev/null 2>&1; then
    sdk=$(ls -d "$(xcode-select -p)"/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
    [ -n "$sdk" ] && export SDKROOT="$sdk"
fi
