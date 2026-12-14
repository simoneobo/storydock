# Contributing to StoryDock

Thank you for your interest. StoryDock is a small, unofficial, volunteer project. Please read this before opening an issue or a pull request.

## Your rights to what you submit

- Submit only material that you wrote yourself or that you have the right to contribute under the project license (see [LICENSE](LICENSE)).
- By submitting a contribution, you confirm that you have those rights and that you agree to license your contribution under the project license.
- If your contribution includes or is based on third-party code, say so in the pull request, name the source and its license, and update [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Code under licenses that are incompatible with the project license will not be accepted.

## Never submit

- Credentials of any kind: passwords, tokens, refresh tokens, API keys, private keys, Keychain exports, `.env` files.
- Account data: e-mail addresses, character or pairing codes, real API responses, real download addresses, device or volume identifiers, screenshots that show any of these.
- Audio, firmware or other content downloaded from the FABA service or copied from a FABA device or stick.
- Official logos, character artwork, device designs, UI assets or copied text from FABA or other rights holders.
- Code, data or assets extracted from the official FABA applications.

Test data must be synthetic: use `example.invalid` hosts, dummy e-mail addresses and dummy passwords. If you notice that you committed a secret, rotate it first, then contact the maintainer privately (see [SECURITY.md](SECURITY.md)); deleting the file in a later commit does not remove it from history.

## Scope

StoryDock interoperates with the FABA service only for content that the user's own account is entitled to. Contributions that bypass authentication, entitlement checks, DRM or other access controls, or that download content for accounts other than the user's own, will not be accepted.

Changes that delete or overwrite files on the USB stick need a clear description of the behavior and tests that use temporary folders.

## Development

```bash
swift build
swift test
```

- Tests must not use the network, real accounts or `/Volumes`. Use the stubs and temporary folders in `Tests/StoryDockCoreTests`. Keychain tests use only throwaway service names that the test creates and deletes.
- `storydock-probe` reads credentials from the `STORYDOCK_EMAIL` and `STORYDOCK_PASSWORD` environment variables. Never commit them or put them in scripts.
- Do not run `storydock-probe sync --write` or the app against a stick whose content you cannot restore. Make a backup first.
- `storydock-probe pair` and the pairing screen change a real account. Use only codes that belong to you.
- Keep code compatible with the Swift 6 language mode and macOS 26.

## Pull requests

- Keep each pull request focused on one change.
- Describe what changed and how you tested it.
- Do not mention FABA in a way that suggests affiliation or endorsement.

## Security issues

Do not report vulnerabilities in public issues. Follow [SECURITY.md](SECURITY.md).
