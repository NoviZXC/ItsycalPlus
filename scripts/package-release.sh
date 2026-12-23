#!/bin/zsh
# Build ItsycalPlus for others to download: ad hoc signed, without the
# signing settings in Local.xcconfig. Writes the ZIP and its checksum to dist/.
set -euo pipefail
cd "${0:A:h}/.."
derived=$(mktemp -d)
trap 'rm -rf "$derived"' EXIT

# The hardened runtime needs a team to load the app's framework.
xcodebuild -quiet -project Itsycal.xcodeproj -scheme Itsycal -configuration Release \
    -derivedDataPath "$derived" \
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
    DSTROOT="$derived/root" INSTALL_PATH=/ SKIP_INSTALL=NO build

app=$(find "$derived" -name ItsycalPlus.app -type d -prune | head -1)
codesign --verify --deep --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
minimum=$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")
name="ItsycalPlus-$version-macOS$minimum.zip"
mkdir -p dist
rm -f "dist/$name" "dist/$name.sha256"
ditto -c -k --keepParent "$app" "dist/$name"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
echo "dist/$name"
