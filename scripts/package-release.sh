#!/bin/zsh
# Build Petit Cal for others to download: signed with a Developer ID and
# notarized by Apple (see notarize-app.sh for what that needs), without the
# signing settings in Local.xcconfig. Writes to dist/ the ZIP to download, its
# checksum, the ZIP the app updates itself with and the appcast. Upload all
# four to the release, because the app looks for updates in the latest
# release's appcast.xml.
#
# The app in the update's ZIP is still called ItsycalPlus.app, its name before
# 1.3. Copies of 1.2 only accept an update with that name, because the bundle
# identifier changed too. Later ones find it by its identifier.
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
project=PetitCal.xcodeproj/project.pbxproj
# The project's name before 1.3.
git cat-file -e "$last:$project" 2>/dev/null && old=$project || old=Itsycal.xcodeproj/project.pbxproj
new_build=$(build < $project)
old_build=$(git show "$last:$old" | build)
[[ -n $new_build && -n $old_build ]] || { echo "Can't read CURRENT_PROJECT_VERSION" >&2; exit 1 }
if (( new_build <= old_build )); then
    echo "Raise CURRENT_PROJECT_VERSION: it has to be higher than in $last" >&2
    exit 1
fi

# The appcast and the app point here. A redirect from the old name isn't enough.
repo=https://github.com/NoviZXC/PetitCal
[[ $(curl -sI -o /dev/null -w '%{http_code}' $repo) == 200 ]] || {
    echo "$repo doesn't exist yet: rename the repository first" >&2
    exit 1
}

derived=$(mktemp -d)
trap 'rm -rf "$derived"' EXIT

# notarize-app.sh signs it afterwards, including what's inside Sparkle.
xcodebuild -quiet -project PetitCal.xcodeproj -scheme PetitCal -configuration Release \
    -derivedDataPath "$derived" \
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
    DSTROOT="$derived/root" INSTALL_PATH=/ SKIP_INSTALL=NO build

app=$(find "$derived" -name "Petit Cal.app" -type d -prune | head -1)
scripts/notarize-app.sh "$app" Itsycal/PetitCal.entitlements
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
name="PetitCal-$version-macOS$minimum.zip"
update="PetitCal-$version-update.zip"
ditto -c -k --keepParent "$app" "$derived/$name"
mkdir "$derived/renamed"
ditto "$app" "$derived/renamed/ItsycalPlus.app"
ditto -c -k --keepParent "$derived/renamed/ItsycalPlus.app" "$derived/$update"
# Check what people will get.
for zip in $name $update; do
    ditto -x -k "$derived/$zip" "$derived/unpacked"
done
for unpacked in "Petit Cal.app" ItsycalPlus.app; do
    xcrun stapler validate "$derived/unpacked/$unpacked"
    spctl --assess --type execute --verbose=2 "$derived/unpacked/$unpacked"
done

# Sparkle's tools, from the same release as the framework in the project.
sparkle=$(plutil -extract CFBundleShortVersionString raw Itsycal/Frameworks/Sparkle.framework/Resources/Info.plist)
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
curl -fsSL -o "$derived/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$sparkle/Sparkle-$sparkle.tar.xz"
echo "$checksum  $derived/sparkle.tar.xz" | shasum -a 256 -c - > /dev/null
mkdir "$derived/sparkle" "$derived/updates"
tar -xJf "$derived/sparkle.tar.xz" -C "$derived/sparkle"
cp "$derived/$update" "$derived/updates/"
cp "$notes" "$derived/updates/${update%.zip}.md"
"$derived/sparkle/bin/generate_appcast" --account ItsycalPlus --maximum-deltas 0 --embed-release-notes \
    --download-url-prefix "$repo/releases/download/v$version/" \
    --link $repo/releases "$derived/updates"
grep -q 'sparkle:edSignature=' "$derived/updates/appcast.xml"

# Only now, so dist never has part of a release.
mkdir -p dist
rm -f "dist/$name" "dist/$name.sha256" "dist/$update" dist/appcast.xml
mv "$derived/$name" "$derived/$update" "$derived/updates/appcast.xml" dist/
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "dist/$name"
