#!/bin/sh
# writes the exact requests the app would send for test/fixtures/model-output/prompts.json, with no model and no window
# usage: scripts/sample-model/requests.sh build/model-requests.json
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
case ${1:-build/model-requests.json} in /*) target=$1 ;; *) target="$root/${1:-build/model-requests.json}" ;; esac
mkdir -p "$(dirname "$target")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp "$root/scripts/sample-model/requests.swift" "$out/main.swift"
cp "$root/claudia-cooks/Resources/IngredientFacts.json" "$out/"
cd "$root/claudia-cooks"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Services/CookingMeasurementPreferenceStore.swift \
    Services/MacroCalculationsPreferenceStore.swift Services/RecipeGenerationLanguagePreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/Inference/*.swift Services/RecipeMarkdownRenderer.swift \
    Services/TurboFieldfare/TurboFieldfareBackend.swift "$out/main.swift" -o "$out/requests"
# an empty home keeps the user's own recipes, settings and learned preferences out of the prompts
mkdir "$out/home"
CFFIXED_USER_HOME="$out/home" HOME="$out/home" "$out/requests" "$root/test/fixtures/model-output" "$target"
