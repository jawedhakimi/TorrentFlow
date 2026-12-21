#!/bin/bash
set -e
export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p build
clang++ -fobjc-arc -std=c++20 -I/opt/homebrew/include $(pkg-config --cflags libtorrent-rasterbar) "$@" -c Sources/Engine.mm -o "${OBJECT:-build/Engine.o}"
