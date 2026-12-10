#!/bin/bash
set -euo pipefail

if [[ $# != 3 ]]; then
    printf 'Usage: %s <macOS ZIP> <HTTPS release URL> <release notes text file>\n' "$0" >&2
    exit 2
fi

archive="$1"
release_url="${2%/}"
release_notes="$3"
: "${OMUX_UPDATE_PRIVATE_KEY:?Set the exported Sparkle EdDSA private key}"
[[ "$archive" == *.zip && -f "$archive" && "$release_url" == https://*/releases/tag/* && -s "$release_notes" ]]
download_url="${release_url%/tag/*}/download/${release_url##*/}/"

root="$(cd "$(dirname "$0")/.." && pwd)"
tools="$root/.build/artifacts/sparkle/Sparkle/bin"
temporary="$(mktemp -d "${TMPDIR:-/tmp}/omux-appcast.XXXXXX")"
trap 'rm -rf "$temporary"' EXIT

archive_name="$(basename "$archive")"
ditto "$archive" "$temporary/$archive_name"
cp "$release_notes" "$temporary/${archive_name%.zip}.txt"

printf '%s\n' "$OMUX_UPDATE_PRIVATE_KEY" |
    "$tools/generate_appcast" --ed-key-file - --maximum-deltas 0 --embed-release-notes \
        --download-url-prefix "$download_url" \
        --full-release-notes-url "$release_url" -o "$temporary/appcast.xml" "$temporary"

# Sparkle can still write a feed when the archive's public key and signing key differ.
# Require an archive signature before handing the feed to the release job.
signature="$(xmllint --xpath 'string(/rss/channel/item/enclosure/@*[local-name()="edSignature"])' "$temporary/appcast.xml")"
if [[ ! "$signature" =~ ^[A-Za-z0-9+/]{86}==$ ]]; then
    echo 'The update ZIP has no valid EdDSA signature. Check the configured Sparkle key pair.' >&2
    exit 1
fi

printf '%s\n' "$OMUX_UPDATE_PRIVATE_KEY" |
    "$tools/sign_update" --verify --ed-key-file - "$temporary/appcast.xml"
printf '%s\n' "$OMUX_UPDATE_PRIVATE_KEY" |
    "$tools/sign_update" --verify --ed-key-file - "$archive" "$signature"
mv "$temporary/appcast.xml" "$(dirname "$archive")/appcast.xml"
