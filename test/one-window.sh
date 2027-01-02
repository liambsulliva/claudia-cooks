#!/bin/sh
# checks that the iPad gets one window, in the project and in each built app given as an argument
set -eu
cd "$(dirname "$0")/.."
allows() { plutil -extract UIApplicationSceneManifest.UIApplicationSupportsMultipleScenes raw "$1"; }
failed=0
for plist in claudia-cooks-ios/Info.plist "$@"; do
    [ -d "$plist" ] && plist="$plist/Info.plist"
    if [ "$(allows "$plist" 2>/dev/null)" != false ]; then
        echo "$plist allows more than one window"
        failed=1
    fi
done
# Xcode writes a manifest of its own with this setting, and that one allows several windows
if rg -n 'INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES' claudia-cooks.xcodeproj/project.pbxproj; then
    echo "Xcode replaces the window setting"
    failed=1
fi
[ "$failed" = 0 ] && echo "the iPad gets one window"
exit "$failed"
