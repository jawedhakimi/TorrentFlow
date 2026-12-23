#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dmg=build/TorrentFlow-2.1.10-arm64.dmg
codesign --verify --deep --strict build/standalone/TorrentFlow.app
hdiutil create -ov -volname TorrentFlow -srcfolder build/standalone -fs HFS+ -format UDZO "$dmg"
hdiutil verify "$dmg"
(cd build && shasum -a 256 TorrentFlow-2.1.10-arm64.dmg > TorrentFlow-2.1.10-arm64.dmg.sha256)
