#!/bin/bash
# Builds build/Estran.app.
#   --universal        arm64 and x86_64 (default: this Mac's architecture)
#   --sign IDENTITY    Developer ID identity (default: ad hoc, for this Mac only)
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh

archs=("$(uname -m)")
identity="-"
while [ $# -gt 0 ]; do
    case "$1" in
        --universal) archs=(arm64 x86_64) ;;
        --sign) identity="$2"; shift ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

pids=()
for arch in "${archs[@]}"; do
    for product in Estran EstranStudio; do
        swift build -c release --triple "$arch-apple-macosx14.0" --scratch-path ".build/release-$arch" --product "$product" --quiet
    done &
    pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done

binary() { # name, destination
    local inputs=()
    for arch in "${archs[@]}"; do
        inputs+=("$(swift build -c release --triple "$arch-apple-macosx14.0" --scratch-path ".build/release-$arch" --show-bin-path)/$1")
    done
    lipo -create "${inputs[@]}" -output "$2"
    strip -x "$2" 2>/dev/null
}

app=build/Estran.app
studio=$app/Contents/Helpers/Estran.app
rm -rf "$app"
mkdir -p "$app/Contents/"{MacOS,Resources} "$studio/Contents/"{MacOS,Resources}

binary Estran "$app/Contents/MacOS/Estran"
binary EstranStudio "$studio/Contents/MacOS/EstranStudio"

for pair in "$app:Estran" "$studio:EstranStudio"; do
    Scripts/copy-resources.sh "${pair%%:*}" "${pair##*:}"
    cp "Resources/${pair##*:}-Info.plist" "${pair%%:*}/Contents/Info.plist"
done

timestamp=--timestamp
[ "$identity" = "-" ] && timestamp=--timestamp=none
for bundle in "$studio" "$app"; do
    codesign --force --options runtime "$timestamp" --sign "$identity" "$bundle"
done
codesign --verify --strict --deep "$app"
echo "$app  $(lipo -archs "$app/Contents/MacOS/Estran")  $(du -sh "$app" | cut -f1)"
