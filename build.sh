#!/bin/bash
set -e
cd "$(dirname "$0")"
bash Scripts/prepare-player.sh
bash Scripts/compile.sh
app=build/TorrentFlow.app/Contents
mkdir -p "$app/MacOS"
cp Sources/Info.plist "$app/"
mkdir -p "$app/Resources"
cp Sources/TorrentFlow.icns "$app/Resources/"
bash Scripts/prepare-updater.sh
swiftc -F build/vendor -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -framework VLCKit -module-cache-path build/cache -target arm64-apple-macos15.0 -import-objc-header Sources/Bridge.h Sources/*.swift build/Engine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o "$app/MacOS/TorrentFlow"
bash Scripts/embed-player.sh "$app"
contents="$app"
ditto build/vendor/Sparkle.framework "$contents/Frameworks/Sparkle.framework"
cp build/vendor/LICENSE "$contents/Resources/Licenses/Sparkle.txt"
codesign --force --sign - build/TorrentFlow.app
