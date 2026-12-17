# AleMusic

AleMusic is an iOS-first build of SimpMusic (GPL-3.0), a free and open-source YouTube Music client built with Compose Multiplatform. It keeps the SimpMusic feature set and adds a native iOS shell with a Liquid Glass tab bar and native player gestures.

## iOS build

- Builds are produced unsigned by CI on every push to `dev` (GitHub Actions workflow `ios-ipa`, or Codemagic workflow `ios-ipa`).
- The artifact is an unsigned `.ipa`: sign and install it yourself with an IPA signer such as AltStore, Sideloadly, Feather or ESign, using your own certificate.
- Requires iOS 26 or newer; built with Xcode 27.

## Features

- Play music from YouTube Music or YouTube without ads, in the background
- Synced, word-by-word and landscape fullscreen lyrics, with romanization for multiple languages
- SponsorBlock, Return YouTube Dislike, Last.fm and ListenBrainz scrobbling
- Local library sync, playlists, downloads, offline playback and smart downloads
- On-device listening analytics and wrapped recaps
- Multiple player styles, equalizer, crossfade, sleep timer and Android Auto support on Android
- Desktop builds for macOS, Windows and Linux; iOS app with native shell

## Project layout

- `composeApp/`: shared Compose Multiplatform UI and resources
- `iosApp/`: native Swift shell (`SimpMusicApp.swift`)
- `core/`: data, domain and service modules
- `androidApp/`, `desktopApp/`: platform entry points
- `changelogs/`, `fastlane/`: release notes and store metadata

## License

GPL-3.0-or-later. See [LICENSE](LICENSE), [CONTRIBUTING.md](CONTRIBUTING.md) and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

Runtime config and release assets used by the app live in `spazialessys/simpmusic-files`.
