# Publishing in-app updates

On macOS, the download icon with a blue dot appears in the top-right toolbar when Omux finds a compatible update. Click it to see the version and release notes, then choose **Install Update** to start the download. Omux shows progress and asks you to **Install and Relaunch** when the update is ready. If you choose **Remind Me Later**, or a download fails, use the toolbar button to reopen the updater. You can also use **Omux → Check for Updates…** at any time.

If an older Mac build says its updates are unavailable, download the first update-enabled release and replace your existing Omux app in Applications once. Future updates can be installed inside Omux. On Android, use **Account → Check for updates** and approve installation when prompted.

## macOS

Before tagging the first update-enabled release, configure these repository secrets in GitHub Actions. [Release workflow](../.github/workflows/release.yml)

| Secret | Value |
| --- | --- |
| `MACOS_DEVELOPER_ID_P12_BASE64` | Base64-encoded `.p12` export of the Developer ID Application certificate and private key |
| `MACOS_DEVELOPER_ID_P12_PASSWORD` | Password for that `.p12` export |
| `MACOS_NOTARY_KEY_BASE64` | Base64-encoded `.p8` App Store Connect team API key with access to notarization |
| `MACOS_NOTARY_KEY_ID` | ID of the API key |
| `MACOS_NOTARY_ISSUER_ID` | Issuer ID for the App Store Connect team |
| `OMUX_UPDATE_PRIVATE_KEY` | Text from Sparkle’s private key export, made with `generate_keys -x` |

Create and back up a dedicated EdDSA key with Sparkle’s `generate_keys` tool. Set the repository Actions **variable** `OMUX_UPDATE_PUBLIC_KEY` to the matching public key from `generate_keys -p`. Keep using the same Sparkle key and Developer ID identity for subsequent releases. Store the private key in the signing environment and a secure backup. [Sparkle signing guide](https://sparkle-project.org/documentation/#3-segue-for-security-concerns)

1. Tag the release to run the packaging workflow. It signs and notarizes the app, creates the final ZIP, and generates and verifies `appcast.xml` with release notes from the tagged commits. The draft contains both files, and the appcast points to the ZIP for that specific tag. [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)
2. Test the download on a clean Mac. To test the update before exposing it to users, build a copy of the preceding release with an isolated HTTPS feed. Serve the candidate ZIP and a signed appcast that points to it on that HTTPS host. Verify the blue dot, deferring, downloading, and relaunching before promoting the public draft.
3. When ready to offer the update to installed copies, open the GitHub release draft, confirm it contains `appcast.xml` and `omux-macos-arm64.zip`, clear **Set as a pre-release**, select **Set as the latest release**, and publish. The app checks `/releases/latest/download/appcast.xml` on the repository. Drafts and prereleases stay outside that feed. [GitHub release links](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

For a build using your own HTTPS feed, supply the URL and key explicitly. Keep the build number increasing across releases. [Sparkle publishing guide](https://sparkle-project.org/documentation/publishing/)

```sh
OMUX_VERSION=0.2.0 OMUX_BUILD_NUMBER=2 \
  OMUX_CODESIGN_IDENTITY="Developer ID Application: Your Team" \
  OMUX_UPDATE_FEED_URL="$FEED_URL" OMUX_UPDATE_PUBLIC_KEY="$PUBLIC_KEY" \
  OMUX_UPDATE_REQUIRE_SIGNED_FEED=1 \
  ./scripts/build-app.sh release
```

## Android

Build a release APK with `OMUX_ANDROID_KEYSTORE`, `OMUX_ANDROID_STORE_PASSWORD`, `OMUX_ANDROID_KEY_ALIAS`, and `OMUX_ANDROID_KEY_PASSWORD` supplied by the release signing environment. Use an absolute keystore path. Keep the matching key backed up and use it on each subsequent build.

```sh
cd Android
./gradlew :app:assembleRelease -PomuxVersionName=0.2.0 -PomuxVersionCode=2
```

Publish the signed APK as `omux-android.apk` on the latest regular Omux GitHub release tagged `v0.2.0`. Use the same version name as the tag, omitting the `v`, and increase the integer version code. Verify the APK with `apksigner` and test installation over the preceding build. The updater verifies the download using GitHub’s SHA-256 digest, matches the app ID and signing certificate, and rejects downgrades. Android also verifies the package during installation.

An installed APK can only receive updates signed by its original key. Choose and keep a production release key for new installations. Earlier debug builds signed with a different key require a one-time reinstall, which can erase local app data. [Android app signing](https://developer.android.com/studio/publish/app-signing)

## iPhone

The source-build iPhone companion uses Xcode for installation. A public release would receive app updates through Apple distribution, such as the App Store or TestFlight.
