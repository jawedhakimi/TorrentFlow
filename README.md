# TorrentFlow

Open build/TorrentFlow-2.0-arm64.dmg and drag TorrentFlow into Applications. Quit any older copy before starting the new one. The standalone build requires Apple silicon and macOS 27 or later. No Homebrew runtime is needed. The app is ad hoc signed and has not been notarized.

To rebuild the standalone app and disk image on the development Mac, run `bash standalone.sh && bash dmg.sh` after installing the build dependencies below. The packaged app is in build/standalone/TorrentFlow.app. The separate build.sh script produces a development build only.

## Discover

Discover loads movie and series shelves from Cinemeta. Type in the toolbar to search. Open a poster to request torrent sources from Torrentio. Pick an episode for series, filter by quality or release text, and choose Download. Review the destination and file scope before adding. A release without a file index downloads the whole torrent. A torrent already in the queue cannot be added twice, including another episode from the same pack. Remove the first transfer when finished before adding another episode.

The + control on the spotlight and the watchlist button in details save metadata locally. Sources and privacy accepts a public HTTPS Stremio manifest with BitTorrent info hashes. Searches and title IDs are sent to external services. Do not enter credentials. Streaming-only or debrid URLs are excluded. Peer and size information is provider-reported. Preview depends on AVKit compatibility and available data. Use Reveal for incompatible files.

## Usage

 Use ⌘O to choose a torrent or ⌘N to paste a magnet link. Select a destination before adding. Transfers seed until paused or removed. Removal keeps files on disk. Use a dedicated download directory and only share files you have permission to distribute.

Select a transfer to inspect connected peers, reveal files, or change limits and scheduling. Tags live in TorrentFlow. The schedule specifies a one-time start while the app runs, with overdue jobs starting on relaunch. State is stored under ~/Library/Application Support/TorrentFlow. Zero speed limits mean unlimited. AVKit preview requires a supported container and enough downloaded data. ClamAV scans are optional, manual, and require clamscan in /usr/local/bin, /opt/local/bin, or /opt/homebrew/bin with current definitions.

## Build on Apple silicon

Install Apple command-line tools, Homebrew, and run these commands from this folder.

    brew install libtorrent-rasterbar pkgconf
    bash build.sh

The included Xcode project uses the same sources and Homebrew paths. Regenerate with xcodegen generate after changing project.yml. The target minimum is macOS 15. Use dependencies compiled for your OS. The development build is ad hoc signed, unsandboxed, and dynamically linked to Homebrew libtorrent 2.1 and OpenSSL 4. It is not a portable or notarized distribution.

## Integration test

Run bash test.sh with Homebrew Python 3.15 and the libtorrent Python binding. The test uses temporary data and localhost ports 48976 and 48977. Discovery and router port mapping are disabled in the test. The test checks duplicate rejection, local transfer, resume after engine restart, and byte equality.
