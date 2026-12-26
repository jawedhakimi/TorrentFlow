#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/Pixel.iconset Artwork
swift -module-cache-path build/cache Scripts/PixelIcon.swift
iconutil -c icns build/Pixel.iconset -o Sources/Pixel.icns
