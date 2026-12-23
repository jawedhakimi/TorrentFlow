#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
vendor=build/vendor
mkdir -p "$vendor"
archive="$vendor/vlc.tar.xz"
if [[ ! -f "$archive" ]]; then
    curl -fsSL --retry 2 -o "$archive.part" https://download.videolan.org/pub/cocoapods/prod/VLCKit-3.7.3-319ed2c0-79128878.tar.xz
    mv "$archive.part" "$archive"
fi
echo "019afdae4e2e2d0f3ac325fac8f7ba0af25dca70b9d157df7d60db88e0be8e5d  $archive" | shasum -a 256 -c -
pkg="$vendor/VLCKit - binary package"
tar -xf "$archive" -C "$vendor" "VLCKit - binary package/VLCKit.xcframework" "VLCKit - binary package/COPYING.txt"
ditto "$pkg/VLCKit.xcframework/macos-arm64_x86_64/VLCKit.framework" "$vendor/VLCKit.framework"
cp "$pkg/COPYING.txt" "$vendor/VLCKit.txt"
