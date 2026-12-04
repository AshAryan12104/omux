# Publishing in-app updates

Users need one initial install of a build with the updater. Earlier versions cannot discover updates themselves. On macOS, use **Omux → Check for Updates**. A configured Mac build also checks automatically and asks before installing. On Android, use **Account → Check for updates**. Android asks the user to approve installation.

## macOS

Tagging a release runs the [release workflow](../.github/workflows/release.yml).
Add these repository secrets in GitHub Actions before pushing a release tag.

| Secret | Value |
| --- | --- |
| `MACOS_DEVELOPER_ID_P12_BASE64` | Base64-encoded `.p12` export of the Developer ID Application certificate and private key |
| `MACOS_DEVELOPER_ID_P12_PASSWORD` | Password for that `.p12` export |
| `MACOS_NOTARY_KEY_BASE64` | Base64-encoded `.p8` App Store Connect team API key with access to notarization |
| `MACOS_NOTARY_KEY_ID` | ID of the API key |
| `MACOS_NOTARY_ISSUER_ID` | Issuer ID for the App Store Connect team |

The release job signs the app with hardened runtime, waits for Apple to accept it,
and staples and validates the ticket before creating the final ZIP. Test the draft
download on a clean Mac before publishing. [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

Use Sparkle’s release tools to create and back up a dedicated EdDSA update key. Set `OMUX_UPDATE_PUBLIC_KEY` to the exported public key and `OMUX_UPDATE_FEED_URL` to the permanent HTTPS URL of the Sparkle appcast. Keep the private key in the release signing environment. Never commit it or attach it to a release.

For public distribution, sign with a consistent Apple Developer ID Application identity and complete Apple notarization. The build script accepts the Apple signing identity and the Sparkle settings.

```sh
OMUX_VERSION=0.2.0 OMUX_BUILD_NUMBER=2 \
  OMUX_CODESIGN_IDENTITY="Developer ID Application: Your Team" \
  OMUX_UPDATE_FEED_URL="$FEED_URL" OMUX_UPDATE_PUBLIC_KEY="$PUBLIC_KEY" \
  ./scripts/build-app.sh release
```

Increase the build number for each release. After notarizing and stapling the app, archive it with `ditto -c -k --keepParent`. Generate a Sparkle appcast entry for that exact archive using `generate_appcast`, including the EdDSA signature and a download URL. Upload the archive to the release and publish the appcast to the configured HTTPS URL. Test from the preceding signed build before announcing the update. [Sparkle release guide](https://sparkle-project.org/documentation/)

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
