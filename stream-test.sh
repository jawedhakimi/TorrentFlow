set -e
cd "$(dirname "$0")"
bash Scripts/prepare-player.sh
mkdir -p build/MacOS
bash Scripts/embed-player.sh build
OBJECT=build/TestEngine.o bash Scripts/compile.sh -DLOCAL_TEST
swiftc -F build/vendor -framework VLCKit -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/StreamCheck.swift Sources/{Catalog,Library,Playback,MoviePlayer,Features,Segments,ProfileTools,VPN,Series,Vault,Party,Pixel,PlayerExtras,Trailer}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/MacOS/stream
/opt/homebrew/bin/python3.15 Tests/stream.py
FLOW_FORMAT=mkv /opt/homebrew/bin/python3.15 Tests/stream.py
swiftc -F build/vendor -framework VLCKit -D SESSION_TEST -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/SessionCheck.swift Sources/{Catalog,Library,Playback,MoviePlayer,Features,Segments,ProfileTools,VPN,Series,Vault,Party,Pixel,PlayerExtras,Trailer}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/MacOS/session
FLOW_SESSION_TEST=1 /opt/homebrew/bin/python3.15 Tests/stream.py
FLOW_KEEP_TEST=1 FLOW_SESSION_TEST=1 /opt/homebrew/bin/python3.15 Tests/stream.py
swiftc -F build/vendor -framework VLCKit -D SESSION_TEST -module-cache-path build/cache -import-objc-header Sources/Bridge.h Tests/ContinueCheck.swift Sources/{Catalog,Library,Playback,MoviePlayer,Features,Segments,ProfileTools,VPN,Series,Vault,Party,Pixel,PlayerExtras,Trailer}.swift build/TestEngine.o -lc++ $(pkg-config --libs libtorrent-rasterbar) -o build/MacOS/continuecheck
FLOW_CONTINUE_TEST=1 /opt/homebrew/bin/python3.15 Tests/stream.py
