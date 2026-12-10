# Publishing in-app updates

Users need one initial install of a Mac build with the updater. On macOS, use **Omux → Check for Updates**. A configured Mac build also checks automatically and asks before installing.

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

## Mobile downloads

Omnix-App publishes the mobile app separately. Use its [latest published release](https://github.com/bibek200620/Omnix-App/releases/latest) for public mobile downloads. Choose the Android APK under **Assets**, then open **Omux** inside the app to pair with your Mac.

When drafting an Omux release, the workflow looks up the current Omnix-App version and checks for an uploaded `omnix-android.apk` or `omnix-android-debug.apk`. The release notes show a version badge and link to the rolling latest-release page. Publish the APK on Omnix-App before preparing the Omux draft so the link leads to a downloadable app.

Omux release assets and checksums cover the macOS package. The [standalone Android build](../Android/README.md) is available for local development and CI.

If you installed a standalone Omux APK from an older release, install Omnix separately and pair it with your Mac. The apps have different Android package IDs.

## iPhone

The source-build iPhone companion uses Xcode for installation. A public release would receive app updates through Apple distribution, such as the App Store or TestFlight.
