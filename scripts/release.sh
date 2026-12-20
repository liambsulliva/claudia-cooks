#!/bin/sh
# builds the app for release on a Mac, into build/release
# usage: scripts/release.sh                signs the app on this Mac only, which macOS asks people to allow once
#        scripts/release.sh --developer-id  signs with a Developer ID and has Apple notarize it, which needs a paid Apple Developer account
# NOTARY_PROFILE is the keychain profile made once with: xcrun notarytool store-credentials claudia-cooks
# DEVELOPMENT_TEAM is the Apple team to sign for, the project's own when unset
set -eu
cd "$(dirname "$0")/.."
out=build/release
archive=$out/ClaudiaCooks.xcarchive
app="$archive/Products/Applications/Claudia Cooks.app"
rm -rf "$out"
mkdir -p "$out"

if [ "${1:-}" != --developer-id ]; then
    set -- CODE_SIGN_IDENTITY=-
else
    git diff --quiet HEAD || { echo "commit or stash your changes first"; exit 1; }
    security find-identity -v -p codesigning | grep -q "Developer ID Application" || {
        echo "no Developer ID Application certificate in the keychain, make one in Xcode > Settings > Accounts > Manage Certificates"
        exit 1
    }
    set -- CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-BQ2S2H874P}" OTHER_CODE_SIGN_FLAGS=--timestamp
    signed=1
fi

# the Gemma engine uses Float16, which Swift has only on Apple Silicon
xcodebuild archive -quiet -project claudia-cooks.xcodeproj -scheme claudia-cooks -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$archive" \
    ARCHS=arm64 CODE_SIGN_STYLE=Manual CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO "$@"

codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
zip="$out/Claudia-Cooks-$version.zip"
ditto -c -k --keepParent "$app" "$zip"

if [ -n "${signed:-}" ]; then
    xcrun notarytool submit "$zip" --keychain-profile "${NOTARY_PROFILE:-claudia-cooks}" --wait
    xcrun stapler staple "$app"
    spctl --assess --type execute --verbose "$app"
    rm "$zip"
    ditto -c -k --keepParent "$app" "$zip"
fi
shasum -a 256 "$zip"
