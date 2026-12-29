#!/bin/sh
# runs the app's own backend against a TurboFieldfare server that is already up, with no window
# sample.sh fixtures                saves a reply for each prompt in test/fixtures/model-output/prompts.json that has none
# sample.sh edits before [base ...] times the follow-up edits in edit-sets.json, into build/edits-before.json
# sample.sh replay before            reads the replies of that run again with today's parsers, into build/edits-before-replayed.json
# sample.sh recipes before          writes each recipe in prompts.json once, into build/recipes-before.json
# SAVED=1 reads those recipes from test/fixtures/model-output instead of a server
# BASES=saved starts the edits from the saved recipes, so two servers can be compared on the same ones
# FRESH=1 sends each of those edits without the conversation before it
# BACKEND is another version of TurboFieldfareBackend.swift to time, from the top of the checkout
# MODEL_ID is the model to ask that server for, the built-in one when unset
# MODEL_URL is the server's address, http://127.0.0.1:8080 when unset
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp "$root/scripts/sample-model/sample.swift" "$out/main.swift"
cp "$root/claudia-cooks/Resources/IngredientFacts.json" "$out/"
mkdir -p "$root/build" "$out/home"
cd "$root/claudia-cooks"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Services/CookingMeasurementPreferenceStore.swift \
    Services/MacroCalculationsPreferenceStore.swift Services/RecipeGenerationLanguagePreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/Inference/*.swift Services/RecipeMarkdownRenderer.swift \
    "$root/${BACKEND:-claudia-cooks/Services/TurboFieldfare/TurboFieldfareBackend.swift}" "$out/main.swift" -o "$out/sample"
# an empty home keeps the user's own recipes, settings and learned preferences out of the prompts
CFFIXED_USER_HOME="$out/home" HOME="$out/home" "$out/sample" "$root" "$@"
