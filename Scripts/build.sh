#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=13.0
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH"
mkdir -p .build/obj dist
python3 Scripts/fetch.py
export RUNTIME="$PWD/.build/runtime/spine-cpp/spine-cpp"
compile_source() {
  local obj=".build/obj/$(basename "$1").o"
  if [[ ! -f "$obj" || "$1" -nt "$obj" || Bridge/Spine.h -nt "$obj" || Scripts/spine.lock -nt "$obj" ]]; then
    clang++ -std=c++17 -DNDEBUG -O2 -I"$RUNTIME/include" -c "$1" -o "$obj"
  fi
}
export -f compile_source
printf '%s\n' "$RUNTIME"/src/spine/*.cpp Bridge/*.cpp | xargs -P 6 -n 1 bash -c 'compile_source "$1"' _
app="dist/ArkMates.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources/Example"
cp Resources/Info.plist "$app/"
cp LICENSE NOTICE.md "$app/Resources/"
cp .build/runtime/LICENSE "$app/Resources/Spine-LICENSE"
if [[ ! -f "$app/Resources/Example/Mochi.json" || Scripts/Companion.swift -nt "$app/Resources/Example/Mochi.json" ]]; then
  swift Scripts/Companion.swift "$app/Resources/Example"
fi
swiftc -swift-version 5 -O -import-objc-header Bridge/Spine.h Sources/*.swift .build/obj/*.o -lc++ -o "$app/MacOS/ArkMates"
codesign --force --sign - "dist/ArkMates.app"
