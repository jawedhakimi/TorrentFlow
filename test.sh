set -e
cd "$(dirname "$0")"
OBJECT=build/TestEngine.o bash Scripts/compile.sh -DLOCAL_TEST
swiftc -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/main.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/test
/opt/homebrew/bin/python3.15 Tests/seed.py
