# PommeAudio

PommeAudio is a **macOS desktop app** for preparing and transferring local tracks from your Music library to an Android device, an iPod running Rockbox, a USB drive, or an SD card.

The app reads your Music playlists and caches the library on your Mac for future launches. You can choose which playlists to transfer, sort tracks by play count or last played date, set a minimum play count, and exclude individual tracks. PommeAudio checks the available space, reuses identical audio files, and shows transfer progress.

## Requirements

- **macOS 13 Ventura or later** and a version of Xcode or the Xcode Command Line Tools with a Swift compiler compatible with the project.
- Compatible local audio files, such as DRM-free purchases or imported tracks. Protected downloads from an Apple Music subscription play in the Music app.
- For **Android USB**, Android Debug Bridge (`adb`) and an Android device with USB debugging enabled and authorized for this Mac. PommeAudio can also use the ADB executable bundled with AndroidFileSync. [ADB documentation](https://developer.android.com/tools/adb)
- For **iPod Rockbox**, an iPod with Rockbox already installed and its volume mounted on the Mac. For a **USB drive or SD card**, a mounted, writable volume.

## Build and launch

Run these commands in Terminal on your Mac from the repository root.

```sh
./build.sh
open PommeAudio.app
```

The script creates `PommeAudio.app` in the repository root and signs it locally.

## Transfer music

1. Click **Lire depuis Musique** (Read from Music) and grant permission if macOS prompts you. You can also open an XML export from the library menu. After the first successful import, PommeAudio loads the cached library automatically at launch.
2. Select a destination. For **Android USB**, select a detected storage location. For **Clé USB / SD** (USB drive or SD card) or **iPod Rockbox**, choose the volume if more than one is available.
3. Select the playlists, choose a sort order, and optionally set **Minimum d’écoutes** (Minimum play count). A value of `0` turns off the filter.
4. Click **Synchroniser** (Sync). PommeAudio writes M3U playlists for Android and removable storage, and M3U8 playlists for Rockbox. The destination player needs to support the corresponding format.

Use **Exporter XML…** (Export XML) to export a selection for reimport into Music.

## Development

PommeAudio was built with the help of OpenAI Codex.

The interface is built with SwiftUI. The app icon source is available under the [MIT License](icon/LICENSE).

Commit messages follow the Conventional Commits format used by Commitizen, for example `feat: add a transfer destination` or `fix: reuse identical audio files`.
