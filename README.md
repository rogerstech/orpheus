# Orpheus

A lightweight, always-dark video and music player that reads your NAS directly.
One Flutter codebase for Windows, macOS, Linux, Android and iOS.

- **Engine:** [media_kit](https://github.com/media-kit/media-kit) (libmpv + FFmpeg), so it plays nearly everything VLC does: every common video/audio container and codec, embedded and external subtitles, multiple audio tracks, hardware decoding.
- **NAS:** browses SMB2/3 shares in the app with [dart_smb2](https://pub.dev/packages/dart_smb2) (libsmb2). No drive mapping. A small HTTP server on `127.0.0.1` streams files to the player with byte-range reads, so seeking jumps straight to the spot without downloading.
- **Video:** plays the rest of the folder in order, resumes where you stopped, loads subtitle files that sit next to the video, audio/subtitle track picker.
- **Music:** gapless queue, Play all / Shuffle per folder, tags (title/artist/album) from the files, cover art from `cover.jpg` / `folder.jpg`, mini player + Now Playing screen.
- **Dark only:** no light theme, and the native window, title bar and launch screen are dark on every platform, so nothing flashes white.
- **Passwords** go in the OS keychain (Keychain, Credential Manager, Android Keystore). On Linux they go in `~/.config/orpheus/passwords.json` (mode 0600), because the libsecret plugin crashes the app on systems with no keyring running.

## Build

Built with Flutter 3.50 (stable). Linux needs `libgtk-3-dev libmpv-dev libsecret-1-dev clang cmake ninja-build`.

```bash
flutter pub get
flutter build linux --release      # build/linux/x64/release/bundle/
flutter build apk --release        # Android
flutter build windows --release    # on Windows
flutter build macos --release      # on a Mac (Xcode)
flutter build ios --release        # on a Mac (Xcode + signing)
```

## Notes

- Uses `package:flutter/material.dart` (deprecated since Flutter 3.47 in favour of `material_ui`) on purpose: media_kit_video's controls still use it, and one Material library means one theme for the whole app.
- Not set up for the app stores (the mpv/FFmpeg build is GPL); install from the releases page.

## Download and updates

Builds for Windows, macOS and Android are published at
**[rogerstech/orpheus-releases](https://github.com/rogerstech/orpheus-releases/releases/latest)**.
In the app, **⋮ → Check for updates** fetches the latest release, checks it against the release's
`SHA256SUMS.txt`, and installs it (Windows and macOS swap the files and reopen; Android opens the
system installer). It only checks when you click.

Maintainers: `tool/release.sh <version>` builds and publishes a release.

## License

Orpheus's own code is MIT (see `LICENSE`).

The published builds include libmpv and FFmpeg under the **GPL**, so the builds as a whole are
distributed under the **GNU GPL v3**. The corresponding source is this repository plus the
bundled libraries' own sources: media_kit and its libmpv builds
([media-kit/media-kit](https://github.com/media-kit/media-kit), [media-kit/libmpv-win32-video-build](https://github.com/media-kit/libmpv-win32-video-build),
[media-kit/libmpv-darwin-build](https://github.com/media-kit/libmpv-darwin-build), [media-kit/libmpv-android-video-build](https://github.com/media-kit/libmpv-android-video-build)),
[mpv](https://github.com/mpv-player/mpv), [FFmpeg](https://ffmpeg.org/download.html), and
[libsmb2](https://github.com/sahlberg/libsmb2) (LGPL) via [dart_smb2](https://pub.dev/packages/dart_smb2) (BSD-3).
