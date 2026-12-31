#!/bin/bash
# Usage: copy-resources.sh <bundle.app> <Estran|EstranStudio>. Called by build.sh and by the Xcode project.
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh
target=$1/Contents/Resources
mkdir -p "$target" build
if [ ! build/AppIcon.icns -nt Resources/Brand/AppIcon.svg ]; then
    swift Scripts/make-icon.swift Resources/Brand/AppIcon.svg build/AppIcon.icns
fi
cp build/AppIcon.icns "$target/"
cp -R Resources/*.lproj "$target/"
if [ "$2" = Estran ]; then
    cp -R Resources/Wallpapers "$target/"
    cp Resources/Brand/MenuBar.svg "$target/"
fi
