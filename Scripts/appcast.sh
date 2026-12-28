#!/bin/bash
# Prepare a signed update feed locally. Publishing is a separate release step.
set -euo pipefail
cd "$(dirname "$0")/.."
info=build/pixel-stage/Pixel.app/Contents/Info.plist
feed=$(plutil -extract SUFeedURL raw "$info")
[[ "$feed" == https://*/appcast.xml ]]
plutil -extract SUPublicEDKey raw "$info" >/dev/null
version=$(plutil -extract CFBundleShortVersionString raw "$info")
name="Pixel-$version-arm64.dmg"
(cd build && shasum -a 256 -c "$name.sha256")
xcrun stapler validate "build/$name"
(cd build/vendor && echo 'd1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  sparkle.tar.xz' | shasum -a 256 -c -)
work=$(mktemp -d build/.update.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
tar xf build/vendor/sparkle.tar.xz -C "$work" ./bin/generate_appcast
mkdir "$work/updates"
ln "build/$name" "$work/updates/$name"
"$work/bin/generate_appcast" --download-url-prefix "${feed%appcast.xml}" "$work/updates"
grep -q 'sparkle:edSignature=' "$work/updates/appcast.xml"
mv "$work/updates/appcast.xml" build/appcast.xml
echo "Prepared build/appcast.xml for $feed"
