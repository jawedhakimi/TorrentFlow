#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/vendor
cd build/vendor
if [[ ! -f sparkle.tar.xz ]]; then
    curl -fsSL --retry 2 -o sparkle.tar.xz.part https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz
    mv sparkle.tar.xz.part sparkle.tar.xz
fi
echo 'd1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  sparkle.tar.xz' | shasum -a 256 -c -
tar xf sparkle.tar.xz ./Sparkle.framework ./LICENSE
