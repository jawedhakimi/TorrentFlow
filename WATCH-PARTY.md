# Pixel Watch Party

Open the same cut on each Mac. In the built-in player, choose More → Watch Party. Enter the same trusted relay address. One viewer chooses Host and privately shares the room code. Others enter it and choose Join. Done returns to the player. Leave stops synchronization. A player change or closure ends that player's connection.

The host controls playback. Guests check once per second. The player compensates for time since the last update and corrects drift over 1.4 seconds during playback. Guests need a seekable source. The app rejects duration differences over three seconds. Different cuts of similar length cannot be detected.

## Optional relay

The app needs no Python installation. The person operating the relay needs Python 3.10 or later.

1. Run `python3 party-relay.py --port 8765` from the directory containing the script. It listens only on 127.0.0.1. Use `http://127.0.0.1:8765` to test locally.
2. For remote friends, use an HTTPS reverse proxy on the same host with a valid certificate for your domain. Route GET and POST on `/party` to `http://127.0.0.1:8765/party`. Forward the X-Room and X-Host headers, disable caching, limit request bodies to 512 bytes and restrict access to your group. Use a private network or an address allowlist. Keep tokens out of logs.
3. Enter the HTTPS base address in Pixel without the final `/party`. Only use a relay you trust. Stop the Python process to close all rooms.

The relay processes IP addresses, room and host tokens, play state, time, duration and playback rate. It keeps recent state in memory. A room expires after 15 seconds without host updates and is discarded on a subsequent request. Anyone with the room code can read playback state. It has no accounts and is intended for small private groups. It does not send video, magnets, subtitles, titles or files.
