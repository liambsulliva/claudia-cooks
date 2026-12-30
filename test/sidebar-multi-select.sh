#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift | sed '1i\
import Foundation
' > "$out/extracted.swift"
cat > "$out/main.swift" <<'SWIFT'
import AppKit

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

// holds every request open until the test finishes it, and returns late after a stop
final class RecipeGenerationService {
    struct Generation {
        let framework: RecipeFramework
        let selections: RecipeSelections
        let partial: (@Sendable (GeneratedRecipe) -> Void)?
        let finish: CheckedContinuation<GeneratedRecipe, Error>
    }
    struct Edit {
        let recipe: GeneratedRecipe
        let prompt: String
        let finish: CheckedContinuation<String, Error>
    }
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var generations: [Generation] = []
    var edits: [Edit] = []
    var cancelled = 0
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        let recipe = try await withCheckedThrowingContinuation {
            generations.append(Generation(framework: framework, selections: selections, partial: onPartialResponse, finish: $0))
        }
        if Task.isCancelled { cancelled += 1 }
        return recipe
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let title = try await withCheckedThrowingContinuation { edits.append(Edit(recipe: recipe, prompt: editPrompt, finish: $0)) }
        if Task.isCancelled { cancelled += 1 }
        return RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: title))], to: recipe)
    }
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

func recipe(_ title: String) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: title, summary: "A quick dinner.", macros: nil,
        ingredients: [],
        steps: ["Heat the oil.", "Cook the chicken.", "Serve over the rice."], tips: []
    )
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 lb", name: "chicken")])
    return recipe
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

typealias Keys = HorizontalArrowKeyMonitor.Coordinator

let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
let all = [a, b, c, d, e]

func opened(_ id: UUID, in visible: [UUID] = all) -> SidebarRecipeSelection {
    var selection = SidebarRecipeSelection()
    selection.prune(openID: id, visibleIDs: visible)
    return selection
}

func clicks() {
    typealias Click = SidebarRecipeSelection.Click
    precondition(Click(command: false, shift: false) == .plain && Click(command: true, shift: false) == .toggle)
    precondition(Click(command: false, shift: true) == .range && Click(command: true, shift: true) == .addRange)

    // the open recipe starts selected, and a plain click leaves one row and moves the anchor
    var selection = opened(b)
    precondition(selection.selectedRecipeIDs == [b] && selection.anchorID == b && !selection.hasMultiple)
    selection.click(d, .toggle, openID: b, visibleIDs: all)
    selection.click(c, .plain, openID: b, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [c] && selection.anchorID == c)

    // ranges run either way from an anchor that stays put, and replace what was selected
    selection = opened(c)
    selection.click(e, .range, openID: c, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [c, d, e] && selection.anchorID == c)
    selection.click(a, .range, openID: c, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [a, b, c] && selection.anchorID == c)
    selection.click(c, .range, openID: c, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [c])

    // with no anchor the range starts at the open recipe, and with that hidden it is the clicked row
    selection = SidebarRecipeSelection()
    selection.click(d, .range, openID: b, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [b, c, d])
    selection = SidebarRecipeSelection()
    selection.click(d, .range, openID: b, visibleIDs: [c, d, e])
    precondition(selection.selectedRecipeIDs == [d] && selection.anchorID == d)

    // a toggle leaves the other rows alone, and the last one stays selected
    selection = opened(a)
    selection.click(c, .toggle, openID: a, visibleIDs: all)
    selection.click(e, .toggle, openID: a, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [a, c, e] && selection.anchorID == e)
    selection.click(c, .toggle, openID: a, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [a, e])
    selection.click(a, .toggle, openID: a, visibleIDs: all)
    selection.click(e, .toggle, openID: a, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [e])

    // a range with command held joins the rows already picked
    selection = opened(a)
    selection.click(c, .toggle, openID: a, visibleIDs: all)
    selection.click(e, .addRange, openID: a, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [a, c, d, e] && selection.anchorID == c)
}

func filtersAndTargets() {
    // a search drops the rows it hides, and a range skips them
    var selection = opened(a)
    selection.click(d, .range, openID: a, visibleIDs: all)
    selection.prune(openID: a, visibleIDs: [b, d, e])
    precondition(selection.selectedRecipeIDs == [b, d] && selection.anchorID == nil)
    selection.click(b, .plain, openID: a, visibleIDs: [b, d, e])
    selection.click(e, .range, openID: b, visibleIDs: [b, d, e])
    precondition(selection.selectedRecipeIDs == [b, d, e])

    // nothing is selected while the open recipe is hidden, and it comes back with the full list
    selection = opened(a)
    selection.prune(openID: a, visibleIDs: [c, d])
    precondition(selection.selectedRecipeIDs.isEmpty && selection.deleteKeyTargets(visibleIDs: [c, d]).isEmpty)
    selection.prune(openID: a, visibleIDs: all)
    precondition(selection.selectedRecipeIDs == [a])

    // opening a recipe from anywhere else goes back to one row
    selection.click(d, .range, openID: a, visibleIDs: all)
    selection.select(e)
    precondition(selection.selectedRecipeIDs == [e] && selection.anchorID == e)

    // a right-click inside the selection takes all of it in list order, and outside it only that row
    selection = opened(d)
    selection.click(b, .toggle, openID: d, visibleIDs: all)
    precondition(selection.contextMenuTargets(for: d, visibleIDs: all) == [b, d])
    precondition(selection.contextMenuTargets(for: c, visibleIDs: all) == [c])
    precondition(opened(d).contextMenuTargets(for: d, visibleIDs: all) == [d])
    precondition(opened(d).contextMenuTargets(for: a, visibleIDs: all) == [a])

    // the delete key takes the selected rows that are listed
    precondition(selection.deleteKeyTargets(visibleIDs: all) == [b, d])
    precondition(selection.deleteKeyTargets(visibleIDs: [a, d]) == [d])
    precondition(opened(c).deleteKeyTargets(visibleIDs: all) == [c])
}

func deleteKeys() {
    precondition(Keys.isDelete(keyCode: 51, modifiers: []) && Keys.isDelete(keyCode: 51, modifiers: .command))
    precondition(Keys.isDelete(keyCode: 117, modifiers: .function))
    precondition(!Keys.isDelete(keyCode: 51, modifiers: .option) && !Keys.isDelete(keyCode: 51, modifiers: [.command, .shift]))
    precondition(!Keys.isDelete(keyCode: 126, modifiers: []))
}

func deletesABatch() async {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("multi-select-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.multi-select.\(UUID().uuidString)"
    defer {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
    let store = RecipeLibraryStore(libraryURL: folder, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
    let service = RecipeGenerationService()
    let session = RecipeSessionController(recipeID: a, framework: .bowls, libraryStore: store, generationService: service)
    func add(_ title: String) -> UUID {
        let id = UUID()
        store.upsert(
            sessionID: id, title: title, framework: .sautes,
            recipeMarkdown: "# \(title)\n\n## Ingredients\n\n- 8 oz pasta\n\n## Steps\n\n1. Boil the pasta.",
            selections: RecipeSelections()
        )
        return id
    }
    func saved(_ ids: [UUID]) -> [SavedRecipe] { ids.compactMap { store.recipe(for: $0) } }
    func files() -> Int { try! FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".md") }.count }

    let one = add("One"), two = add("Two"), three = add("Three"), kept = add("Kept"), last = add("Last")
    let total = files()

    // a runs in the background and one runs on screen
    session.activeBuilder.submitRecipePrompt("chicken dinner")
    await until("a starts") { service.generations.count == 1 }
    session.open(one)
    precondition(session.activeBuilder.submitRecipeEditPrompt("rename it"))
    await until("the edit starts") { service.edits.count == 1 && session.generatingRecipeIDs == [a, one] }

    let before = store.recipes
    let expected = before.map(\.id).first { [two, kept, last].contains($0) }!
    session.delete(saved([a, one, three]))
    precondition(Set(store.recipes.map(\.id)) == [two, kept, last] && session.generatingRecipeIDs.isEmpty)
    precondition([a, one, three].allSatisfy { session.builder(for: $0) == nil })
    precondition(session.activeRecipeID == expected && store.errorMessage == nil)

    // the window reports the same change afterwards, and late results write nothing
    session.libraryDidChange(from: before)
    service.generations[0].finish.resume(returning: recipe("Late"))
    service.edits[0].finish.resume(returning: "Late")
    await settle()
    precondition(service.cancelled == 2 && session.activeRecipeID == expected)
    precondition(Set(store.recipes.map(\.id)) == [two, kept, last] && files() < total)

    // a batch without the open recipe leaves it open, even when one file was renamed after the alert opened
    session.open(kept)
    let stale = saved([two, last])
    store.upsert(
        sessionID: two, title: "Renamed", framework: .sautes,
        recipeMarkdown: "# Renamed\n\n## Steps\n\n1. Wait.", selections: RecipeSelections()
    )
    session.delete(stale)
    precondition(session.activeRecipeID == kept && store.recipes.map(\.id) == [kept] && files() == 1)

    // deleting everything leaves no page, and a framework starts the first one
    session.delete(saved([kept]))
    precondition(store.recipes.isEmpty && session.activeRecipeID != kept && session.activeBuilder.recipeMarkdown.isEmpty)
    session.startRecipe(with: .soups)
    precondition(store.recipes.count == 1 && store.recipes[0].framework == .soups && session.activeRecipeID == store.recipes[0].id)

    // a file another app adds to an empty library opens
    session.delete(store.recipes)
    let empty = store.recipes
    let added = add("Added")
    session.libraryDidChange(from: empty)
    precondition(empty.isEmpty && session.activeRecipeID == added && session.activeBuilder.recipeMarkdown.contains("Added"))
}

clicks()
filtersAndTargets()
deleteKeys()
await deletesABatch()
print("Clicks, ranges, toggles, search pruning, delete targets, delete keys and batch deletion pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift Utilities/HorizontalArrowKeyMonitor.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
"$out/test"
