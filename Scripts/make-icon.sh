#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
icons=build/TorrentFlow.iconset
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        pixels=$((size*scale))
        sips -z "$pixels" "$pixels" Artwork/TorrentFlow.png --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o Sources/TorrentFlow.icns
