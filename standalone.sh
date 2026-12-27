#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage=build/pixel-stage
app="$stage/Pixel.app"
c="$app/Contents"
fw="$c/Frameworks"
bin="$c/MacOS/Pixel"
licenses="$c/Resources/Licenses"
mkdir -p "$fw" "$licenses" "$c/MacOS"
args=(--sign -)
signing="Ad hoc · local preview"
if [[ -n "${PIXEL_DEVELOPER_ID:-}" ]]; then
    args=(--sign "$PIXEL_DEVELOPER_ID" --timestamp --options runtime)
    signing="Developer ID"
fi
bash Scripts/prepare-player.sh
bash Scripts/compile.sh
cp Sources/Info.plist "$c/"
if [[ -n "${PIXEL_UPDATE_FEED:-}" || -n "${PIXEL_UPDATE_PUBLIC_KEY:-}" ]]; then
    [[ "$PIXEL_UPDATE_FEED" == https://* ]]
    [[ $(printf '%s' "$PIXEL_UPDATE_PUBLIC_KEY" | base64 -D | wc -c) -eq 32 ]]
    plutil -insert SUFeedURL -string "$PIXEL_UPDATE_FEED" "$c/Info.plist"
    plutil -insert SUPublicEDKey -string "$PIXEL_UPDATE_PUBLIC_KEY" "$c/Info.plist"
    plutil -insert SUEnableAutomaticChecks -bool YES "$c/Info.plist"
    plutil -insert SUAutomaticallyUpdate -bool YES "$c/Info.plist"
fi
plutil -insert PixelSigning -string "$signing" "$c/Info.plist"
cp Sources/Pixel.icns "$c/Resources/"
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
    codesign --force "${args[@]}" "$file"
done
bash Scripts/embed-player.sh "$c"
contents="$c"
ditto build/vendor/Sparkle.framework "$contents/Frameworks/Sparkle.framework"
cp build/vendor/LICENSE "$contents/Resources/Licenses/Sparkle.txt"
bash Scripts/viewer.sh "$c"
if [[ -n "${PIXEL_DEVELOPER_ID:-}" ]]; then
    codesign --force "${args[@]}" "$fw/VLCKit.framework"
    codesign --force "${args[@]}" --preserve-metadata=entitlements "$fw/Sparkle.framework"
fi
codesign --force "${args[@]}" "$app"
codesign --verify --deep --strict "$app"
ln -sfn /Applications "$stage/Applications"
