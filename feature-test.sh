#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build/MacOS
bash Scripts/prepare-player.sh
bash Scripts/embed-player.sh build
OBJECT=build/TestEngine.o bash Scripts/compile.sh -DLOCAL_TEST
swiftc -F build/vendor -framework VLCKit -D SESSION_TEST -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/FeatureCheck.swift Sources/{Catalog,Library,Playback,MoviePlayer,Features,Segments,ProfileTools,VPN,Series,Vault,Party,Pixel,PlayerExtras,BrowseTools,Discovery,Trailer}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/MacOS/features
bin="$PWD/build/MacOS/features"
work=$(mktemp -d)
cd "$work"
"$bin"
