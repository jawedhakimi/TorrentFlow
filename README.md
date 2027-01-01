# Pixel

## Pixel 2.5

- **Playback** — More → Picture in picture keeps the video in the bottom-right corner while you browse. Restore expands it. Cinema mode enters full screen and hides controls sooner. Statistics compares the current download rate with estimated playback demand. Smart Pick retries available alternatives. Prepared episodes start as soon as the video is readable.
- **Settings → Playback** — Enable resume confirmation to choose Resume or Start over. Pixel remembers embedded audio and subtitle languages, subtitle size and speed per series. Temporary playback gets priority over saved background downloads. While the video is still downloading, other saved transfers are capped at 128 KiB/s each or their lower configured limit.
- **Skip cues** — Named chapters work immediately. For series over eight minutes, Pixel can also compare small visual fingerprints from the opening four minutes and final 150 seconds on this Mac. Repeated scenes across two episodes can offer a skip button on subsequent episodes. Timing, edits and playback speed affect matching. These cues never seek on their own.
- **Discover** — Drag a row by its handle under Settings → Layout, or use its arrows. Recently released and Top rated use the available catalog. Because you watched uses the latest watched title. Turn on muted hover trailers for available YouTube previews. Settings → Layout toggles compact sidebar labels. Use File → Add Transfer or Open Torrent to start transfers. Offline browsing switches to downloaded videos when the network is unavailable.
- **Search and library** — Search Wikidata by title, actor, director or keyword from search results. The external service receives the query and coverage varies. Right-click an episode to change its watched mark. The season checkmark menu handles released episodes together. Choose a collection cover from its titles in Edit collection.
- **Storage** — Settings → Transfers → Manage storage lists saved files and temporary cache groups. Clearing a group removes its temporary files together. Active caches are protected. Automatic cleanup reclaims the oldest idle caches below 2 GB free. The first Discover page and poster artwork are cached locally.
- **Profiles** — Viewing time starts with version 2.5. Export a JSON backup or restore a trusted backup. Select a folder in iCloud Drive on both Macs using the same profile name for optional sync. Changes are checked once a minute while the app is running and idle. If both copies changed, choose which to keep in Profiles. The JSON file contains viewing history, show preferences, favorite titles, collections and selected shared preferences. Keep the folder private. It excludes video files, transfer links and credentials. Select a source again on another Mac to resume at the saved position. Clearing history does not remove exported backups.
- **Release builds** — Provide PIXEL_UPDATE_FEED (an HTTPS URL ending in /appcast.xml), PIXEL_UPDATE_PUBLIC_KEY (the Sparkle EdDSA public key), PIXEL_DEVELOPER_ID and PIXEL_NOTARY_PROFILE to the packaging scripts. After building and notarizing the DMG, run bash Scripts/appcast.sh with the matching Sparkle key in the release Mac’s Keychain. It prepares build/appcast.xml for manual publication alongside the DMG. Local preview builds have no live feed.

## Pixel 2.4

- Open a series to read the overview and browse thumbnails by season. Select an episode to see its synopsis, recommended source, filters and download location. Episodes returns to the list. Upcoming episodes show a date until released.
- Settings → Layout → Sidebar lets you hide, reorder or restore destinations, including tags. The first visible destination opens at launch. Apply (⌘S) commits sidebar edits. Other settings save automatically.

- The Open films & TV only option in the Discover, Movies and TV Shows filter menu lists Blender Foundation films from [WebTorrent](https://webtorrent.io/free-torrents) and feature films and classic television marked public domain or CC0 by Internet Archive contributors. Archive entries are individual items, including individual episodes. Verify rights locally. Listings may lack safe torrent files or active peers. Search Archive from the results toolbar or switch these resources off in Settings → Resources.
- Settings → Playback → Search sources queries the public Stremio add-ons directory (popular, new and featured listings, up to 40 distinct pages per search) and the official Stremio registry. Directories can change or be unavailable. Filter by provider or host. Add checks the selected HTTPS manifest before saving it. A stream declaration does not guarantee torrent results. The first add-on fills an empty primary field. Others join the additional sources. Open collections are managed in Resources. No torrent source is enabled by default. Existing user-configured sources are retained. The title page links to Apple TV and a regional JustWatch search. These services show their own availability and prices.
- Settings → Security shows active uploads, VPN interface, stream cache, file screening, privacy and usage terms. Saved transfers pause on completion by default. Change the seeding limit there. Active transfers can still upload and all peers can observe network addresses. The engine blocks suspicious extensions, executable flags and symlinks, including bundled extras. Screening is not a malware scan.
- A required VPN must expose a connected tunnel interface through macOS. Pixel requests libtorrent interface binding and pauses on failed checks. Catalog, trailer and other app traffic is outside this control. Check routing independently.
- Optional Pixel Viewer in the standalone app opens completed MP4, MOV and M4V documents under App Sandbox with read-only document access. Live playback and the full-featured player remain in-process. Sandbox playback omits custom subtitles, watch parties and resume tracking.
- For distribution, set PIXEL_DEVELOPER_ID to a Developer ID Application identity and PIXEL_NOTARY_PROFILE to an existing notarytool Keychain profile before running both release scripts. This submits the release disk image to Apple. Local builds omit both variables and use ad hoc signing.

## Library and player

Pixel replaces TorrentFlow and retains its existing bundle identifier, application support folder and preference keys. Quit any other copy before opening Pixel. Both use the same local library.

- Use the top-left heart on a series to favorite it. The bell beside it turns new episode alerts on or off for that show independently of favorites. A filled bell means alerts are enabled. Watch Later includes favorites and titles saved with +. Your Shows on Discover includes previous series. The × hides a show from that row without clearing history. Use Settings → Layout to restore hidden shows, customize homepage rows, resize posters, switch to an icon sidebar and enable episode alerts. Pixel refreshes Cinemeta release dates every 30 minutes while open for the active profile. It queues up to 48 upcoming episodes with macOS so alerts can arrive after quitting. Click an alert to open the episode in Pixel. Schedule changes and newly announced dates require reopening Pixel. Private viewing pauses checks and clears scheduled episode alerts.
- Select a season, then an episode. Checkmarks indicate finished episodes. Resume opens a partial episode at its saved position. Next opens the show with the next released episode selected. Favorite actors using the star beside each cast member. Recommendations also use local genre preferences and viewing history.
- Hover over grid posters for ratings, a summary, trailer and quick save. Downloaded uses saved metadata and caches poster images after the first successful load. Settings → Transfers → Manage storage reviews disk usage and lets you move completed videos to Trash. Removing a transfer from the regular list still keeps its files.
- Under Settings → Playback configure sources, quality, tracks, subtitle size and styling. Global bandwidth and VPN controls are in Transfers. Catalog downloads now use ordinary torrent piece selection while temporary streaming retains ordered playback. Click the lightning bolt to prioritize a transfer. Other background downloads are capped at 32 KiB/s each or their lower existing limit. Playing video is exempt. Prioritization ends on pause, completion, removal, error, restart or manual cancellation.
- Open More in the player for a floating mini player or [Watch Party](WATCH-PARTY.md). Remote synchronization requires a trusted relay. No public server is configured.
- With an imported or online text track active, choose Subtitles → Auto-sync with SRT and select a correctly timed reference in the same language. At least four unique lines must match with 75% agreeing within 350 ms. Pixel applies a constant delay up to 30 seconds. Reset delay clears it.

Run `python3 -B Tests/PartyCheck.py` for the local relay test. Set FLOW_DIRECT_KEYS=1 for shortcut handler checks in playback tests if macOS will not focus the test window.

## Pixel interface

The macOS interface uses monochrome pixel icons, bitmap section headings, high-contrast selection and stepped corners. Catalog images, video, custom subtitle colors and embedded web content retain their own colors.

## Project layout

- `Sources/` contains the app, torrent engine, and bundled icon.
- `Tests/` contains the Swift checks and local torrent fixtures.
- `Artwork/` holds the editable icon source.
- `Scripts/` contains build helpers and the icon generator. Run the main build, packaging, and test scripts from the project root.
- `build/` contains local build outputs, installers, and the VLCKit dependency used by Xcode. Git ignores this directory.

## Installation

Open build/Pixel-2.5.0-arm64.dmg and drag Pixel into Applications. Quit any older copy before starting the new one. The standalone build requires Apple silicon and macOS 27 or later. No Homebrew runtime is needed. The app is ad hoc signed and has not been notarized.

To rebuild the standalone app and disk image on the development Mac, run `bash standalone.sh && bash dmg.sh` after installing the build dependencies below. The packaged app is in build/pixel-stage/Pixel.app. Keep the current DMG in the project’s build/ folder. The packaging script verifies the replacement before deleting old versioned Pixel and TorrentFlow arm64 installers and their checksums. The separate build.sh script produces a development build only.

## Version 2.2

Open Settings with Command and comma. The menu bar icon shows transfer rates and player controls even when the main window is closed.

- **Playback** lets you choose a preferred resolution, audio and subtitle languages, and styling for imported and online text captions. Smart Pick can retry up to three alternate English sources after a stall. Health estimates use release listings. Temporary playback adjusts read-ahead between 2 and 32 MiB. Download the next episode when playback starts is on by default. This can start a second peer-to-peer transfer before the countdown, including when watching a saved episode. Turn it off to avoid the extra network and storage use.
- **Player** supports media keys, ten-second jumps by double-clicking either side, a sleep timer and skipping named opening or credits chapters. More opens a separate system player for Picture in Picture and AirPlay. Native playback and timeline thumbnails need AVFoundation-compatible media. Output routing also depends on the receiver and its ability to play the source. Close the system window to return to the built-in player. Edit key assignments in Shortcuts.
- **Discovery** includes Trending by catalog popularity, Upcoming films, a US TV calendar, cast and director credits, related titles and For You suggestions based on local genres. Open Advanced Filters to choose a release year range. Drag each handle or use the steppers for individual years. Both endpoints are included. All years clears the range. The same panel includes minimum rating, language and country. Filters use loaded metadata and omit unknown values. Filtered scrolling loads more pages automatically. After four extra pages without matches, choose Load more to keep searching. Language lookups send IMDb IDs to Wikidata, which also supplies upcoming film dates and credits. Calendar requests use TVmaze. Results depend on provider coverage.
- **Profiles** separate watchlists, collections, favorites, viewing progress and history locally. Settings and saved downloads are shared. Private viewing suppresses new history and watched marks. Network requests and saved transfers remain visible. Optional Trakt import reads up to 50 history entries using a client ID and personal access token. It deduplicates titles, resolves IDs with Cinemeta and records watched marks locally. It never uploads changes. The app does not save credentials.
- **Transfers** controls folder organization, completion alerts, battery and VPN pause rules, and a temporary playback limit. The limit stops playback when polling detects the threshold. Disk use can exceed it. Set unfinished cache retention from zero (clear on stop) through 720 hours. The default is 24 hours. VPN monitoring polls system service state and can miss brief disconnections.
- **Updates** includes Sparkle 2.11.1. To activate it, configure an HTTPS SUFeedURL and the matching Base64 SUPublicEDKey in Sources/Info.plist and publish signed appcast entries. This local build leaves both unset.

## Continue Watching

Discover shows the last 50 unfinished videos. Choose a card to resume, or use its × to forget the position. Playback also resumes when opening the same source and file from Downloads. Positions are saved locally every five seconds and on pause or close. Temporary playback records include the magnet needed to reconnect, so availability still depends on peers. The playback cache expires independently.

Pixel keeps each profile’s watch progress indefinitely in `~/Library/Application Support/TorrentFlow/watch-history*.json`. This file stores the latest progress or watched status per video without stream links. Existing watched marks remain in the profile’s shelf file. Both episode browsers show progress. Settings → Profiles → Clear viewing history removes both progress and watched marks. Private viewing skips recording.

The built-in player uses the main window. Back returns to the library. Press Esc to dismiss an open panel, leave full screen or return. In Continue Watching, select the series artwork or name to browse all episodes. The separate action below resumes playback or opens the suggested episode’s sources.

Previous episode preserves your position. Next episode skips directly to the next playable episode and marks the current one watched. If Pixel cannot find one, it leaves playback and progress alone.

At the end of an episode, Pixel checks for the next available episode in your library. For temporary catalog streams it can also look up an English-labeled source from your configured provider. A 10-second countdown lets you choose Play Now or Cancel (Esc). Closing the player cancels the countdown. Already downloaded episodes are reused. Episode matching uses catalog selections or names such as S01E02.

## Watch, seasons and trailers

During video playback Pixel prevents idle display sleep. The pointer hides over the active player with the controls after three seconds of inactivity. Move the mouse to bring both back. Pausing or stopping restores normal sleep behavior.

Go to file selects the completed download in Finder. For a season pack the transfer button reveals its primary video. Use the player's More menu for the current episode or the Files list for individual episodes.

Watch starts with a read-ahead buffer and then requests the entire playing video in a marked macOS temporary folder. A following episode can share the same torrent folder or use a separate temporary transfer. Unfinished cache data can be reused by the same profile and source until expiry. The system can purge temporary files earlier. Pixel checks age at launch and every minute while running. Completed viewing clears the temporary folder when it is released, including after episodes sharing a folder finish. Private viewing clears on stop. Explicitly saved downloads stay in the library. Source availability, configured limits, and free space affect caching.

Select a TV episode and click Download season to review its season. The highest-ranked matching indexed source for each episode is selected using your quality and text filters. Deselect episodes or change the folder before confirming. Missing or unindexed episodes are skipped. Files in the same torrent share a transfer. Stop a temporary stream first if it uses the same torrent.

Trailer opens an in-app window with a 1280 × 720 video area and no fullscreen button. The video scales down proportionally on smaller displays. It uses the Cinemeta video ID and YouTube’s privacy-enhanced embed. If an embed is unavailable, choose Find trailer to search YouTube in the same viewer. Titles without a video ID open search directly. Search sends the title and year to YouTube. Closing the trailer window stops playback. The viewer uses temporary website storage and blocks new windows. YouTube may show ads, require consent or restrict some videos.

## VPN

Use Settings → Transfers → Manage VPN to inspect and request changes to existing macOS VPN services. Use Refresh to check connection status. Some providers require their own app. This is system-wide and does not guarantee that peer traffic uses the VPN. There is no bundled service or kill switch. For Tailscale, configure an exit node if you want to route internet traffic through it.

## Smart Pick

Open a title or select an episode to see the recommended English source. Watch and Download use this selection. The full source list remains available for manual selection. Changing the quality or release filter updates the recommendation.

Pixel balances resolution against advertised seeders and file size. Counts above 100 carry no extra weight. Missing counts and sizes lower confidence. Zero-seeder releases, likely camera recordings, upscales and ambiguous subtitle-only labels are excluded from Smart Pick. Source labels cannot guarantee English audio or current availability. English season downloads and streamed next episodes use the same ranking. Choosing All languages allows other languages for season downloads.

## Discover

Use Sort by beside Genre to order loaded titles by release year or IMDb rating in either direction. Each additional page joins the current order. TV shows use the first year of their run. Missing values appear last. Default order restores the catalog or watchlist order. The selection is saved across launches.

Smart Search combines Cinemeta title matches with topics from popular catalog summaries, genres and related words. Try “cooking” or “movies about cooking”. Use Titles or Topics to narrow results. Pixel uses the Mac’s English word embedding when available and sends expanded search terms to Cinemeta. Coverage depends on available descriptions and does not include every IMDb plot. Turn this off in Settings → Resources.

Discover shows separate Latest movies and Latest TV shows rows from Cinemeta’s New catalogs, ordered by known release date. Move or hide both together under Recently released in the layout settings. Choose a genre in Discover, Movies, TV Shows or Watchlist. Scrolling to the last poster loads the next catalog page while more results are available. Toolbar search uses Cinemeta without a genre filter. Exact titles appear first even when sorting by year or IMDb rating. Use Clear filters if advanced filters hide a result. In Settings → Resources, choose which additional search buttons appear. Search Wikidata finds movies and TV shows. Search TVmaze finds TV shows in Discover and TV Shows using [TVmaze](https://www.tvmaze.com/) data. To use another catalog, check and save its public Stremio HTTPS manifest, then choose Search catalog. Each extra search sends your query to the selected service and adds new titles with IMDb IDs. Catalog settings are separate from playback providers. Open a poster for its synopsis, credits, trailer and available sources. Back or Escape returns to the same grid. Pick an episode for series, filter by quality or release text, and choose Download. Review the destination and file scope before adding. A release without a file index downloads the whole torrent. A torrent already in the queue cannot be added twice, including another episode from the same pack. Remove the first transfer when finished before adding another episode.

The + control on the spotlight and the watchlist button in details save metadata locally. In Settings → Playback → Sources and privacy, paste an additional public HTTPS Stremio manifest ending in /manifest.json and click Add. Use trusted providers that return BitTorrent info hashes. Each provider receives the requested title or episode ID. Pixel merges duplicate hashes with the same file index. Adding a source changes playback choices, while Search Wikidata expands title search. Do not enter credentials. Streaming-only or debrid URLs are excluded. Peer and size information is provider-reported. Playback depends on available data and codec support.

## Player controls

Choose Help → Keyboard Shortcuts from the Mac menu bar at any time. With the player focused, press ? or choose Keyboard shortcuts from More to see the key guide.

| Key | Action |
| --- | --- |
| Space | Play or pause |
| F | Toggle full screen |
| Z | Fit or fill |
| ← / → | Back or forward 10 seconds |
| ↑ / ↓ | Raise or lower volume by 5% |
| M | Mute or unmute |
| [ / ] | Decrease or increase speed by 0.25× |
| 0 | Reset speed to 1× |
| S / A | Subtitles or audio tracks |
| E / I | Now playing or statistics |
| Esc | Cancel the countdown, close a panel or exit full screen |

Hover over the timeline or drag the playhead to preview a frame and timestamp. Previews use verified data only and can be unavailable for sections that have not downloaded yet. Click the video to pause or play. When a panel is open, the first click closes it. Double-click the left or right edge to jump ten seconds. Right-click for playback speed, tracks, subtitles, display options and stream statistics.

Resume uses the last saved transfer or stream and file index for that movie or episode. Right-click an unfinished episode and select Choose another source to override it. Private viewing does not save resume points.

The bottom-right controls open Statistics, Playback speed, Subtitles, Audio tracks, Now playing, Fit or Fill, Full screen and More. Press F or double-click the center of the video to toggle full screen. Escape exits full screen after closing any open panel. Press Z to switch between Fit (entire picture) and Fill (crop to window). Matching aspect ratios look the same in both modes. Space toggles playback and arrows skip ten seconds. Statistics measures verified bytes for the playing file. Playback speed ranges from 0.5× to 4×. The waveform and subtitle panels have independent delay controls in 0.1-second steps.

Subtitles can come from the video, a UTF-8 SRT file or Find online. Press S and adjust Subtitle size from 50% to 200% in 5% steps. The default is 75%. This preference persists for embedded text, imported SRT and online subtitles. Bitmap subtitles and some styled tracks can have fixed sizes. The online action sends the title and episode IDs to OpenSubtitles via the Stremio add-on. Imported and online text supports size and position adjustments. Embedded tracks retain their own styling.

Now playing lists local video files and shows episode metadata for matched series. Pick an episode and choose a release to stream it. More can save a stream, reveal a download, copy a local stream link or magnet, or hand playback to an installed VLC app. The local link works only on this computer while the current player stays open.

English is selected initially for individual and season releases. The filter uses release labels and flags. Choose All languages to include unlabeled releases. The audio player prefers English when available. Use the waveform icon to change audio.

## Downloads and playback

New active transfers open Downloads. Select a row to inspect files, use Watch now on the row for the largest video, or pick a specific file in the inspector. Use All transfers for completed or paused jobs. The player requests verified ranges on a random loopback URL and prioritizes missing pieces. Keep Pixel open. Playback can buffer when peers are slow. The built-in player uses VideoLAN VLCKit 3.7.3, bundled with Pixel. Use the speech bubble for subtitles and the waveform for audio. Starting a new stream replaces the previous one.

Cinemeta supplies IMDb ratings when available. For missing ratings, Pixel checks the [IMDb non-commercial dataset](https://developer.imdb.com/non-commercial-datasets/) by title ID locally. This optional daily download is for personal, non-commercial use and can be disabled in Settings → Resources. Select Match IMDb title on older transfers to link a movie or series manually. The text you submit is sent to Cinemeta.

Run `bash stream-test.sh` with FFmpeg and the integration test dependencies to generate a test video and verify built-in MP4 and MKV playback before the local torrent completes.

## Usage

 Use ⌘O to choose a torrent or ⌘N to paste a magnet link. Select a destination before adding. Transfers seed until paused or removed. Removal keeps files on disk. Use a dedicated download directory and only share files you have permission to distribute.

Select a transfer to inspect connected peers, reveal files, or change limits and scheduling. Tags live in Pixel. The schedule specifies a one-time start while the app runs, with overdue jobs starting on relaunch. State is stored under ~/Library/Application Support/Pixel. Zero speed limits mean unlimited. Pause and resume from each download row. Delete removes a transfer after confirmation and preserves its files. ClamAV scans are optional, manual, and require clamscan in /usr/local/bin, /opt/local/bin, or /opt/homebrew/bin with current definitions.

## Build on Apple silicon

Install Apple command-line tools, Homebrew, and run these commands from this folder.

    brew install libtorrent-rasterbar pkgconf
    bash build.sh

Run `bash Scripts/prepare-player.sh && bash Scripts/prepare-updater.sh` before the first Xcode build to fetch both checksum-verified frameworks. The shell builds do this automatically. VLCKit is distributed under LGPL 2.1. See https://code.videolan.org/videolan/VLCKit and the included license.

The included Xcode project uses the same sources and Homebrew paths. Regenerate with xcodegen generate after changing project.yml. The target minimum is macOS 15. Use dependencies compiled for your OS. The development build is ad hoc signed, unsandboxed, and dynamically linked to Homebrew libtorrent 2.1 and OpenSSL 4. It is not a portable or notarized distribution.

## Integration test

Run `bash feature-test.sh` for local feature checks. Set FLOW_LIVE=1 to also query metadata providers. Run `bash stream-test.sh` with FFmpeg and the player dependencies for local playback, source replacement, cache removal, saving and episode tests. Keep the player window focused during keyboard tests.


Run bash test.sh with Homebrew Python 3.15 and the libtorrent Python binding. The test uses temporary data and localhost ports 48976 and 48977. Discovery and router port mapping are disabled in the test. The test checks duplicate rejection, local transfer, resume after engine restart, and byte equality.

## App icon

Run `bash Scripts/make-icon.sh` after editing `Scripts/PixelIcon.swift`. The script also writes `Artwork/Pixel.png`. Commit the regenerated `Sources/Pixel.icns` alongside the artwork. Both Xcode and the shell builds bundle this icon.
