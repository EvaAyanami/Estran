#!/bin/bash
# Builds, signs, notarizes and packs a version that opens on any Mac.
# Usage: release.sh 1.0.0
# Needs a "Developer ID Application" certificate and a notarytool profile named "estran" (docs/RELEASE.md).
set -euo pipefail
cd "$(dirname "$0")/.."
profile=${ESTRAN_NOTARY_PROFILE:-estran}

version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: release.sh 1.0.0" >&2; exit 2; }

# Everything that can be missing is checked before anything is changed.
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
[ -n "$identity" ] || { echo "No Developer ID Application certificate in the keychain. See docs/RELEASE.md." >&2; exit 1; }
xcrun notarytool history --keychain-profile "$profile" >/dev/null ||
    { echo "The notarytool profile \"$profile\" does not work. See docs/RELEASE.md." >&2; exit 1; }

# Exits with an error when Apple refuses the file; notarytool itself does not.
notarize() {
    local answer
    answer=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json)
    if [ "$(plutil -extract status raw - <<<"$answer")" != Accepted ]; then
        xcrun notarytool log "$(plutil -extract id raw - <<<"$answer")" --keychain-profile "$profile" >&2
        exit 1
    fi
}

Scripts/test.sh
for plist in Resources/*-Info.plist; do
    plutil -replace CFBundleShortVersionString -string "$version" "$plist"
    plutil -replace CFBundleVersion -string "$version" "$plist"
done
Scripts/build.sh --universal --sign "$identity"

# The app gets its own ticket, so it opens offline once copied out of the disk image.
ditto -c -k --keepParent build/Estran.app build/Estran.zip
notarize build/Estran.zip
rm build/Estran.zip
xcrun stapler staple build/Estran.app

Scripts/dmg.sh
dmg=build/Estran-$version.dmg
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"

spctl --assess --type execute build/Estran.app
spctl --assess --type open --context context:primary-signature "$dmg"
shasum -a 256 "$dmg"
