set -e
OBJECT=build/TestEngine.o bash compile.sh -DLOCAL_TEST
swiftc -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/StreamCheck.swift Sources/{Catalog,Library,Playback}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/stream
/opt/homebrew/bin/python3.15 Tests/stream.py
swiftc -D SESSION_TEST -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/SessionCheck.swift Sources/{Catalog,Library,Playback}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/session
FLOW_SESSION_TEST=1 /opt/homebrew/bin/python3.15 Tests/stream.py
