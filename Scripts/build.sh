#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH"
mkdir -p .build/obj dist
bash Scripts/exporter.sh
app="dist/ArkMates.app/Contents"
rm -f "$app/Resources/Spine-LICENSE"
mkdir -p "$app/MacOS" "$app/Resources/Example"
if [[ ! -f "$app/Resources/ArkMates.icns" || Scripts/Icon.swift -nt "$app/Resources/ArkMates.icns" ]]; then
  mkdir -p .build/ArkMates.iconset
  swift Scripts/Icon.swift .build/ArkMates.iconset
  iconutil -c icns .build/ArkMates.iconset -o "$app/Resources/ArkMates.icns"
fi
cp Resources/Info.plist "$app/"
cp LICENSE NOTICE.md "$app/Resources/"

if [[ ! -f "$app/Resources/Example/Mochi.json" || Scripts/Companion.swift -nt "$app/Resources/Example/Mochi.json" ]]; then
  swift Scripts/Companion.swift "$app/Resources/Example"
fi
sample="$app/Resources/Example/Mochi"
.build/arkmates-export "$sample.atlas" "$sample.json" json "$sample.arkmotion"
swiftc -swift-version 5 -O -import-objc-header Bridge/Spine.h Sources/*.swift -o "$app/MacOS/ArkMates"
codesign --force --sign - "dist/ArkMates.app"
