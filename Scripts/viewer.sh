#!/bin/bash
set -euo pipefail
app="$1/Helpers/Pixel Viewer.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Pixel Viewer</string>
<key>CFBundleExecutable</key><string>Viewer</string>
<key>CFBundleIdentifier</key><string>app.torrentflow.mac.viewer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.movie</string></array>
</dict></array>
</dict></plist>
PLIST
swiftc -target arm64-apple-macos15.0 -module-cache-path build/cache Scripts/Viewer.swift -o "$app/Contents/MacOS/Viewer"
args=(--sign -)
if [[ -n "${PIXEL_DEVELOPER_ID:-}" ]]; then args=(--sign "$PIXEL_DEVELOPER_ID" --timestamp --options runtime); fi
codesign --force "${args[@]}" --entitlements Scripts/Viewer.entitlements "$app"
