# Privacy

This document describes what StoryDock does with your data, based on the source code in this repository (version 0.1.0). StoryDock is not a local-only application: it needs network access to the FABA online service.

StoryDock has no analytics, telemetry, crash reporting or advertising code, and it does not send data to the StoryDock developers. The project runs no server.

## Network requests

The app contacts only these destinations:

| Destination | When | What is sent |
|---|---|---|
| `https://cognito-idp.eu-west-3.amazonaws.com/` (Amazon Cognito, operated by AWS for the FABA service) | Sign-in and token renewal | Your e-mail address, SRP sign-in values derived from your password (the password itself is never sent), the refresh token when renewing a session |
| `https://cms.myfaba.com` (FABA service) | Loading your story list; pairing a character | Your ID token in the `Authorization` and `X-Faba-Auth` headers; for pairing, the character code you entered |
| The download addresses (`audioUrl`) returned by the FABA service | Copying tracks | An HTTPS GET to the address returned by the service (StoryDock accepts only https), for each track. No token or account header is added by StoryDock. The host is chosen by the FABA service, not by StoryDock |

These services are operated by third parties with their own privacy policies. StoryDock does not control what they log. Their requests use the standard macOS networking stack (`URLSession`), which may apply system proxy settings.

## Data stored on your Mac

| What | Where | When | Retention |
|---|---|---|---|
| Refresh token | macOS login Keychain, generic password, service `io.github.simoneobo.storydock.refresh`, account `refresh-token` | Only if you turn on "Ricordami" | Until you sign out, sign in without "Ricordami", or the token is rejected by the server. You can also delete it with Keychain Access |
| Password | Not stored | Kept in memory only during sign-in | Not retained |
| E-mail address | Not stored by StoryDock (StoryDock's own code writes no preferences; macOS itself may keep window-state preferences for the app) | Kept in the sign-in form while the app runs | Not retained |
| ID token; refresh token when "Ricordami" is off | Memory only | While the app runs | Discarded when the app quits or you sign out |
| Sync record `state.json` | `~/Library/Application Support/StoryDock/state.json` | After each copied track | Kept until you delete it. Contains, for each copied track, the folder and track name, the download address (`audioUrl`) returned by the service without its query string and fragment (the signed parameters are not stored), its `lastUpdate` value and the file size. It does not contain your e-mail or tokens |
| Temporary downloads | `~/Library/Caches/StoryDock/` | During a sync | Each file is deleted after it is copied to the stick or when the copy fails. Leftovers can remain only if the app is killed mid-download |
| System network cache and cookies | Not used | Never | StoryDock's sessions are ephemeral (`URLSessionConfiguration.ephemeral` with no URL cache and no cookie storage): no on-disk URL cache and no persistent cookies |

### Data from builds made before the rename

Builds made before the rename used the Keychain service `it.faba.sync.refresh` and the folders `~/Library/Application Support/FabaSync/` and `~/Library/Caches/FabaSync/`. At launch, StoryDock moves that data once, on your Mac only:

- If the old Keychain item exists and the new one does not, its refresh token is copied to the new item. The old item is deleted only after the copy reads back identical.
- If the old `state.json` exists and the new one does not, the file is moved unchanged to the new folder. The old folder is removed only if it is then empty.
- Data that already exists under the new names is never overwritten. If a step fails, the old data stays where it was.
- The old cache folder is not touched. It holds only temporary downloads, and you can delete it.

macOS may ask once for permission before the app reads the old Keychain item, because the app's identity changed.

## Data written to the USB stick

StoryDock writes the audio tracks returned by the service to `MKI01/<character folder>/CPnn.MKI` on the stick. It does not write account data, tokens or logs to the stick.

## Logs

The app does not write log files and does not call the system logging APIs. The development tool `storydock-probe` prints progress to the terminal (folder and track names, file sizes, the stick path, summary counts and error messages); `storydock-probe pair` repeats the character code in its confirmation prompt. Based on a review of its print statements, it does not print passwords or tokens.

## Your choices

- Do not turn on "Ricordami" if you do not want a token stored on your Mac.
- Sign out to remove the stored token.
- Delete `~/Library/Application Support/StoryDock/` and `~/Library/Caches/StoryDock/` to remove local data. Folders left by builds made before the rename (`FabaSync` in the same locations) can be deleted too. Deleting `state.json` makes tracks already on the stick appear as "present, not verified".

For data held by the FABA service (your account, your library, server logs), refer to the manufacturer's privacy policy.
