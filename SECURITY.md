# Security policy

## Reporting a vulnerability

Please report security problems privately through GitHub's private vulnerability reporting:

1. Open the repository on GitHub.
2. Go to the **Security** tab.
3. Click **Report a vulnerability** and fill in the form.

Do not open a public issue, pull request or discussion for a suspected vulnerability.

Maintainer note: private vulnerability reporting must be enabled in the repository settings (Settings → Code security → Private vulnerability reporting) before publication. If it is not enabled, this channel does not exist.

## What to include

- A description of the problem and its impact.
- Steps to reproduce, with the StoryDock version or commit.
- Your macOS version and Mac model (Apple Silicon or Intel).

Never include your password, tokens, Keychain contents, account e-mail, character codes or downloaded audio in a report. Redact them from logs and screenshots.

## What to expect

StoryDock is maintained by volunteers in their spare time. There is no guaranteed response time and no bug bounty. The maintainer will try to acknowledge reports, discuss a fix privately and credit the reporter if they wish.

## Scope

In scope: the code in this repository, for example handling of credentials and tokens, the local files StoryDock writes, the files it writes or deletes on the USB stick, and validation of data received from the network.

Out of scope: the FABA online service, the official FABA applications and devices, Amazon Cognito and macOS. Report problems in those systems to their owners. Do not test against accounts, devices or services that you do not own or are not authorized to test.

## Supported versions

Only the latest commit on the default branch is supported. There are no maintained release branches.
