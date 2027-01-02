#!/bin/sh
# checks that a saved review never lands on another recipe or replaces another app's text, and that a stopped edit keeps the whole draft
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift > "$out/extracted.swift"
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
// holds every edit open
final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var edits: [CheckedContinuation<RecipeEditPatchResult, Error>] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { throw CancellationError() }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        try await withCheckedThrowingContinuation { edits.append($0) }
    }
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

var failures = 0
func check(_ what: String, _ isRight: Bool) {
    if !isRight { failures += 1 }
    print(isRight ? "ok   \(what)" : "FAIL \(what)")
}
func page(_ title: String, step: String = "Cook the rice.") -> String {
    "# \(title)\n\nA quick dinner.\n\n## Ingredients\n\n- 1 cup rice\n\n## Steps\n\n1. \(step)"
}
func review(of title: String) -> RecipeEditPendingDiff {
    var review = RecipeEditPendingDiff(recipe: RecipeMarkdownRecipeParser.parse(page(title), framework: .bowls)!)
    review.merge([RecipeEditAppliedChange(section: .title, index: nil, before: title, after: "Changed title")])
    return review
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lost-text-\(UUID().uuidString)")
final class Kitchen {
    let url = folder.appendingPathComponent(UUID().uuidString)
    let store: RecipeLibraryStore
    init() { store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!, watchDirectory: false) }
    func add(_ title: String) -> UUID {
        let id = UUID()
        store.upsert(sessionID: id, title: title, framework: .bowls, recipeMarkdown: page(title), selections: RecipeSelections())
        return id
    }
    func writeFromAnotherApp(_ recipe: SavedRecipe) {
        let file = url.appendingPathComponent(recipe.fileName)
        let text = try! String(contentsOf: file, encoding: .utf8)
        try! text.replacingOccurrences(of: "Cook the rice.", with: "From another app.").write(to: file, atomically: true, encoding: .utf8)
    }
    var files: [String] {
        try! FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil).compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

// another app changed the file, and the app hasn't read it again yet
func reviewOfAChangedFile() {
    let kitchen = Kitchen(), id = kitchen.add("Rice")
    kitchen.writeFromAnotherApp(kitchen.store.recipe(for: id)!)
    kitchen.store.updateReview(review(of: "Rice"), for: id)
    check("another app's text survives a saved review", kitchen.files.contains { $0.contains("From another app.") })
    check("the window hears of that text", kitchen.store.externalEditRevisions[id] == 1)
    check("changes made to the old text aren't kept", kitchen.store.recipe(for: id)?.review == nil)
    kitchen.store.updateReview(review(of: "Rice"), for: id)
    check("the next review is saved", kitchen.store.recipe(for: id)?.review != nil)
}

// saving the typed text of one recipe adds a copy on top, which moves every other recipe down
func reviewBesideTypedText() {
    let kitchen = Kitchen()
    for title in ["One", "Two", "Three"] { _ = kitchen.add(title) }
    let target = kitchen.store.recipes[1], typed = kitchen.store.recipes[2]
    kitchen.writeFromAnotherApp(typed)
    kitchen.store.scheduleMarkdownSave(page(typed.title, step: "Typed here."), for: typed.id)
    kitchen.store.updateReview(review(of: target.title), for: target.id)
    check("a copy was added", kitchen.store.recipes.count == 4)
    check("a review is saved on its own recipe", kitchen.store.recipes.filter { $0.review != nil }.map(\.id) == [target.id])
}

func stoppedEdit() async {
    let kitchen = Kitchen(), id = kitchen.add("Rice"), service = RecipeGenerationService()
    let session = RecipeSessionController(recipeID: id, framework: .bowls, libraryStore: kitchen.store, generationService: service)
    let builder = session.activeBuilder
    let edits = ["FIRST ", "SECOND ", "THIRD "].map { $0 + String(repeating: "x", count: 100) }
    builder.returnToDraft(UnfinishedPrompt(recipeID: id, kind: .edit, text: edits[0], queuedEdits: Array(edits.dropFirst()), page: nil))
    let draft = edits.joined(separator: "\n")
    _ = builder.submitRecipeEditPrompt("make it vegan")
    for _ in 0..<300 where service.edits.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }

    _ = builder.submitRecipeEditPrompt("in line")
    builder.editQueuedEditPrompt(builder.editQueue.items[0].id)
    check("a prompt taken out of the line leaves the draft whole", builder.editPromptDraft == "in line\n" + draft && builder.editQueue.isEmpty)
    builder.stopGeneration()
    check("a stopped edit leaves the draft whole", builder.editPromptDraft == "make it vegan\nin line\n" + draft)
    check("the field has room for it", builder.editPromptDraftLimit >= builder.editPromptDraft.count)
    builder.editPromptDraft = ""
    check("an empty field goes back to the length of one edit", builder.editPromptDraftLimit == RecipeSelections.maxEditPromptLength)
}

reviewOfAChangedFile()
reviewBesideTypedText()
await stoppedEdit()
try? FileManager.default.removeItem(at: folder)
exit(failures == 0 ? 0 : 1)
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
{ echo 'import Foundation'; cat "$out/extracted.swift"; } > "$out/sheet.swift"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    "$out/sheet.swift" "$out/main.swift" -o "$out/test"
"$out/test"
