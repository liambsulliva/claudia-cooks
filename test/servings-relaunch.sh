#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
{
    echo "import Foundation"
    sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift
} > "$out/extracted.swift"
cat > "$out/main.swift" <<'SWIFT'
import Foundation

extension Notification.Name {
    static let activeModelSelectionDidChange = Notification.Name("activeModelSelectionDidChange")
}

enum MLXModelCatalog {
    struct Option { let displayName: String }
    static func option(for name: String) -> Option { Option(displayName: name) }
}

final class MLXSetupViewModel {
    var modelAvailability: String?
    var onModelReady: (() -> Void)?
    init(generationService: RecipeGenerationService) {}
    func refreshAvailability() async {}
}

actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()
    var isBusy = false
}

final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { throw CancellationError() }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult { throw CancellationError() }
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

let roast: GeneratedRecipe = {
    var recipe = GeneratedRecipe(
        title: "Roast Beets", summary: "Sweet and earthy.",
        macros: RecipeMacros(servings: 4, calories: 310, proteinGrams: 9, carbsGrams: 40, fatGrams: 12),
        ingredients: [],
        steps: [
            "Heat the oven to 220°C.", "Toss 300 g beets with 15 ml oil and 1/2 tsp salt.",
            "Roast for 35 minutes in a 9-inch pan, then whisk 2 eggs.", "Stir in 125 ml yogurt."
        ],
        tips: ["Keep 2 tbsp of the dressing for the top."]
    )
    recipe.applyStructuredIngredientEntries([
        GeneratedIngredient(quantity: "300 g", name: "beets"), GeneratedIngredient(quantity: "15 ml", name: "olive oil"),
        GeneratedIngredient(quantity: "125 ml", name: "yogurt"), GeneratedIngredient(quantity: "2", name: "eggs"),
        GeneratedIngredient(quantity: "3 g", name: "salt")
    ])
    return recipe
}()

// one library folder, which each launch opens with a new store and a new session
final class Library {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("servings-relaunch-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.servings-relaunch.\(UUID().uuidString)"
    let id = UUID()
    let service = RecipeGenerationService()
    var store: RecipeLibraryStore!
    var session: RecipeSessionController!

    init() {
        launch()
        store.upsert(
            sessionID: id, title: roast.title, framework: .bowls,
            recipeMarkdown: RecipeMarkdownRenderer.render(recipe: roast, framework: .bowls), selections: RecipeSelections(),
            ingredientEntries: roast.ingredientEntries
        )
        launch()
    }

    func launch() {
        store?.flushPendingMarkdownSave()
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
        session = RecipeSessionController(recipeID: id, framework: .bowls, libraryStore: store, generationService: service)
    }

    var builder: RecipeBuilderViewModel { session.activeBuilder }
    var fileURL: URL { url.appendingPathComponent(store.recipe(for: id)!.fileName) }
    var file: String {
        store.flushPendingMarkdownSave()
        return try! String(contentsOf: fileURL, encoding: .utf8)
    }
    func scale(_ servings: Int) async {
        builder.scaleRecipeServings(to: servings)
        await settle()
    }
    func close() {
        try? FileManager.default.removeItem(at: url)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

func body(_ markdown: String) -> String {
    RecipeMarkdownFrontmatter.renderableBody(markdown).trimmingCharacters(in: .whitespacesAndNewlines)
}

// the text as written comes back word for word after a relaunch, and only a scaled page keeps it in its file
let library = Library()
defer { library.close() }
let written = body(library.builder.recipeMarkdown)
precondition(!library.file.contains("\"original\"") && library.builder.originalRecipeServings == 4)
await library.scale(8)
let doubled = body(library.builder.recipeMarkdown)
precondition(doubled.contains("Toss 600 g beets with 30 ml oil and 1 tsp salt.") && doubled.contains("whisk 2 eggs"), doubled)
precondition(doubled.contains("220°C") && doubled.contains("a 9\\-inch pan") && doubled.contains("Keep 1/4 cup of the dressing"), doubled)
precondition(library.file.contains("\"original\""))
await library.scale(3)
let fromWritten = body(library.builder.recipeMarkdown)
await library.scale(6)
library.launch()
precondition(library.builder.recipeServings == 6 && library.builder.originalRecipeServings == 4, "the picker forgot the original count")
await library.scale(3)
precondition(body(library.builder.recipeMarkdown) == fromWritten, "rounding built up across a relaunch")
library.launch()
await library.scale(4)
precondition(body(library.builder.recipeMarkdown) == written, "the text as written did not come back")
precondition(!library.file.contains("\"original\""))

// a unit switch and a servings change both come back after a relaunch
let other = UUID()
var secondRoast = roast
secondRoast.title = "Another Roast"
library.store.upsert(
    sessionID: other, title: secondRoast.title, framework: .bowls,
    recipeMarkdown: RecipeMarkdownRenderer.render(recipe: secondRoast, framework: .bowls),
    selections: RecipeSelections(), ingredientEntries: secondRoast.ingredientEntries
)
let otherURL = library.store.fileURL(for: library.store.recipe(for: other)!)!
let otherDocument = try Data(contentsOf: otherURL)
await library.scale(8)
library.builder.switchRecipeUnits(to: .usCustomary)
await settle()
let customary = body(library.builder.recipeMarkdown)
library.launch()
precondition(body(library.builder.recipeMarkdown) == customary && library.builder.originalRecipeServings == 4)
precondition(library.builder.recipeMeasurementSystem == .usCustomary)
let otherAfterConversion = try Data(contentsOf: otherURL)
precondition(library.store.recipe(for: other)?.title == secondRoast.title)
precondition(otherAfterConversion == otherDocument, "converting the open recipe changed a second file")
await library.scale(4)
library.builder.switchRecipeUnits(to: .metric)
await settle()
precondition(body(library.builder.recipeMarkdown) == written, "units and servings did not come back to the text as written")

// typing on a scaled page makes it the new original, in the file too
await library.scale(8)
library.session.updateMarkdown(library.builder.recipeMarkdown.replacingOccurrences(of: "Stir in", with: "Fold in"), for: library.id)
precondition(!library.file.contains("\"original\""))
library.launch()
precondition(library.builder.originalRecipeServings == 8)

// a file from before the original was kept loads, with its own count as the original
let old = Library()
defer { old.close() }
precondition(!old.file.contains("\"original\""))
old.launch()
precondition(old.builder.recipeServings == 4 && old.builder.originalRecipeServings == 4)
await old.scale(2)
precondition(body(old.builder.recipeMarkdown).contains("Toss 150 g beets"))

// a body another app changed drops the original, so going back can't undo that change
let edited = Library()
defer { edited.close() }
await edited.scale(8)
let outside = edited.file.replacingOccurrences(of: "Stir in 250 ml yogurt.", with: "Stir in 250 ml yogurt and serve hot.")
precondition(outside != edited.file && outside.contains("\"original\""))
try! outside.write(to: edited.fileURL, atomically: true, encoding: .utf8)
edited.launch()
precondition(edited.builder.originalRecipeServings == 8, "a stale original came back")
await edited.scale(4)
precondition(body(edited.builder.recipeMarkdown).contains("serve hot"), "going back undid the other app's change")
precondition(RecipeMarkdownFrontmatter.split(edited.file).metadata?.original?.markdown.contains("serve hot") == true)

// the same holds when the change arrives while the app is open
let live = Library()
defer { live.close() }
await live.scale(8)
let changed = live.file.replacingOccurrences(of: "Stir in 250 ml yogurt.", with: "Stir in 250 ml yogurt and serve hot.")
try! changed.write(to: live.fileURL, atomically: true, encoding: .utf8)
let previous = live.store.recipes
live.store.syncFromDisk()
live.session.libraryDidChange(from: previous)
live.session.loadExternalEdits(to: [live.id])
precondition(live.builder.recipeMarkdown.contains("serve hot") && live.builder.originalRecipeServings == 8)
await live.scale(4)
precondition(body(live.builder.recipeMarkdown).contains("serve hot"))
live.launch()
precondition(live.builder.originalRecipeServings == 8 && body(live.builder.recipeMarkdown).contains("serve hot"))

print("The text as written, its count and its units survive a relaunch, and old or outside-edited files load without it")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
"$out/test"
