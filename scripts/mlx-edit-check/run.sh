#!/bin/sh
# runs the app's own MLX client with no window: writes a recipe with a custom model, then sends each edit request through the app's edit path
# usage: run.sh [model] [recipe]
# model is a Hugging Face repository, mlx-community/Qwen3-4B-Instruct-2507-4bit when unset
# recipe is a name in test/fixtures/model-output/prompts.json, soup-chicken-noodle when unset
# EDITS is a file of edit requests, one to a line, edits.txt beside this script when unset
# FRESH=1 sends each edit to the recipe as first written, not as the edits before it left it
# the model, packages and build stay in build/mlx-edit-check, the report goes to build/mlx-edit-check/report.json, and the run exits 1 when an edit fails or changes nothing
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
here="$root/scripts/mlx-edit-check"
edits=${EDITS:-$here/edits.txt}
case $edits in /*) ;; *) edits="$PWD/$edits" ;; esac
work="$root/build/mlx-edit-check"
src="$work/Sources/MLXEditCheck"
rm -rf "$src"
mkdir -p "$src" "$work/home"
cp "$here/Package.swift" "$work/"
cp "$root/claudia-cooks.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved" "$work/"
cp "$here/main.swift" "$src/"
cd "$root/claudia-cooks"
cp Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Services/CookingMeasurementPreferenceStore.swift \
    Services/MacroCalculationsPreferenceStore.swift Services/RecipeGenerationLanguagePreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/Inference/*.swift Services/RecipeMarkdownRenderer.swift \
    Services/MLX/*.swift "$src/"
cd "$work"
xcodebuild -quiet -scheme MLXEditCheck -configuration Release -destination "platform=macOS,arch=arm64" \
    -derivedDataPath "$work/derived" -clonedSourcePackagesDirPath "$work/packages" -packageCachePath "$work/package-cache" \
    -skipPackagePluginValidation -skipMacroValidation build >"$work/build.log" 2>&1 || {
    tail -n 40 "$work/build.log"
    exit 3
}
products="$work/derived/Build/Products/Release"
cp "$root"/claudia-cooks/Resources/*.json "$products/"
# an empty home keeps the user's own recipes, settings and models out of the run, and holds the download
CFFIXED_USER_HOME="$work/home" HOME="$work/home" HF_HOME="$work/home/huggingface" "$products/MLXEditCheck" "$root" \
    "${1:-mlx-community/Qwen3-4B-Instruct-2507-4bit}" "${2:-soup-chicken-noodle}" "$edits" "$work/report.json"
