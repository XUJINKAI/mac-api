#!/bin/sh
set -eu
cd "$(dirname "$0")"
mode=release
if [ "$#" -gt 0 ] && [ "$1" = "--debug" ]; then mode=debug; fi
npm ci --prefix Web --ignore-scripts --no-audit --no-fund
npm run build --prefix Web
swift build -c "$mode" --product Monitor
bin=$(swift build -c "$mode" --show-bin-path)
codesign --force --sign - "$bin/libMonitor.dylib"
node Tools/Pack.mjs "$bin/libMonitor.dylib"
# SwiftPM does not track files passed to ld, so give each payload its own link arguments.
hash=$(shasum -a 256 .build/assets.json Tools/Info.plist | shasum | cut -d' ' -f1)
ln -sf assets.json ".build/assets-$hash.json"
swift build -c "$mode" --product mac-api \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$PWD/Tools/Info.plist" \
    -Xlinker -sectcreate -Xlinker __DATA_CONST -Xlinker __mac_api -Xlinker "$PWD/.build/assets-$hash.json"
mkdir -p dist
cp "$bin/mac-api" dist/mac-api
codesign --force --sign - dist/mac-api
codesign --verify --strict dist/mac-api
