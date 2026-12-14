<p align="center">
  <img src="docs/branding/omux-icon.png" width="108" height="108" alt="Omux app icon">
</p>

<h1 align="center">Omux</h1>

<p align="center">A native macOS terminal workspace with split panes, local web previews, and paired mobile access.</p>

<p align="center">
  <a href="https://github.com/Omnix-hq/omux/actions/workflows/build.yml"><img alt="Build and test workflow" src="https://github.com/Omnix-hq/omux/actions/workflows/build.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/Omnix-hq/omux/releases"><img alt="Omux release version" src="https://img.shields.io/github/v/release/Omnix-hq/omux?include_prereleases"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

<p align="center">
  <a href="#get-started">Get started</a> ·
  <a href="#workflows">Workflows</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#build-and-release-automation">Build and release</a> ·
  <a href="#community">Community</a>
</p>

## Part of the Omnix ecosystem

Omux hosts terminals on your Mac. Pair it with [Omnix App](https://github.com/Omnix-hq/Omnix-App) to reach them from your phone. You can run [Omnix CLI](https://github.com/Omnix-hq/Omnix-CLI) in an Omux terminal and optionally link the CLI to the [hosted Omnix workspace](https://www.omni-x.co.in/). [Explore the Omnix ecosystem](https://www.omni-x.co.in/ecosystem).

## Explore Omux

Keep a shell, the browser preview it serves, and the files you’re editing in one workspace. When you step away, open a paired Android phone or iPhone to see what’s running and respond to terminal prompts.

![Omux on macOS with the Acme API running in a terminal beside its response in the built-in browser](docs/screenshots/macos-workspace.jpg)

See the [macOS editor and Files panel](docs/user-guide.md#desktop-controls) in the user guide. Recreating the documentation images? Use the [repeatable screenshot demo](docs/screenshot-demo.md).

## Get started

| Platform | Download or build | Requirements |
| --- | --- | --- |
| Windows preview | [Install Omux and open your first workspace](Windows/README.md) | Windows 11 x64. PowerShell, Command Prompt, WSL, and local workspaces. |
| Linux preview | [Install the Linux desktop app](Windows/README.md#linux-x64) | x86-64, glibc, GTK 3, desktop keyring recommended |
| macOS | [Download the preview ZIP](https://github.com/Omnix-hq/omux/releases) or build below | macOS 14+. The preview ZIP is Apple Silicon. |
| Android | [Get the Android app on GitHub][omnix-mobile-latest] ![Latest Omnix Android version][omnix-mobile-version] | Android 8.0+ on ARM64 |
| iPhone | [Build and run the Xcode project](Mobile/README.md) | iOS 17+, compatible Xcode, and device signing |

The 0.1.0 and 0.1.1 Mac downloads use ad-hoc signing and were released without notarization. [Omux release notes and checksums](https://github.com/Omnix-hq/omux/releases)

Starting with v0.2.0, update-enabled desktop builds announce new releases and keep a download button at the bottom left. Enable automatic downloads from the **Omux** menu on Mac or **Updates** on Windows and Linux. Save work before installing and restarting. [In-app updates](docs/app-updates.md)

[omnix-mobile-latest]: https://github.com/Omnix-hq/Omnix-App/releases/latest
[omnix-mobile-version]: https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.github.com%2Frepos%2FOmnix-hq%2FOmnix-App%2Freleases%2Flatest&query=%24.tag_name&label=Omnix%20Android

<details>
<summary>Build the Mac app from source</summary>

Install Swift 6.2 or later.

```sh
git clone https://github.com/Omnix-hq/omux.git
cd omux
./scripts/build-app.sh
open dist/omux.app
```

The build fetches SwiftTerm through Swift Package Manager. Use `./scripts/build-app.sh release` for an optimized build. See the [build and signing guide](docs/user-guide.md#build-and-run).

</details>

## Organize terminal workspaces

On Mac, automatic names follow the focused local terminal’s repository, including linked worktrees. Duplicate names get numbers in creation order. A custom name takes priority. Closing a workspace with a detected job or open agent asks for confirmation. Drag to select output and press Command-C to copy while the terminal updates.

After a local rebuild, macOS may ask for Keychain access to restore your saved sign-in. Verify the app before granting access.

Command-Q waits for an in-progress session refresh and retries a pending Keychain save. If saving fails, cancel quitting and choose **Account → Save Sign-In Again**. Quitting ends live mobile connections. **Sign Out** removes the saved account.

On Mac and Windows, choose **Received** to copy a path or reveal a file. **Open** previews supported files in the right panel. Double-click the filename to rename it in place. **Delete** asks before moving the file to Trash or the Recycle Bin. Clearing history keeps the files. The phone retains the original transfer path after desktop changes. On Android, open **Sessions → Sent files** or **Options → Sent files** inside a terminal. Select a file and choose **Copy path** or, inside a writable terminal, **Paste in terminal**. Review the pasted path before pressing Enter. The phone list is scoped to the current account and computer pairing. Pairing again with a new QR code can start a new list.

Each list keeps up to 200 recent paths from confirmed transfers. Upload saves to the active terminal directory or the existing subfolder you select. Temporary attachments use a private omux-mobile folder under the Mac temporary directory and last up to 15 minutes while access remains active. Clearing history on one device leaves files and the other device’s list untouched.

On Android, choose **Save and paste** to insert the saved Mac file path into the active terminal without pressing Enter. Check the path and add instructions before submitting to an agent that can read the file. Choose **Save only** to store the file without changing terminal input. The confirmation shows the final Mac path. Shared phone previews support local servers on IPv4 and IPv6 loopback. Share the port again after restarting Omux.

On Mac, right-click a workspace in the sidebar to rename it or move it up or down. The sidebar shows activity, the folder and available Git details. An updated Omnix phone client follows the Mac sidebar order and uses workspace names for terminal sessions. Updated clients and hosts accept files, photos and videos up to 64 MB each in writable local terminals.

The [Windows preview](Windows/README.md#start-a-workspace) saves workspace names and order locally. Builds with **Mobile access** can pair one Android phone per session, share a development server and receive uploads. See [Windows setup](Windows/README.md#connect-android-to-windows).

## Workflows

| What you want to do | How it works |
| --- | --- |
| Keep related work together | Open a workspace for a project, split the terminal with **⌘D**, and add browser or editor tabs. |
| Review a local web app | Run the server in a terminal, then open its localhost URL in the workspace browser. |
| Return to a running session | Quit and reopen Omux to reattach to a live shell and recover recent output. Sessions last until the shell exits or the Mac restarts. |
| Work on a remote project | Use **File → Connect a Workspace** for SSH, local tmux, or tmux over SSH. |
| Work with Git or Codex | Inspect changes and pull request status, or drop an image into a local Codex session. |
| Connect your own tools | Use `omuxctl` to list workspaces, control panes, or send a notification. |

[Desktop controls](docs/user-guide.md#desktop-controls) · [Native windows and remote workspaces](docs/user-guide.md#native-windows-and-remote-workspaces) · [Local command line](docs/user-guide.md#local-command-line)

### Connect a phone

1. On the Mac, open **Mobile Access** and enable sharing.
2. In Omnix on the phone, choose **Omux → Add device** and scan the pairing QR code or paste its link. Enter the code shown on the phone in Mobile Access on the Mac.
3. Select a terminal to read its output and send input.

<p align="center">
  <img src="docs/screenshots/android-terminals.png" width="240" alt="Android app listing the terminal on the paired Mac">
  <img src="docs/screenshots/android-terminal.png" width="240" alt="Android companion showing live terminal output and command input">
</p>

These screenshots show the Android app paired to the Mac workspace above. For access away from home, keep Omux running on an awake, unlocked Mac and connect both devices through a reachable private network such as Tailscale. [Mobile access guide](docs/user-guide.md#pair-a-phone)

Open the Omux menu bar icon for Mobile Access, paired device counts, remote connection controls and Quit. Local network addresses appear first. Choose the network before creating a QR code. To change networks, turn Mobile Access off and pair again.

Build the optional Mac integration with `OMUX_EMBEDDED=1 ./scripts/build-app.sh` using Go 1.27.5. In **Mobile Access**, enable access, leave the installed Tailscale toggle off and choose **Start Built-in Tailscale**. Sign in when prompted and select **Built-in Tailscale** in the network picker. The helper registers a separate private device named `omux-mac` and keeps its identity in `~/Library/Application Support/Omux/network`. Only Omux pairing and device listeners use it. Turning off Mobile Access or quitting Omux stops the helper. A separate Mac VPN remains under your control. Your remote phone still needs access to the same Tailscale network.

On an ARM64 Android build with the optional helper, open **Omux → Account → Remote access → Connect built-in Tailscale**. Confirm, sign in to the same private network as the Mac and wait for Connected. Pair using the numeric Tailscale address in the Mac QR code. This registers `omux-phone` and keeps its identity in app storage excluded from backup. It carries Omux traffic without changing Android’s VPN. Use **Disconnect built-in Tailscale** to stop it. Leaving Omux for Omnix or signing out also stops it. Switching to the browser for sign-in keeps it running. Starting again can reuse the device identity. Remove the device in Tailscale to revoke it. Existing system VPNs and their indicators remain under your control.

For the installed app option, **Connect Tailscale for remote Macs** is optional. Omux requests a connection from the configured Tailscale app only when trying a Tailscale address and no active VPN is detected. Opening Omnix or pairing over local Wi-Fi leaves the VPN alone. Android shows VPN status. Disconnect in Tailscale when finished.

See the [Android helper build instructions](Android/README.md#optional-built-in-networking).

## Architecture

```mermaid
flowchart LR
    Shell["Shell or CLI program"] <-->|"PTY input and output"| Host["Omux PTY helper"]
    Host <-->|"Live stream and replay"| Desktop["Omux on macOS"]
    Desktop <-->|"Local control socket"| CLI["omuxctl"]
    Desktop <-->|"Paired TLS · terminal input and output"| Phone["Android or iPhone"]
    Desktop -->|"Optional sign-in and device registration"| Directory["Omnix / Supabase"]
    Phone -->|"Optional account discovery"| Directory
```

Account discovery lists available Macs. Pairing is confirmed on the Mac, and each phone authenticates with its own device key. Terminal traffic goes directly between the Mac and phone.

| Component | Source |
| --- | --- |
| macOS workspace and terminal view | [Sources/Omux](Sources/Omux) |
| Persistent terminals and local controls | [Sources/OmuxPTY](Sources/OmuxPTY), [Sources/OmuxControl](Sources/OmuxControl) |
| Session transport and account integrations | [Sources/OmuxSessions](Sources/OmuxSessions), [Supabase](supabase) |
| Mobile companions | [Android](Android), [iPhone](Mobile) |

## Build and release automation

```mermaid
flowchart LR
    PR["Pull request or main update"] --> CI["Build and test"]
    CI --> Mac["Build and test macOS app"]
    CI --> Win["Build and test Windows x64 installer"]
    CI --> APK["Build standalone Android APK"]
    Tag["Version tag v*"] --> Pack["Package notarized Mac ZIP and signed appcast"]
    Tag --> Installer["Build and test Windows x64 installer"]
    Pack --> Verify["Checksum desktop release files"]
    Installer --> Verify
    Mobile["Latest Omnix-App release"] --> Draft
    Verify --> Draft["Draft GitHub prerelease"]
    Draft --> Review["Maintainer reviews and publishes"]
```

| Workflow | Trigger | Output |
| --- | --- | --- |
| [Build and test](.github/workflows/build.yml) | Pull requests, pushes to `main`, or manual run | macOS app and Swift tests, Windows x64 installer and verification record, and standalone Android debug APK |
| [Security regressions](.github/workflows/security-regressions.yml) | Pull requests, pushes to `main`, or manual run | Account-isolation SQL tests and offline push delivery tests |
| [Dependency review](.github/workflows/dependency-review.yml) | Pull requests | Blocks new dependencies with moderate or higher known vulnerabilities |
| [CodeQL](.github/workflows/codeql.yml) | Pull requests to `main`, pushes to `main`, weekly, or manual run | Swift, Java/Kotlin, and JavaScript/TypeScript code scanning |
| [Package preview release](.github/workflows/release.yml) | A pushed `v*` tag | Notarized Apple Silicon ZIP, signed macOS appcast, Windows and Linux x64 installers, signed desktop update manifest, checksums, and a link to the latest Omnix-App release |

For new, attested Omux Mac ZIPs, use `gh attestation verify <file> --repo Omnix-hq/omux`. For an older attestation, verify against its original signing repository and provenance; the repository transfer does not re-sign existing archives. Ad-hoc previews without attestations must be checked against their published checksums. Use the checksums published with the [Omnix-App release][omnix-mobile-latest] to verify its APK.

## Community

- **Ask a question** in [GitHub Discussions Q&A](https://github.com/Omnix-hq/omux/discussions/14).
- **Propose a decision** in the [project decision log](https://github.com/Omnix-hq/omux/discussions/13). Include the problem, proposed behavior, trade-offs, and verification.
- **Pick an issue** from the [contributor backlog](https://github.com/Omnix-hq/omux/issues), including [good first issues](https://github.com/Omnix-hq/omux/labels/good%20first%20issue).
- **Send a patch** using the [contributing guide](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md).
- **Report a vulnerability privately** using the [security policy](SECURITY.md).

## Thanks to our contributors

Thanks to everyone who has contributed a merged pull request to Omux.

[View contributor credits and merged PR totals](https://github.com/Omnix-hq/omux/blob/contributor-credits/CONTRIBUTORS.md).

## License and credits

Omux is available under the [MIT License](LICENSE). The macOS terminal uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).

### v0.2.0 security and distribution

Before pairing, sign in under **Account** with an existing Omnix email and verify the code. **Create an Omnix Account** opens the registration page. A desktop account alone does not authorize a phone. Keep access view-only unless you need to send input. With full control, keep Omux in front and approve each input or upload on the desktop. The desktop rejects remote overwrite requests and certain ambiguous inputs. Review even a single return key against the visible terminal because it can submit earlier text. A local approval cannot guarantee that an arbitrary script is safe.

Standalone downloads use the in-app update mechanism. Managed builds use Microsoft Store or APT for updates. [Store and Debian packaging](Windows/README.md#managed-distribution)
