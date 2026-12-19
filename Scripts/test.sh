#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/build.sh
python3 Tests/fixture.py .build/fixture
app=".build/ArkMatesTests.app"
id="io.github.TirededMaxer.ArkMates.$$.Tests"
trap 'rm -rf "$app" "$HOME/Library/Application Support/$id" "$HOME/Library/Caches/$id" "$HOME/Library/Preferences/$id.plist" "$HOME/Library/Saved Application State/$id.savedState"' EXIT
ditto dist/ArkMates.app "$app"
plutil -replace CFBundleIdentifier -string "$id" "$app/Contents/Info.plist"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swiftc -swift-version 5 -O -D TESTING -import-objc-header Bridge/Spine.h Sources/*.swift Tests/*.swift -o "$app/Contents/MacOS/ArkMates"
codesign --force -s - "$app"
"$app/Contents/MacOS/ArkMates"
