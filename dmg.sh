#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dmg=build/Pixel-2.3.0-arm64.dmg
codesign --verify --deep --strict build/pixel-stage/Pixel.app
mkdir -p "build/pixel-stage/Watch Party"
cp Scripts/party-relay.py WATCH-PARTY.md "build/pixel-stage/Watch Party/"
hdiutil create -ov -volname Pixel -srcfolder build/pixel-stage -fs HFS+ -format UDZO "$dmg"
hdiutil verify "$dmg"
(cd build && shasum -a 256 Pixel-2.3.0-arm64.dmg > Pixel-2.3.0-arm64.dmg.sha256)
