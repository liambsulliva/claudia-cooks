# compiles the app's text sources once and caches them by content, so each text script only compiles itself
# usage: . test/lib/build-core.sh, then run_with_core main.swift [arguments]
core_root=$(cd "$(dirname "$0")/.." && pwd)
core_sources="$(cd "$core_root/claudia-cooks" && ls Models/*.swift Utilities/RecipeMarkdown*.swift) Utilities/MarkdownToHTML.swift
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift
    Services/Inference/RecipeLineFormatParser.swift
    Services/RecipeMarkdownRenderer.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift"
core_flags="-suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault"
core_key=$(cd "$core_root/claudia-cooks" && cat $core_sources "$core_root/test/lib/build-core.sh" | shasum | cut -c1-16)
core_dir="${TMPDIR:-/tmp}/claudia-core"
core="$core_dir/$core_key"

if [ ! -f "$core/done" ]; then
    mkdir -p "$core"
    (cd "$core_root/claudia-cooks" && swiftc $core_flags -enable-testing -module-name ClaudiaCore -emit-module -emit-library \
        -emit-module-path "$core/ClaudiaCore.swiftmodule" -o "$core/libClaudiaCore.dylib" $core_sources)
    touch "$core/done"
    # builds of older sources are never used again
    find "$core_dir" -mindepth 1 -maxdepth 1 -type d ! -name "$core_key" -mmin +60 -exec rm -rf {} +
fi

run_with_core() {
    core_main=$1
    shift
    swiftc $core_flags -I "$core" -L "$core" -lClaudiaCore -Xlinker -rpath -Xlinker "$core" \
        "$core_root"/test/lib/*.swift "$core_main" -o "$(dirname "$core_main")/test"
    (cd "$core_root/claudia-cooks" && "$(dirname "$core_main")/test" "$@")
}
