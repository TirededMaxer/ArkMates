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
clang++ .build/obj/*.o -o .build/arkmates-export
if [[ "${1:-}" == "--install" ]]; then
    dest="$HOME/Library/Application Support/io.github.TirededMaxer.ArkMates/Tools"
    mkdir -p "$dest"
    install -m 755 .build/arkmates-export "$dest/"
    cp .build/runtime/LICENSE "$dest/Spine-LICENSE"
fi
