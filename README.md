<p align="center">
  <img src="branding/storydock-icon.svg" alt="StoryDock icon" width="128" height="128">
</p>

# StoryDock

**An unofficial, open-source alternative to the official FABA desktop application.**

*Connect. Sync. Listen.*

StoryDock is an independently developed desktop application designed to help FABA device owners manage and synchronize their audio characters through a simple, modern interface.

The project aims to provide an alternative to the official desktop application, native to Apple silicon Macs, with a focus on usability, transparency and community-driven development.

> **macOS only.** StoryDock is a native macOS application (SwiftUI, macOS Keychain). It requires macOS 26 or later. There are no Windows, Linux, iOS or iPadOS versions, and none are planned at this time.

<p align="center">
  <img src="site/assets/library-en-framed.png" alt="StoryDock library view with four example stories shown as cards, each with a status such as Up to date or 3 tracks to download" width="720">
</p>

<p align="center"><sub>Screenshot with invented example stories (demo mode).</sub></p>

## ⚠️ Disclaimer

StoryDock is an independent, unofficial open-source project.

- It is not affiliated with, endorsed, sponsored, authorized or supported by FABA or its respective rights holders.
- FABA and all related trademarks, product names, characters and copyrighted materials belong to their respective owners.
- References to FABA are used solely to identify the products for which StoryDock is intended to provide interoperability.
- StoryDock is not intended to replace the purchase of original products or licensed audio content.
- Users are responsible for ensuring that their use of the software complies with applicable laws and third-party terms and conditions.
- Compatibility with FABA devices is not guaranteed and may change over time.

StoryDock is provided “AS IS”, without warranty of any kind, to the extent permitted by applicable law.

For official software, customer support and product information, please refer to the manufacturer's official website: https://www.myfaba.com/.

## Why StoryDock

On the author's Mac, macOS lists the official FABA desktop application (myFaba Desktop App) among the Intel-based apps that run through Rosetta and, according to the system's own notice, will not open in macOS 28. StoryDock is a native Apple silicon application, so it does not depend on Rosetta. This is a statement about the state of things at the time of writing, not a judgment on the official application, and it may become outdated: check the manufacturer's website for current information.

## Status

Early and experimental (version 0.1.0). StoryDock talks to an undocumented FABA web service, the same one used by the official application. That service is not a public API: it can change or stop working at any time, and StoryDock may break without notice. Treat every build as a preview.

## Features

- Sign in with your own FABA account (the same account used by the official application). Accounts that require a password change or multi-factor authentication are not supported; the app shows a message instead.
- See the stories your account has access to as cards, each with a plain-language status (for example "Already on the stick" or "3 tracks to download"). File-level details are shown only on request.
- Copy missing and changed tracks to the FABA-BOX USB stick, with a progress view and a Cancel button.
- Download a single story again when you want to replace its files on the stick.
- Eject the stick from the app.
- Add a new story ("Add new story…") by entering the code that came with it, which links it to your account. An explicit confirmation step comes before anything is sent (see Known limitations).
- Optional "Remember me": keeps you signed in between launches.
- Italian and English user interface, chosen automatically from the Mac's preferred languages: Italian if Italian is the first of the two in the list, English for every other language. There is no in-app language switch.

## Supported systems and devices

- macOS only. macOS 26 or later (the minimum set in `Package.swift` and `Info.plist`). Windows, Linux, iOS and iPadOS are not supported.
- Developed and tested only on Apple Silicon Macs. Intel Macs have not been tested.
- FABA-BOX USB storage as described below. Other FABA products, the FABA•ME line and any other storage layout have not been tested and are not claimed to work.

## How it works

The FABA-BOX reads its stories from a USB stick. Each character has a folder on the stick (`MKI01/<character folder>/`) containing numbered tracks (`CP01.MKI`, `CP02.MKI`, ...).

1. You sign in. StoryDock authenticates against the Amazon Cognito user pool used by the official application (SRP sign-in, so the password itself is never sent).
2. StoryDock asks the FABA service (`https://cms.myfaba.com/api/v1/user/audio`) which stories your account has access to. The response lists, for each character, its folder name and one download address per track.
3. It compares that list with the stick and with its own record of previous copies, and marks every track as up to date, present but not verifiable, missing, needing an update, or changed on the server.
4. When you start a sync, each track is downloaded from the address returned by the service for your account, first into a local cache folder, then copied to the stick. The file content is copied byte for byte: StoryDock does not convert, decrypt or re-encrypt audio.

StoryDock only downloads tracks that the FABA service lists for the signed-in account. It does not guess or construct download addresses and does not try to access content the account is not entitled to.

### What StoryDock writes and deletes on the stick

- Every track is written first as `<name>.part` (for example `CP03.MKI.part`) and then renamed to its final name, so an interrupted copy never leaves a half-written file under the real name.
- If a track with the same name already exists and needs updating, the final rename **replaces it**. The previous file is not backed up.
- Before and after each sync, StoryDock deletes regular files whose name ends in `.MKI.part` anywhere under `MKI01`, including leftovers that were not created by StoryDock.
- StoryDock never deletes directories and never deletes finished tracks. Tracks that are no longer listed by the service are left on the stick.
- Tracks already on the stick that StoryDock has no record of (for example copied by the official app) are shown as "present, not verified" and are left untouched unless you choose to download that story again.
- If the server reports that a story changed (a different download address for the same track number), StoryDock asks for confirmation before overwriting those tracks.
- Before each file it checks that enough free space is left (file size plus 1 MB).

Keep a backup of the stick if its content matters to you. There is no undo.

## Requirements

- An Apple Silicon Mac with macOS 26 or later.
- A FABA account and a FABA-BOX USB stick (volume name `FABA-BOX`, or `FABA-BOX <n>`) that contains the `MKI01` folder. You can also pick the folder by hand.
- To build from source: a Swift 6 toolchain (`swift-tools-version: 6.0`) with the macOS 26 SDK, for example a current Xcode. It has been built locally with Swift 6.4.2.

## Installation

A preview build (ad-hoc signed, not notarized) is available on the [Releases page](https://github.com/simoneobo/storydock/releases). You can also build the app from source (see below).

Unzip the downloaded `StoryDock.zip` (or a zip produced by `Scripts/build-app.sh`) and drag `StoryDock.app` to Applications. The app is only ad-hoc signed, not signed with an Apple Developer ID and not notarized, so macOS blocks it on first launch. On recent macOS versions, right-click → Open is usually not enough: open the app once (it is blocked), then go to System Settings → Privacy & Security, click "Open Anyway" next to the StoryDock message and confirm. Only do this for builds you trust.

## Usage

1. Plug in the FABA-BOX stick.
2. Open StoryDock and sign in. Turn on "Remember me" only on a Mac you trust.
3. Review the list of stories and their status. Confirm changed stories if asked.
4. Start the sync. You can cancel at any time; files already copied stay on the stick.
5. Eject the stick from the app before unplugging it.

## Build

The project is a Swift package, with no Xcode project file.

```bash
swift build
swift test
Scripts/build-app.sh
```

To try the interface without an account, a stick or a network connection, launch the built app in demo mode: `STORYDOCK_DEMO=1 build/StoryDock.app/Contents/MacOS/StoryDock`. It shows invented stories, makes no network request and never touches the Keychain or `/Volumes`.

`Scripts/build-app.sh` builds the release product, assembles an ad-hoc signed `build/StoryDock.app` and a zip in `build/StoryDock.zip`.

Naming note: the package, the app product and its executable are named `StoryDock`, and the bundle identifier is `io.github.simoneobo.storydock`. Builds made before the rename used other internal names. At first launch the app moves their data once: the saved sign-in moves to the new Keychain item and `state.json` moves to the new data folder. Existing data under the new names is never overwritten. If the move fails, the old data stays where it was and you sign in again. See [PRIVACY.md](PRIVACY.md).

### Localization

The app texts live in `Resources/<language>.lproj/Localizable.strings` (plurals in `Localizable.stringsdict`); `Scripts/build-app.sh` copies every `.lproj` folder into `StoryDock.app/Contents/Resources`. SwiftUI texts use the Italian source text as key; texts produced by `StoryDockCore` (error messages, story card status) use `error.*` and `summary.*` keys and are resolved from the app bundle through `L10n`. English is the development region, so it is used for every language without a translation.

To add a language: copy `Resources/en.lproj` to `Resources/<code>.lproj` (for example `fr.lproj`), translate the values (never the keys, and keep every `%@`, `%lld` and `%ld`), and add the code to `CFBundleLocalizations` in `Resources/Info.plist`. `LocalizationTests` currently compares `en` and `it`; add the new code to `LocalizationFixture.languages` so it is checked too.

`Scripts/make-icon.sh` regenerates `Resources/AppIcon.iconset` and `Resources/AppIcon.icns` from `branding/storydock-icon.svg` using only macOS tools.

`Scripts/srp-vector.js` generates the SRP test vector used by `SRPTests`. It uses only dummy credentials and requires a local install of the `amazon-cognito-identity-js` npm package in a `node_modules` folder two levels above `Scripts/`; it is not needed to build or test.

## Architecture

- `Sources/StoryDockCore`: the library.
  - `CognitoClient`, `SRP`: Amazon Cognito sign-in (USER_SRP_AUTH) and token refresh (REFRESH_TOKEN_AUTH). The SRP code is a Swift port of the algorithm in `amazon-cognito-identity-js`.
  - `Session`, `TokenStore`: in-memory ID token, refresh before expiry, optional refresh token in the Keychain.
  - `ServiceAPI`, `Models`: the `user/audio` and `miniature/pair` requests, response decoding and validation of folder names received from the server.
  - `SyncPlanner`, `TrackComparison`, `SectionSummary`, `SyncState`: comparison between server, stick and local record.
  - `Downloader`: download with a limited number of full retries, stall detection and size checks.
  - `Volume`: stick detection under `/Volumes`, safe file installation and eject.
  - `SyncEngine`, `AppModel`, `AppError`: orchestration, the app state machine and user-facing messages.
  - `LegacyDataMigration`: one-time move of the data saved under the pre-rename names.
- `Sources/StoryDock`: the SwiftUI app.
- `Sources/storydock-probe`: a command-line tool for development. Subcommands: `login`, `compare`, `sync` (dry run unless `--write`), `pair` (asks for confirmation). Credentials are read from the `STORYDOCK_EMAIL` and `STORYDOCK_PASSWORD` environment variables. Its messages are in Italian only.
- `Tests/StoryDockCoreTests`: unit tests. They use stubbed network responses and temporary folders; they do not contact the network or touch `/Volumes`.
- `branding/`: original StoryDock icon and brand guidelines.

## Known limitations

- Unofficial service: the FABA web service is undocumented and may change or block third-party clients at any time.
- Keychain prompt: the app is only ad-hoc signed, so every rebuild has a different code signature. After each rebuild macOS asks again for permission to read the saved sign-in from the Keychain ("Remember me"). Choose "Always Allow" or sign in again.
- Unsigned app: not signed with a Developer ID and not notarized (see Installation).
- Adding a new story (pairing) is not verified: the flow was implemented from the behavior of the official application and has never been tested against the real service. It changes the state of a real account. Use only codes that belong to you.
- Tracks already on the stick that StoryDock has no record of (for example copied by the official app) cannot be verified, so they appear as "present, not verified".
- Tracks removed from the service are not removed from the stick.
- Only Apple Silicon and macOS 26 or later have been tested.
- The app is available in Italian and English only (other system languages get English). The `storydock-probe` command-line tool is Italian only.
- Sign-in challenges (password change, MFA) are not supported.

## Privacy

StoryDock has no analytics and no telemetry. It contacts Amazon Cognito, the FABA service and the download addresses returned by that service. Your password is never stored; with "Remember me" only a refresh token is kept in the macOS Keychain. Details: [PRIVACY.md](PRIVACY.md).

## Security

Please report vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Do not open public issues for security problems.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Never commit credentials, tokens, account data or audio downloaded from the service.

## License

StoryDock is released under the MIT License, see [LICENSE](LICENSE). The MIT License permits commercial use. Third-party components and their licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The MIT license covers only the code written for this project; it grants no rights to FABA trademarks, content or services. SRP.swift is derived from amazon-cognito-identity-js (Apache-2.0); see THIRD_PARTY_NOTICES.md.
