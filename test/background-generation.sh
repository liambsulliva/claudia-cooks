#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
{
    echo "import Foundation"
    sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift
    sed -n '/^final class ModelTurnQueue {/,/^}/p' Services/RecipeGenerationService.swift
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

// a library in a scratch folder with one session, fed the store's changes as the window does
final class Kitchen {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("background-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.background.\(UUID().uuidString)"
    let store: RecipeLibraryStore
    let service = RecipeGenerationService()
    let a = UUID()
    let session: RecipeSessionController
    private var seen: [SavedRecipe]

    init(explicit: Bool = true) {
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
        service.usesExplicitGenerateTrigger = explicit
        session = RecipeSessionController(recipeID: a, framework: .bowls, libraryStore: store, generationService: service)
        seen = store.recipes
    }

    func sync() {
        let previous = seen
        seen = store.recipes
        session.libraryDidChange(from: previous)
        session.loadDeferredExternalEdits()
    }
    func add(_ title: String, _ framework: RecipeFramework) -> UUID {
        let id = UUID()
        store.upsert(sessionID: id, title: title, framework: framework, recipeMarkdown: text(title), selections: RecipeSelections())
        sync()
        return id
    }
    func text(_ title: String, step: String = "Boil the pasta.") -> String {
        "# \(title)\n\n## Ingredients\n\n- 8 oz pasta\n\n## Steps\n\n1. \(step)"
    }
    func saved(_ id: UUID) -> SavedRecipe { store.recipe(for: id)! }
    func file(_ id: UUID) -> String {
        store.flushPendingMarkdownSave()
        return try! String(contentsOf: url.appendingPathComponent(saved(id).fileName), encoding: .utf8)
    }
    func sheet(_ id: UUID) -> PaperSheet { session.paperSheets.first { $0.id == id }! }
    var builder: RecipeBuilderViewModel { session.activeBuilder }
    var working: Set<UUID> { session.generatingRecipeIDs }
    func close() {
        try? FileManager.default.removeItem(at: url)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

func generatesWhileAnotherIsEdited(explicit: Bool) async {
    let kitchen = Kitchen(explicit: explicit)
    defer { kitchen.close() }
    let (session, service, a) = (kitchen.session, kitchen.service, kitchen.a)
    let b = kitchen.add("Pasta", .sautes)
    let untouched = kitchen.file(b)
    let writer = kitchen.builder

    writer.toggle("chicken", in: .protein)
    writer.submitRecipePrompt("chicken dinner")
    await until("a starts") { service.generations.count == 1 && kitchen.working == [a] }
    service.generations[0].partial?(recipe("First Words"))
    await until("a streams") { writer.recipeMarkdown.contains("First Words") }

    // leaving keeps the request, and the other recipe opens with its own text and prompt
    session.open(b)
    kitchen.sync()
    precondition(session.activeRecipeID == b && kitchen.builder !== writer && kitchen.working == [a])
    precondition(kitchen.builder.framework == .sautes && kitchen.builder.promptDraft.isEmpty && !kitchen.builder.isGenerating)
    precondition(kitchen.builder.recipeMarkdown.contains("Pasta") && service.cancelled == 0)

    // text streamed in the background, past the preview's 40 ms limit, stays off the open recipe and its file
    await settle()
    service.generations[0].partial?(recipe("More Words"))
    await until("a streams in the background") { writer.recipeMarkdown.contains("More Words") }
    precondition(kitchen.sheet(b).markdown!.contains("Pasta") && kitchen.file(b) == untouched)

    // the open recipe takes typing, ingredients and other units meanwhile
    session.updateMarkdown(kitchen.text("Pasta", step: "Salt the water."), for: b)
    kitchen.builder.switchRecipeUnits(to: .metric)
    if explicit { kitchen.builder.toggle("tofu", in: .protein) }
    kitchen.builder.promptDraft = "half typed"
    kitchen.sync()
    precondition(kitchen.file(b).contains("Salt the water.") && kitchen.working == [a])

    // a late report from the sheet that was left doesn't touch the recipe being written
    session.updateMarkdown("# Stale", for: a)
    precondition(writer.recipeMarkdown.contains("More Words"))

    // coming back shows the live text
    session.open(a)
    kitchen.sync()
    precondition(kitchen.builder === writer && writer.isGenerating)
    precondition(kitchen.sheet(a).markdown!.contains("More Words") && !kitchen.sheet(a).isBlank)
    await settle()
    service.generations[0].partial?(recipe("Even More Words"))
    await until("a still streams") { kitchen.sheet(a).markdown!.contains("Even More Words") }

    // finishing in the background saves to its own recipe
    session.open(b)
    precondition(kitchen.builder.promptDraft == "half typed")
    let openText = kitchen.builder.recipeMarkdown
    service.generations[0].finish.resume(returning: recipe("Chicken Bowl"))
    await until("a finishes") { kitchen.working.isEmpty }
    kitchen.sync()
    let saved = kitchen.saved(a)
    precondition(saved.title == "Chicken Bowl" && saved.framework == .bowls && !saved.isBlank)
    precondition(RecipeSelections(stored: saved.selections).customPrompt == "chicken dinner")
    precondition(RecipeSelections(stored: saved.selections) == writer.selections)
    precondition(kitchen.file(a).contains("Chicken Bowl") && kitchen.sheet(a).markdown!.contains("Chicken Bowl"))
    precondition(session.activeRecipeID == b && kitchen.builder.recipeMarkdown == openText)
    precondition(kitchen.saved(b).title == "Pasta" && kitchen.saved(b).framework == .sautes)
    precondition(kitchen.file(b).contains("Salt the water.") && !kitchen.file(b).contains("Chicken Bowl"))
    precondition(kitchen.store.recipes.count == 2)

    session.open(a)
    precondition(!kitchen.builder.isGenerating && kitchen.builder.currentRecipe?.title == "Chicken Bowl")
    precondition(!kitchen.builder.hasStaleSelections && kitchen.builder.errorMessage == nil)
}

func editsInTheBackground() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, service) = (kitchen.session, kitchen.service)
    let b = kitchen.add("Pasta", .sautes), c = kitchen.add("Soup", .sautes)

    session.open(b)
    let editor = kitchen.builder
    precondition(editor.submitRecipeEditPrompt("rename it") && editor.submitRecipeEditPrompt("again"))
    await until("the edit starts") { service.edits.count == 1 && kitchen.working == [b] }
    session.open(c)
    kitchen.sync()

    // the queue goes on in the background, and the changes wait for review
    service.edits[0].finish.resume(returning: "Lemon Pasta")
    await until("the queued edit starts") { service.edits.count == 2 }
    precondition(service.edits[1].prompt == "again" && kitchen.working == [b])
    service.edits[1].finish.resume(returning: "Garlic Pasta")
    await until("the edits finish") { kitchen.working.isEmpty }
    kitchen.sync()
    precondition(editor.hasPendingRecipeEdit && !kitchen.builder.hasPendingRecipeEdit)
    precondition(kitchen.saved(b).title == "Pasta" && kitchen.builder.recipeMarkdown.contains("Soup"))

    // the review survives another switch and a late report from its sheet
    session.updateMarkdown("# Review text", for: b)
    session.open(b)
    session.open(c)
    session.open(b)
    kitchen.sync()
    precondition(kitchen.builder === editor && editor.canReviewPendingRecipeEdit)
    precondition(editor.pendingRecipeEdit?.proposedRecipe.title == "Garlic Pasta" && !kitchen.file(b).contains("Review text"))
    editor.acceptAllPendingRecipeEditChanges()
    kitchen.sync()
    precondition(kitchen.saved(b).title == "Garlic Pasta" && kitchen.saved(c).title == "Soup")

    // a failed edit keeps its message and prompt for the return
    precondition(editor.submitRecipeEditPrompt("fail"))
    await until("the failing edit starts") { service.edits.count == 3 }
    session.open(c)
    service.edits[2].finish.resume(throwing: URLError(.badServerResponse))
    await until("the edit fails") { kitchen.working.isEmpty }
    precondition(kitchen.builder.errorMessage == nil)
    session.open(b)
    precondition(kitchen.builder.errorMessage != nil && kitchen.builder.editPromptDraft == "fail")
}

func startsAnotherRecipe() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, service, a) = (kitchen.session, kitchen.service, kitchen.a)
    let writer = kitchen.builder
    writer.submitRecipePrompt("chicken dinner")
    await until("a starts") { service.generations.count == 1 }

    // the page being written looks blank in the library, but a new recipe doesn't land on it
    session.startRecipe(with: .bowls)
    kitchen.sync()
    let b = session.activeRecipeID
    precondition(b != a && kitchen.saved(b).framework == .bowls && kitchen.store.recipes.count == 2)
    precondition(kitchen.working == [a] && writer.isGenerating && kitchen.builder.promptDraft.isEmpty)

    // an untouched page is used again
    session.startRecipe(with: .sautes)
    let c = session.activeRecipeID
    session.startRecipe(with: .bowls)
    precondition(session.activeRecipeID == b)
    session.startRecipe(with: .sautes)
    precondition(session.activeRecipeID == c && kitchen.store.recipes.count == 3)

    // two recipes write at once, and each lands in its own file
    kitchen.builder.submitRecipePrompt("noodles")
    await until("c starts") { service.generations.count == 2 && kitchen.working == [a, c] }
    precondition(service.generations[1].framework == .sautes && service.cancelled == 0)
    service.generations[1].finish.resume(returning: recipe("Noodles"))
    await until("c finishes") { kitchen.working == [a] }
    service.generations[0].finish.resume(returning: recipe("Chicken Bowl"))
    await until("a finishes") { kitchen.working.isEmpty }
    kitchen.sync()
    precondition(kitchen.saved(a).title == "Chicken Bowl" && kitchen.saved(a).framework == .bowls)
    precondition(kitchen.saved(c).title == "Noodles" && kitchen.saved(c).framework == .sautes && kitchen.saved(b).isBlank)
}

func deletesWhileGenerating() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, service, a) = (kitchen.session, kitchen.service, kitchen.a)
    let b = kitchen.add("Pasta", .sautes)

    // deleted from the sidebar while in the background
    kitchen.builder.submitRecipePrompt("chicken dinner")
    await until("a starts") { service.generations.count == 1 }
    session.open(b)
    session.delete(kitchen.saved(a))
    kitchen.sync()
    precondition(kitchen.working.isEmpty && session.builder(for: a) == nil && session.activeRecipeID == b)
    service.generations[0].partial?(recipe("Late"))
    service.generations[0].finish.resume(returning: recipe("Late"))
    await settle()
    precondition(service.cancelled == 1 && kitchen.store.recipes.map(\.id) == [b])
    precondition(kitchen.builder.recipeMarkdown.contains("Pasta"))

    // deleted while open, which opens the next recipe
    session.startRecipe(with: .bowls)
    let c = session.activeRecipeID
    kitchen.builder.submitRecipePrompt("rice")
    await until("c starts") { service.generations.count == 2 && kitchen.working == [c] }
    session.delete(kitchen.saved(c))
    kitchen.sync()
    precondition(session.activeRecipeID == b && kitchen.working.isEmpty && !kitchen.builder.isGenerating)

    // deleted by another app
    precondition(kitchen.builder.submitRecipeEditPrompt("rename it"))
    await until("the edit starts") { service.edits.count == 1 && kitchen.working == [b] }
    kitchen.store.delete(recipe: kitchen.saved(b))
    kitchen.sync()
    precondition(kitchen.working.isEmpty && session.builder(for: b) == nil && session.activeRecipeID != b)
    service.generations[1].finish.resume(returning: recipe("Late"))
    service.edits[0].finish.resume(returning: "Late")
    await settle()
    precondition(service.cancelled == 3 && kitchen.store.recipes.isEmpty && kitchen.builder.recipeMarkdown.isEmpty)

    // the empty page that is left still generates
    kitchen.builder.submitRecipePrompt("soup")
    await until("the new page starts") { service.generations.count == 3 }
    service.generations[2].finish.resume(returning: recipe("Soup"))
    await until("the new page finishes") { kitchen.working.isEmpty }
    precondition(kitchen.store.recipes.map(\.title) == ["Soup"] && kitchen.store.recipes[0].id == session.activeRecipeID)
}

func stopsOneOfTwo() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, service, a) = (kitchen.session, kitchen.service, kitchen.a)
    let writer = kitchen.builder
    writer.submitRecipePrompt("chicken dinner")
    session.startRecipe(with: .sautes)
    let b = session.activeRecipeID
    kitchen.builder.submitRecipePrompt("noodles")
    await until("both start") { service.generations.count == 2 && kitchen.working == [a, b] }
    kitchen.builder.stopGeneration()
    precondition(kitchen.working == [a] && writer.isGenerating)
    for generation in service.generations { generation.finish.resume(returning: recipe("Done")) }
    await until("a finishes") { kitchen.working.isEmpty }
    precondition(service.cancelled == 1 && kitchen.saved(a).title == "Done" && kitchen.saved(b).isBlank)
}

// iOS closed the app while three prompts were unanswered, and a new session on the same files sends them again
func resumesAfterTheAppWasClosed() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, a) = (kitchen.session, kitchen.a)
    let b = kitchen.add("Pasta", .sautes), c = kitchen.add("Soup", .sautes)
    precondition(session.unfinishedPrompts.isEmpty)
    kitchen.builder.toggle("chicken", in: .protein)
    kitchen.builder.submitRecipePrompt("chicken dinner")
    session.open(b)
    precondition(kitchen.builder.submitRecipeEditPrompt("rename it") && kitchen.builder.submitRecipeEditPrompt("again"))
    session.open(c)
    kitchen.builder.translateRecipe(to: .spanish)
    await until("all three start") { kitchen.service.generations.count == 1 && kitchen.service.edits.count == 2 }
    let prompts = session.unfinishedPrompts
    precondition(Set(prompts.map(\.recipeID)) == [a, b, c] && Set(prompts.map(\.kind)) == [.write, .edit, .translate])
    precondition(prompts.first { $0.recipeID == b }?.queuedEdits == ["again"])
    let stored = try! JSONDecoder().decode([UnfinishedPrompt].self, from: JSONEncoder().encode(prompts))
    precondition(stored == prompts)

    let store = RecipeLibraryStore(libraryURL: kitchen.url, userDefaults: UserDefaults(suiteName: kitchen.suite)!, watchDirectory: false)
    let service = RecipeGenerationService()
    let reopened = RecipeSessionController(libraryStore: store, generationService: service)
    let shown = reopened.activeRecipeID
    precondition(reopened.generatingRecipeIDs.isEmpty)
    let gone = UnfinishedPrompt(recipeID: UUID(), kind: .write, text: "", queuedEdits: [], page: nil)
    reopened.resume(stored + [gone])
    precondition(reopened.activeRecipeID == shown && reopened.unfinishedPrompts.count == 3)
    await until("all three start again") { service.generations.count == 1 && service.edits.count == 2 }
    precondition(service.generations[0].framework == .bowls && service.generations[0].selections.customPrompt == "chicken dinner")
    precondition(service.generations[0].selections == kitchen.service.generations[0].selections)
    precondition(Set(service.edits.map(\.prompt)) == Set(kitchen.service.edits.map(\.prompt)))
    // sending them twice does nothing
    reopened.resume(stored)
    await settle()
    precondition(service.generations.count == 1 && service.edits.count == 2)

    service.generations[0].finish.resume(returning: recipe("Chicken Bowl"))
    for edit in service.edits { edit.finish.resume(returning: edit.prompt == "rename it" ? "Lemon Pasta" : "Sopa") }
    await until("the queued edit starts") { service.edits.count == 3 }
    precondition(service.edits[2].prompt == "again" && reopened.unfinishedPrompts.map(\.recipeID) == [b])
    service.edits[2].finish.resume(returning: "Garlic Pasta")
    await until("all finish") { reopened.generatingRecipeIDs.isEmpty }
    precondition(reopened.unfinishedPrompts.isEmpty && store.recipe(for: a)?.title == "Chicken Bowl")
    precondition(reopened.builder(for: b)?.pendingRecipeEdit?.proposedRecipe.title == "Garlic Pasta")
    // a translation goes straight onto the page, without a review
    precondition(reopened.builder(for: c)?.hasPendingRecipeEdit == false && reopened.builder(for: c)?.currentRecipe?.title == "Sopa")
}

// an app opened again on the same files, with a model of its own
func relaunch(_ kitchen: Kitchen) -> (session: RecipeSessionController, store: RecipeLibraryStore, service: RecipeGenerationService) {
    let store = RecipeLibraryStore(libraryURL: kitchen.url, userDefaults: UserDefaults(suiteName: kitchen.suite)!, watchDirectory: false)
    let service = RecipeGenerationService()
    return (RecipeSessionController(libraryStore: store, generationService: service), store, service)
}

// a finished edit waits for its review in the recipe's file, so the next one in line builds on it after a relaunch
func keepsFinishedEditsAcrossLaunches() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let b = kitchen.add("Pasta", .sautes)
    kitchen.session.open(b)
    precondition(kitchen.builder.submitRecipeEditPrompt("first") && kitchen.builder.submitRecipeEditPrompt("second"))
    await until("the first edit starts") { kitchen.service.edits.count == 1 }
    kitchen.service.edits[0].finish.resume(returning: "Lemon Pasta")
    await until("the second edit starts") { kitchen.service.edits.count == 2 }
    let prompts = kitchen.session.unfinishedPrompts
    precondition(prompts.map(\.text) == ["second"])

    let app = relaunch(kitchen)
    app.session.resume(prompts)
    await until("the second edit starts again") { app.service.edits.count == 1 }
    precondition(app.service.edits[0].prompt == "second" && app.service.edits[0].recipe.title == "Lemon Pasta")
    precondition(app.store.recipe(for: b)?.title == "Pasta")
    app.service.edits[0].finish.resume(returning: "Garlic Pasta")
    await until("it finishes") { app.session.generatingRecipeIDs.isEmpty }

    // with nothing running, the review is still there, and rejecting it clears the file
    let later = relaunch(kitchen)
    later.session.open(b)
    precondition(later.session.activeBuilder.pendingRecipeEdit?.proposedRecipe.title == "Garlic Pasta")
    later.session.activeBuilder.denyPendingRecipeEditChange(later.session.activeBuilder.pendingRecipeEdit!.changes[0].id)
    precondition(later.store.recipe(for: b)?.review == nil && relaunch(kitchen).store.recipe(for: b)?.review == nil)
}

// a new recipe that is written again keeps what another app put on its page while this one was closed
func keepsPagesChangedWhileClosed() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (a, b) = (kitchen.a, kitchen.add("Soup", .soups))
    kitchen.builder.submitRecipePrompt("chicken dinner")
    kitchen.session.open(b)
    kitchen.builder.submitRecipePrompt("another soup")
    await until("both start") { kitchen.service.generations.count == 2 }
    let prompts = kitchen.session.unfinishedPrompts
    let file = kitchen.url.appendingPathComponent(kitchen.saved(b).fileName)
    let text = try! String(contentsOf: file, encoding: .utf8)
    try! text.replacingOccurrences(of: "Boil the pasta.", with: "Simmer the leeks.").write(to: file, atomically: true, encoding: .utf8)

    let app = relaunch(kitchen)
    app.session.resume(prompts)
    app.session.resume(prompts)
    await until("both start again") { app.service.generations.count == 2 }
    for generation in app.service.generations { generation.finish.resume(returning: recipe("New \(generation.framework.title)")) }
    await until("both finish") { app.session.generatingRecipeIDs.isEmpty }
    let copies = app.store.recipes.filter { ![a, b].contains($0.id) }
    precondition(copies.count == 1 && copies[0].title == "Soup" && app.store.recipeMarkdown(for: copies[0])!.contains("Simmer the leeks."))
    precondition(app.store.recipe(for: b)?.title == "New Soups")
}

// two windows share the file on disk, and a prompt that was sent again once goes back into its field the next time
func keepsPromptsOfEveryWindow() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let file = kitchen.url.appendingPathComponent("unfinished-prompts.json")
    let b = kitchen.add("Pasta", .sautes), c = kitchen.add("Soup", .soups)
    func stored() -> Bool { FileManager.default.fileExists(atPath: file.path) }

    let prompts = UnfinishedPrompts(fileURL: file)
    var second: RecipeSessionController? = RecipeSessionController(libraryStore: kitchen.store, generationService: kitchen.service)
    prompts.follow(kitchen.session)
    prompts.follow(second!)
    kitchen.session.open(b)
    precondition(kitchen.builder.submitRecipeEditPrompt("window one") && kitchen.builder.submitRecipeEditPrompt("then this"))
    second!.open(c)
    precondition(second!.activeBuilder.submitRecipeEditPrompt("window two"))
    await until("both edits start") { kitchen.service.edits.count == 2 }
    await settle()

    // the app is closed here, and opened again with one window
    let app = relaunch(kitchen)
    let again = UnfinishedPrompts(fileURL: file)
    again.follow(app.session)
    precondition(app.session.generatingRecipeIDs == [b, c])
    await until("both edits start again") { app.service.edits.count == 2 }
    // a prompt sent next to them has not been sent again yet
    app.session.startRecipe(with: .bowls)
    let d = app.session.activeRecipeID
    app.session.activeBuilder.submitRecipePrompt("chicken dinner")
    await settle()

    // it crashes on screen, so only the new prompt is sent, and the edits wait in their fields
    let crashed = relaunch(kitchen)
    let crashedPrompts = UnfinishedPrompts(fileURL: file)
    crashedPrompts.follow(crashed.session)
    precondition(crashed.session.generatingRecipeIDs == [d])
    precondition(crashed.session.builder(for: b)?.editPromptDraft == "window one\nthen this")
    precondition(crashed.session.builder(for: c)?.editPromptDraft == "window two")

    // a third crash gives the new prompt back too, and the edits still wait as the user left them
    crashed.session.builder(for: c)!.editPromptDraft = "window two, shorter"
    await settle()
    let last = relaunch(kitchen), lastPrompts = UnfinishedPrompts(fileURL: file)
    lastPrompts.follow(last.session)
    precondition(last.session.generatingRecipeIDs.isEmpty && last.session.builder(for: d)?.promptDraft == "chicken dinner")
    precondition(last.session.builder(for: b)?.editPromptDraft == "window one\nthen this")
    precondition(last.session.builder(for: c)?.editPromptDraft == "window two, shorter")
    // closing the app there doesn't send them either
    lastPrompts.appDidLeave()
    let quiet = relaunch(kitchen), quietPrompts = UnfinishedPrompts(fileURL: file)
    quietPrompts.follow(quiet.session)
    precondition(quiet.session.generatingRecipeIDs.isEmpty && quiet.session.builder(for: c)?.editPromptDraft == "window two, shorter")
    // one is sent and the other cleared, so nothing is left to keep once the sent one is done
    quiet.session.open(b)
    quiet.session.activeBuilder.submitEditPromptDraft()
    quiet.session.builder(for: c)!.editPromptDraft = ""
    await until("the sent edit starts") { quiet.service.edits.count == 1 }
    await settle()
    precondition(quiet.session.unfinishedPrompts.map(\.kind) == [.edit] && stored())
    quiet.service.edits[0].finish.resume(returning: "Pasta")
    await until("the file goes with the last edit") { !stored() }

    // the first launch goes on: a closed window's prompt finishes, and the other window's stays on disk until it does too
    weak var closed = second
    second = nil
    kitchen.service.edits.first { $0.prompt == "window two" }!.finish.resume(returning: "Leek Soup")
    await until("the closed window lets go") { closed == nil }
    precondition(stored() && kitchen.saved(c).review != nil)
    kitchen.service.edits.first { $0.prompt == "window one" }!.finish.resume(returning: "Lemon Pasta")
    await until("the next edit starts") { kitchen.service.edits.count == 3 }
    kitchen.service.edits[2].finish.resume(returning: "Garlic Pasta")
    await until("nothing is left on disk") { !stored() }

    // leaving the app alive means it didn't crash, so its prompts are sent again however often iOS closes it
    kitchen.builder.submitRecipeEditPrompt("once more")
    await until("it is on disk") { stored() }
    for _ in 0..<3 {
        let app = relaunch(kitchen)
        let prompts = UnfinishedPrompts(fileURL: file)
        prompts.follow(app.session)
        precondition(app.session.generatingRecipeIDs == [b])
        prompts.appDidLeave()
    }
}

// edits that were given back can be longer together than one edit may be, and none of their text is lost
func sendsGivenBackEditsOneByOne() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let b = kitchen.add("Pasta", .sautes)
    kitchen.session.open(b)
    let edits = [
        "Swap the rice for quinoa and stir in a handful of chopped parsley right before you serve it",
        "Use half of the salt, and add the juice of one lemon together with a spoon of olive oil",
        "Write the steps for one large pan, so that there is only a single thing to wash up later",
    ]
    kitchen.session.returnToDraft([UnfinishedPrompt(recipeID: b, kind: .edit, text: edits[0], queuedEdits: Array(edits[1...]), page: nil)])
    let draft = edits.joined(separator: "\n")
    precondition(draft.count > RecipeSelections.maxEditPromptLength)
    precondition(kitchen.builder.editPromptDraft == draft && kitchen.builder.editPromptDraftLimit == draft.count)
    kitchen.builder.submitEditPromptDraft()
    precondition(kitchen.builder.editPromptDraft.isEmpty && kitchen.builder.editPromptDraftLimit == RecipeSelections.maxEditPromptLength)
    for (index, edit) in edits.enumerated() {
        await until("edit \(index) starts") { kitchen.service.edits.count == index + 1 }
        precondition(kitchen.service.edits[index].prompt == edit)
        kitchen.service.edits[index].finish.resume(returning: "Pasta \(index)")
    }
    await until("they finish") { kitchen.session.generatingRecipeIDs.isEmpty }
}

// the app's own queue, which keeps a second request from reaching the model early
func turns() async {
    let queue = ModelTurnQueue()
    var started: [String] = []
    var release: [String: CheckedContinuation<Void, Never>] = [:]
    func job(_ name: String) -> Task<Bool, Never> {
        Task {
            do {
                try await queue.run {
                    started.append(name)
                    await withCheckedContinuation { release[name] = $0 }
                    try Task.checkCancellation()
                }
                return true
            } catch {
                return false
            }
        }
    }
    var jobs: [String: Task<Bool, Never>] = [:]
    for name in ["one", "two", "three", "four"] {
        jobs[name] = job(name)
        await settle()
    }
    precondition(started == ["one"])

    // a waiting request leaves at once, and the running one goes on
    jobs["two"]!.cancel()
    let left = await jobs["two"]!.value
    precondition(!left && started == ["one"])
    release["one"]!.resume()
    let first = await jobs["one"]!.value
    await until("the next in line") { started == ["one", "three"] }

    // a stopped request hands the model on
    jobs["three"]!.cancel()
    release["three"]!.resume()
    let third = await jobs["three"]!.value
    await until("after a stop") { started == ["one", "three", "four"] }
    release["four"]!.resume()
    let fourth = await jobs["four"]!.value
    precondition(first && !third && fourth)

    let free = job("five")
    await until("an idle queue") { started.last == "five" }
    release["five"]!.resume()
    let last = await free.value
    precondition(last)
}

await generatesWhileAnotherIsEdited(explicit: true)
await generatesWhileAnotherIsEdited(explicit: false)
await editsInTheBackground()
await startsAnotherRecipe()
await deletesWhileGenerating()
await stopsOneOfTwo()
await resumesAfterTheAppWasClosed()
await keepsFinishedEditsAcrossLaunches()
await keepsPagesChangedWhileClosed()
await keepsPromptsOfEveryWindow()
await sendsGivenBackEditsOneByOne()
await turns()
print("Background generation, edits, new recipes, deletes, stops, reopening and model turns pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    ../claudia-cooks-ios/Engine/UnfinishedPrompts.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
"$out/test"
