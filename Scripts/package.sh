#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=dist/ArkMates.app
exe="$app/Contents/MacOS/ArkMates"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
arch=$(lipo -archs "$exe")
package="ArkMates-$version-macos-$arch.zip"
codesign --verify --deep --strict "$app"
if nm "$exe" | grep -E '(_amOpen|_amStep|__ZN5spine)' >/dev/null ||
   strings "$exe" | grep -F 'arkmates-export' >/dev/null ||
   find "$app" -name '*.arkmotion' -o -name 'arkmates-export' | grep . >/dev/null; then
  echo "Unexpected converter linkage" >&2
  exit 1
fi
ditto -c -k --keepParent --norsrc "$app" "dist/$package"
verify=$(mktemp -d "$PWD/.build/unpack.XXXXXX")
trap 'rm -rf "$verify"' EXIT
ditto -x -k "dist/$package" "$verify"
codesign --verify --deep --strict "$verify/ArkMates.app"
diff -rq "$app" "$verify/ArkMates.app"
(cd dist && shasum -a 256 "$package" > "$package.sha256" && cat "$package.sha256")
