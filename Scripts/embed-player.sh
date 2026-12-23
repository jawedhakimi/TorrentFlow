#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dst="$1/Frameworks/VLCKit.framework"
mkdir -p "$1/Frameworks" "$1/Resources/Licenses"
ditto --arch arm64 build/vendor/VLCKit.framework "$dst"
cp build/vendor/VLCKit.txt "$1/Resources/Licenses/"
codesign --force --sign - "$dst"
