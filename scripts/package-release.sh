#!/bin/zsh
# Build ItsycalPlus for others to download: signed with a Developer ID and
# notarized by Apple (see notarize-app.sh for what that needs), without the
# signing settings in Local.xcconfig. Writes the ZIP, its checksum and the
# appcast to dist/. Upload all three to the release, because the app looks for
# updates in the latest release's appcast.xml.
#
# Usage: package-release.sh notes.md
# The notes are what the app shows when there's an update. The appcast is
# signed with the private key in the Keychain, in the ItsycalPlus account.
set -euo pipefail
notes=${1:?"Pass a Markdown file with the release notes"}
notes=${notes:A}
[[ -s $notes ]] || { echo "$notes is missing or empty" >&2; exit 1 }
cd "${0:A:h}/.."

# Installed copies compare this number to know if an update is newer.
build() { grep -m1 -o 'CURRENT_PROJECT_VERSION = [0-9]*' | grep -o '[0-9]*$' }
last=$(git describe --tags --abbrev=0 --match 'v*')
if (( $(build < Itsycal.xcodeproj/project.pbxproj) <= $(git show "$last:Itsycal.xcodeproj/project.pbxproj" | build) )); then
    echo "Raise CURRENT_PROJECT_VERSION: it has to be higher than in $last" >&2
    exit 1
fi

derived=$(mktemp -d)
trap 'rm -rf "$derived"' EXIT

# notarize-app.sh signs it afterwards, including what's inside Sparkle.
xcodebuild -quiet -project Itsycal.xcodeproj -scheme Itsycal -configuration Release \
    -derivedDataPath "$derived" \
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
    DSTROOT="$derived/root" INSTALL_PATH=/ SKIP_INSTALL=NO build

app=$(find "$derived" -name ItsycalPlus.app -type d -prune | head -1)
scripts/notarize-app.sh "$app" Itsycal/Itsycal.entitlements
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
name="ItsycalPlus-$version-macOS$minimum.zip"
mkdir -p dist
rm -f "dist/$name" "dist/$name.sha256" dist/appcast.xml
ditto -c -k --keepParent "$app" "$derived/$name"
# Check what people will get, before there's anything in dist to upload.
ditto -x -k "$derived/$name" "$derived/unpacked"
xcrun stapler validate "$derived/unpacked/ItsycalPlus.app"
spctl --assess --type execute --verbose=2 "$derived/unpacked/ItsycalPlus.app"
mv "$derived/$name" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256")

# Sparkle's tools, from the same release as the framework in the project.
sparkle=$(plutil -extract CFBundleShortVersionString raw Itsycal/Frameworks/Sparkle.framework/Resources/Info.plist)
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
curl -fsSL -o "$derived/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle/Sparkle-$sparkle.tar.xz"
echo "$checksum  $derived/sparkle.tar.xz" | shasum -a 256 -c - > /dev/null
mkdir "$derived/sparkle" "$derived/updates"
tar -xJf "$derived/sparkle.tar.xz" -C "$derived/sparkle"
cp "dist/$name" "$derived/updates/"
cp "$notes" "$derived/updates/${name%.zip}.md"
"$derived/sparkle/bin/generate_appcast" --account ItsycalPlus --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "https://github.com/NoviZXC/ItsycalPlus/releases/download/v$version/" \
    --link https://github.com/NoviZXC/ItsycalPlus/releases "$derived/updates"
grep -q 'sparkle:edSignature=' "$derived/updates/appcast.xml"
cp "$derived/updates/appcast.xml" dist/appcast.xml
echo "dist/$name"
