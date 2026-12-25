#!/bin/bash
# Sign an app with the Developer ID in the Keychain, have Apple notarize it and
# attach the ticket, so macOS opens a downloaded copy without blocking it.
#
# Usage: notarize-app.sh App.app [entitlements.plist]
#
# Needs, once per Mac:
#   1. A "Developer ID Application" certificate: Xcode > Settings > Accounts >
#      Manage Certificates.
#   2. xcrun notarytool store-credentials notarytool
#
# SIGN_IDENTITY picks another certificate. NOTARY_PROFILE names other
# credentials; "none" only signs, to test the app with the hardened runtime.
set -euo pipefail
app=${1:?"Pass the app to sign"}
entitlements=${2:-}
profile=${NOTARY_PROFILE:-notarytool}

identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning |
    sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "Developer ID Application: .*/\1/p' | head -1)}
if [ -z "$identity" ]; then
    echo "error: no Developer ID Application certificate in the Keychain" >&2
    exit 1
fi
sign() { codesign --force --options runtime --timestamp --sign "$identity" "$@"; }

# From the inside out: each signature seals the code it contains. --deep would
# give Sparkle's helpers the app's entitlements.
frameworks="$app/Contents/Frameworks"
sparkle="$frameworks/Sparkle.framework/Versions/B"
if [ -d "$sparkle" ]; then
    sign "$sparkle/XPCServices/Installer.xpc"
    sign --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
    sign "$sparkle/Autoupdate"
    sign "$sparkle/Updater.app"
fi
for code in "$frameworks"/*.dylib "$frameworks"/*.framework; do
    [ ! -e "$code" ] || sign "$code"
done
if [ -n "$entitlements" ]; then
    sign --entitlements "$entitlements" "$app"
else
    sign "$app"
fi
codesign --verify --deep --strict "$app"
[ "$profile" != none ] || { echo "Signed $app, not notarized"; exit 0; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -c -k --keepParent "$app" "$work/app.zip"
id="$(xcrun notarytool submit "$work/app.zip" --keychain-profile "$profile" \
    --output-format json | plutil -extract id raw -)"
echo "Sent to Apple: $id"
# The status decides, whatever wait's exit code says.
xcrun notarytool wait "$id" --keychain-profile "$profile" || true
status="$(xcrun notarytool info "$id" --keychain-profile "$profile" \
    --output-format json | plutil -extract status raw -)"
if [ "$status" != Accepted ]; then
    echo "error: Apple answered \"$status\"" >&2
    xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
    exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
# The same check macOS makes when someone opens a downloaded copy.
spctl --assess --type execute --verbose=2 "$app"
