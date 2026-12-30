#!/bin/sh
# clicks and types through the whole app in a real window, with a stand-in for the model
# usage: test/app-flows.sh [set...], where the sets are first, pick, chips, graph, graph-still, write, page, window, reduce, switch and everyday
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
configuration=${FLOW_CONFIGURATION:-Debug}
work="$root/build/app-flows-$configuration"
[ $# -gt 0 ] || set -- first pick chips graph graph-still write page window reduce
rm -rf "$work/src" "$work/out"
mkdir -p "$work/src" "$work/out"
cd "$root"
cp -R claudia-cooks claudia-cooks.xcodeproj Packages TurboFieldfareHelper "$work/src"
cd "$work/src"

#! a home folder for the test doesn't move its settings, so under the app's own name a run would clear the real ones
sed -i '' 's/com\.liambsullivan\.claudia-cooks/com.liambsullivan.claudia-cooks-flows/g' claudia-cooks.xcodeproj/project.pbxproj
trap 'defaults delete com.liambsullivan.claudia-cooks-flows > /dev/null 2>&1 || true; rm -f "$HOME/Library/Preferences/com.liambsullivan.claudia-cooks-flows.plist"' EXIT

# the copy starts from the flows, never touches the clipboard or a browser, and asks the stand-in for its text
cp "$root"/test/app-flows/*.swift claudia-cooks
echo 'await Flows.run()' > claudia-cooks/main.swift
sed -i '' '/^@main$/d' claudia-cooks/claudia-cooksApp.swift
find claudia-cooks -name '*.swift' ! -name AppFlows.swift ! -name SwitchStress.swift -exec \
    sed -i '' -e 's/NSPasteboard\.general/NSPasteboard.flows/g' -e 's/NSWorkspace\.shared\.open(/Flows.opened(/g' {} +
sed -i '' 's/TurboFieldfareBackend\.shared/ScriptedModel.shared/g' claudia-cooks/Services/RecipeGenerationService.swift
sed -i '' 's/^\( *\)_session = State(.*$/&; Flows.session = _session.wrappedValue/' claudia-cooks/Views/ContentView.swift

# the graph hears a drag and a scroll without a desktop, and says when its nodes stop
sed -i '' -e 's/private func stepFrame(at date: Date, visible: CGRect) {/& defer { Flows.graphMoves = !physics.isSettled }/' \
    -e 's/private func syncFrameDriver(visible: CGRect) {/& Flows.graphMoves = !physics.isSettled;/' \
    -e 's/\.gesture(canvasGesture(visible: visible))/.flowGesture(canvasGesture(visible: visible))/' \
    -e 's/event\.window === view\.window,/(event.window ?? view.window) === view.window,/' claudia-cooks/Views/IngredientGraphView.swift

if ! xcodebuild -jobs 6 -project claudia-cooks.xcodeproj -scheme claudia-cooks -configuration "$configuration" \
    -derivedDataPath "$work/derived" CODE_SIGNING_ALLOWED=NO build > "$work/out/build.log" 2>&1; then
    sed -n '/^\/.*error:/p' "$work/out/build.log" | sort -u | head -20
    echo "FAIL the app did not build"
    exit 1
fi
cd "$work"

export configuration
cat > one.sh <<'SH'
set=$1
home="$PWD/out/home-$set"
mkdir -p "$home"
# macOS can hang a launch on a helper it lacks without a desktop, so a set that has not started its checks gets two more tries
for try in 1 2 3; do
    CFFIXED_USER_HOME="$home" FLOW_OUT="$home" FLOW_SET=$set \
        "$PWD/derived/Build/Products/$configuration/Claudia Cooks.app/Contents/MacOS/Claudia Cooks" -ApplePersistenceIgnoreState YES > "out/$set.log" 2>&1 &
    app=$!
    waited=0
    while kill -0 $app 2>/dev/null; do
        started=$(sed -n '/^PASS /p;/^FAIL /p' "out/$set.log" | wc -l)
        if [ $waited -ge 150 ] || { [ $waited -ge 25 ] && [ $started -eq 0 ]; }; then kill -9 $app; break; fi
        sleep 1
        waited=$((waited + 1))
    done
    status=0
    wait $app || status=$?
    [ $status -eq 137 ] && [ $started -eq 0 ] || break
    echo "$set hung before its first check, try $try"
done
passed=$(sed -n '/^PASS /p' "out/$set.log" | wc -l | tr -d ' ')
sed -n '/^STAT /p' "out/$set.log"
sed -n "s/^FAIL /FAIL $set, /p" "out/$set.log"
if [ $status -ne 0 ]; then echo "FAIL $set, the app stopped with $status after $passed checks"; fi
echo "$set passed $passed checks"
[ $status -eq 0 ] && [ -z "$(sed -n '/^FAIL /p' "out/$set.log")" ]
SH
printf '%s\n' "$@" | xargs -n 1 -P 3 sh one.sh 2>/dev/null
