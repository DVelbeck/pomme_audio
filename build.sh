#!/bin/zsh
set -eu
cd -- "${0:A:h}"
bundle="$PWD/PommeAudio.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
swift -module-cache-path "${TMPDIR:-/tmp}/playlists-ipod-module-cache" \
    icon/DrawIcon.swift "$bundle/Contents/Resources/AppIcon.icns"
cp Resources/ReadMusic.js "$bundle/Contents/Resources/"
cp icon/LICENSE "$bundle/Contents/Resources/AppIcon-LICENSE.txt"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>PommeAudio</string>
    <key>CFBundleIdentifier</key><string>local.playlists-ipod</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundleName</key><string>PommeAudio</string>
    <key>CFBundleDisplayName</key><string>PommeAudio</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSAppleEventsUsageDescription</key><string>Interroger Musique en lecture seule si l’accès direct à la bibliothèque est indisponible.</string>
    <key>NSAppleMusicUsageDescription</key><string>Lire vos playlists et retrouver vos morceaux locaux pour préparer le transfert vers votre baladeur.</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
swiftc -disable-sandbox -target "$(uname -m)-apple-macos13.0" -module-cache-path "${TMPDIR:-/tmp}/playlists-ipod-module-cache" \
    App.swift CommandRunner.swift Library.swift LibraryCache.swift MusicLibrary.swift PlayerTransfer.swift TransferAudio.swift AndroidUSB.swift -o "$bundle/Contents/MacOS/PommeAudio"
codesign --force --sign - "$bundle"
