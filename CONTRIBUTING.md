# Contributing to Omux

Read the [code of conduct](CODE_OF_CONDUCT.md) before participating. Use [GitHub Issues](https://github.com/bibek200620/omux/issues) for bugs and feature requests, [Q&A](https://github.com/bibek200620/omux/discussions/14) for questions, and the [decision log](https://github.com/bibek200620/omux/discussions/13) for design proposals. Use the [security policy](SECURITY.md) for vulnerabilities.

## Build and test

Use macOS 14 or later and Xcode 26 or later for the desktop build and test suite. Run these commands from the repository root.

```sh
./scripts/build-app.sh
swift test --build-system native
```

Install tmux to exercise the live tmux and fixture SSH tests. Set `OMUX_TEST_TMUX` to the executable path if tmux is outside the test runner’s usual paths.

| Area | Where to work |
| --- | --- |
| macOS UI and workspace behavior | [Sources/Omux](Sources/Omux) |
| Terminal process and local CLI | [Sources/OmuxPTY](Sources/OmuxPTY), [Sources/OmuxControl](Sources/OmuxControl) |
| Session transport and account services | [Sources/OmuxSessions](Sources/OmuxSessions) |
| Desktop and shared tests | [Tests/OmuxTests](Tests/OmuxTests) |
| Companion builds | [Android](Android/README.md), [iPhone](Mobile/README.md) |
| In-app update releases | [Release signing and update publication](docs/app-updates.md) |
| Account backend | [Supabase migrations](supabase/migrations), [push function](supabase/functions/omux-push) |

Use a test workspace and account for changes that affect pairing, authentication, or terminal input. Exercise the normal app flow, such as disconnecting and reconnecting a phone or quitting and reopening Omux. Note which devices and OS versions you used.

## Open a pull request

1. Create a branch from current `main` or the feature branch named in the issue.
2. Keep commits focused and add a regression test when an existing test would miss the bug.
3. In the pull request, describe the behavior change, list the checks you ran, and identify any setup required to reproduce the result.
4. Include screenshots for visible changes. Use a demo workspace and remove private output, pairing credentials, and account details.

For a bug report, include the build or commit, operating system, simple reproduction steps, and expected and actual behavior. For a feature request, describe the workflow you want to complete.

## Maintain the contributor table

The [Thank contributors workflow](.github/workflows/contributor-thanks.yml) reads pull requests merged into `main` and proposes a README update through the `automation/readme-contributors` branch. It counts each merged PR once for its author. The maintainer account and bot accounts are excluded. Review and merge the generated PR through the usual checks.

To activate publishing, create a GitHub App with **Contents** and **Pull requests** repository permissions set to **Read and write**. Install it only on this repository. In the repository's **Settings → Secrets and variables → Actions**, save the app's Client ID as the variable `CONTRIBUTOR_APP_CLIENT_ID` and its private key as the secret `CONTRIBUTOR_APP_PRIVATE_KEY`. Run **Thank contributors** from the **Actions** tab on `main` to refresh the table on demand.
