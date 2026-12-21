#!/bin/bash
set -e
bash compile.sh
app=build/TorrentFlow.app/Contents
mkdir -p "$app/MacOS"
cp Sources/Info.plist "$app/"
mkdir -p "$app/Resources"
cp Sources/TorrentFlow.icns "$app/Resources/"
swiftc -module-cache-path build/cache -target arm64-apple-macos15.0 -import-objc-header Sources/Bridge.h Sources/*.swift build/Engine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o "$app/MacOS/TorrentFlow"
codesign --force --sign - build/TorrentFlow.app
