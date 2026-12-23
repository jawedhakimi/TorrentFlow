#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage=build/standalone
app="$stage/TorrentFlow.app"
c="$app/Contents"
fw="$c/Frameworks"
bin="$c/MacOS/TorrentFlow"
licenses="$c/Resources/Licenses"
mkdir -p "$fw" "$licenses" "$c/MacOS"
bash Scripts/prepare-player.sh
bash Scripts/compile.sh
cp Sources/Info.plist "$c/"
cp Sources/TorrentFlow.icns "$c/Resources/"
plutil -replace LSMinimumSystemVersion -string 27.0 "$c/Info.plist"
bash Scripts/prepare-updater.sh
swiftc -F build/vendor -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -framework VLCKit -module-cache-path build/cache -target arm64-apple-macos27.0 -import-objc-header Sources/Bridge.h Sources/*.swift build/Engine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o "$bin"
cp /opt/homebrew/opt/libtorrent-rasterbar/LICENSE "$licenses/libtorrent.txt"
cp /opt/homebrew/opt/openssl@4/LICENSE.txt "$licenses/OpenSSL.txt"
for path in /opt/homebrew/opt/libtorrent-rasterbar/lib/libtorrent-rasterbar.2.1.dylib /opt/homebrew/opt/openssl@4/lib/lib{ssl,crypto}.4.dylib; do
    cp -L "$path" "$fw/"
done
chmod u+w "$fw"/*.dylib
deps() { otool -L "$1" | tail -n +2 | awk '{print $1}'; }
for file in "$fw"/*.dylib "$bin"; do
    if [[ "$file" != "$bin" ]]; then
        install_name_tool -id "@rpath/${file##*/}" "$file"
    fi
    for dep in $(deps "$file"); do
        case "$dep" in
            /opt/homebrew/*)
                test -f "$fw/${dep##*/}"
                install_name_tool -change "$dep" "@executable_path/../Frameworks/${dep##*/}" "$file" ;;
            /usr/lib/*|/System/Library/*|@rpath/*|@loader_path/../Frameworks/VLCKit.framework/Versions/A/VLCKit) ;;
            *) echo "Unexpected dependency $dep"; exit 1 ;;
        esac
    done
    codesign --force --sign - "$file"
done
bash Scripts/embed-player.sh "$c"
contents="$c"
ditto build/vendor/Sparkle.framework "$contents/Frameworks/Sparkle.framework"
cp build/vendor/LICENSE "$contents/Resources/Licenses/Sparkle.txt"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ln -sfn /Applications "$stage/Applications"
