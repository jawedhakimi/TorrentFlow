#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/pixel-stage/Pixel.app
codesign --verify --deep --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]]
name="Pixel-$version-arm64.dmg"
mkdir -p "build/pixel-stage/Watch Party"
cp Scripts/party-relay.py WATCH-PARTY.md "build/pixel-stage/Watch Party/"
# Keep the last working installer until the replacement passes verification.
work=$(mktemp -d build/.package.XXXXXXXX)
trap 'rm -f "$work/$name" "$work/$name.sha256"; rmdir "$work"' EXIT
hdiutil create -volname Pixel -srcfolder build/pixel-stage -fs HFS+ -format UDZO "$work/$name"
if [[ -n "${PIXEL_DEVELOPER_ID:-}" ]]; then
    : "${PIXEL_NOTARY_PROFILE:?Set PIXEL_NOTARY_PROFILE to the notarytool Keychain profile}"
    codesign --sign "$PIXEL_DEVELOPER_ID" --timestamp "$work/$name"
    xcrun notarytool submit "$work/$name" --keychain-profile "$PIXEL_NOTARY_PROFILE" --wait
    xcrun stapler staple "$work/$name"
    xcrun stapler validate "$work/$name"
fi
hdiutil verify "$work/$name"
(cd "$work" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
mv -f "$work/$name" "$work/$name.sha256" build/
for old in build/{Pixel,TorrentFlow}-*-arm64.dmg{,.sha256}; do
    [[ -f "$old" && "$old" != "build/$name" && "$old" != "build/$name.sha256" ]] || continue
    if [[ "$old" =~ ^build/(Pixel|TorrentFlow)-[0-9]+(\.[0-9]+)*-arm64\.dmg(\.sha256)?$ ]]; then rm -f "$old"; fi
done
