#!/bin/bash
# Packs build/Estran.app into build/Estran-<version>.dmg. Run build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(plutil -extract CFBundleShortVersionString raw build/Estran.app/Contents/Info.plist)
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
cp -R build/Estran.app "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname Estran -srcfolder "$staging" -format ULFO -ov "build/Estran-$version.dmg"
hdiutil verify -quiet "build/Estran-$version.dmg"
echo "build/Estran-$version.dmg  $(du -h "build/Estran-$version.dmg" | cut -f1)"
