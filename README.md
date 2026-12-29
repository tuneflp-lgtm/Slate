# Slate

A sports-first IPTV player for iPhone. It reads your playlist (Xtream login or M3U link) and links its channels to the games that are on.

Slate comes with no channels. You bring your own playlist, and your login stays on your phone.

## Moving your playlists

Settings, Export and import makes one file with your playlists, logins and settings. It is locked with a passcode you choose (AES-GCM, with a key from PBKDF2). Slate also imports M3U files, text and Word files with logins (Server, Username and Password lines) or links in them, and pasted text.

## Install

Download `Slate.ipa` from the [latest release](../../releases/latest) and sideload it with SideStore, AltStore or Sideloadly. It needs iOS 17 or later. With a free Apple ID, the app has to be refreshed every 7 days.

## How it is built

- `Core`: playlist, TV guide, scores and channel matching. Plain Swift with tests: `swift test --package-path Core`.
- `App`: the SwiftUI app. `xcodegen generate` makes the Xcode project from `project.yml`.
- Every push to `main` builds an unsigned app file on GitHub Actions and publishes it as a release.

## Credits

- Video that Apple's player cannot read is played with [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL 2.1), unmodified.
- Fonts: [Instrument Sans](https://github.com/Instrument/instrument-sans) (SIL Open Font License).
- Scores and team logos come from ESPN's public feed, which is unofficial. Team names and logos belong to their owners.
