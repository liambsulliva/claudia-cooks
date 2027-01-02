#!/bin/sh
# imports files with a stand-in for the model, which gives the same reply every time
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift | { echo "import Foundation"; cat; } > "$out/extracted.swift"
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

final class RecipeGenerationService: RecipeTextProviding {
    struct Writing {
        let request: IdleModelRequest
        let partial: @Sendable (String) -> Void
        let finish: CheckedContinuation<String, Error>
    }
    var usesExplicitGenerateTrigger = false
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var contextLength = 4096
    var generations = 0
    var writings: [Writing] = []
    var edits: [(prompt: String, finish: CheckedContinuation<String, Error>)] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        generations += 1
        throw CancellationError()
    }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        let title = try await withCheckedThrowingContinuation { edits.append((editPrompt, $0)) }
        return RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: title))], to: recipe)
    }
    func writeText(_ request: IdleModelRequest, onStart: () -> Void, onPartialText: @escaping @Sendable (String) -> Void) async throws -> String {
        onStart()
        return try await withCheckedThrowingContinuation { writings.append(Writing(request: request, partial: onPartialText, finish: $0)) }
    }
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

struct TextFiles: RecipeFileReading {
    func text(of files: [URL]) async throws -> RecipeImportText {
        RecipeImportText(lines: try files.flatMap { try String(contentsOf: $0, encoding: .utf8).components(separatedBy: "\n") })
    }
}

let page = """
Lemon Chicken Stew
Serves 6
Ingredients
2 pounds chicken thighs
1 cup white rice
3 cups chicken stock
2 tablespoons lemon juice
Method
Brown the chicken in a heavy pot.
Add the rice and stock, cover and simmer for 25 minutes.
Stir in the lemon juice and serve.
"""
func reply(rice: String = "1 cup white rice", missing: String = "none") -> String {
    """
    F: braises
    T: Lemon Chicken Stew
    I:
    1. 2 pounds chicken thighs
    2. \(rice)
    3. 3 cups chicken stock
    4. 2 tablespoons lemon juice
    P:
    1. Brown the chicken in a heavy pot.
    2. Add the rice and stock, cover and simmer for 25 minutes.
    3. Stir in the lemon juice and serve.
    N: 6 servings
    M: \(missing)
    """
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle() async { try? await Task.sleep(for: .milliseconds(80)) }

final class Kitchen {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString)")
    let desk = FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.import.\(UUID().uuidString)"
    let service = RecipeGenerationService()
    let setup: MLXSetupViewModel
    var store: RecipeLibraryStore
    var session: RecipeSessionController

    init() {
        try! FileManager.default.createDirectory(at: desk, withIntermediateDirectories: true)
        setup = MLXSetupViewModel(generationService: service)
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
        session = RecipeSessionController(
            recipeID: UUID(), framework: .bowls, libraryStore: store, generationService: service, mlxSetup: setup, fileReader: TextFiles()
        )
    }
    func relaunch() {
        store.flushPendingMarkdownSave()
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
        session = RecipeSessionController(libraryStore: store, generationService: service, mlxSetup: setup, fileReader: TextFiles())
    }
    func addPasta() -> UUID {
        let id = UUID()
        store.upsert(
            sessionID: id, title: "Pasta", framework: .sautes,
            recipeMarkdown: "# Pasta\n\n## Ingredients\n\n- 8 oz pasta\n\n## Steps\n\n1. Boil the pasta.", selections: RecipeSelections()
        )
        session.open(id)
        return id
    }
    func file(_ name: String, _ text: String = page) -> URL {
        let file = desk.appendingPathComponent(name)
        try! text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
    var builder: RecipeBuilderViewModel { session.activeBuilder }
    var open: SavedRecipe { store.recipe(for: session.activeRecipeID)! }
    var copies: [String] {
        let folder = url.appendingPathComponent("Originals")
        return (FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String] ?? []).filter { $0.contains("/") }
    }
    func body(_ recipe: SavedRecipe) -> String {
        store.flushPendingMarkdownSave()
        return RecipeMarkdownFrontmatter.split(try! String(contentsOf: store.fileURL(for: recipe)!, encoding: .utf8)).body
    }
    func close() {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: desk)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

func importsBesideAnOpenRecipe() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let pasta = kitchen.addPasta()
    let count = kitchen.store.recipes.count
    kitchen.session.importFiles([kitchen.file("Stew.pdf"), kitchen.file("notes.docx")])
    let id = kitchen.session.activeRecipeID
    precondition(id != pasta && kitchen.store.recipes.count == count + 1 && kitchen.open.title == "Stew" && kitchen.open.isImporting)
    precondition(kitchen.builder.recipeImport?.fileName == "Stew.pdf" && kitchen.copies.count == 1)
    await until("the model starts") { kitchen.service.writings.count == 1 && kitchen.session.waitingRecipeIDs.isEmpty }
    precondition(kitchen.session.generatingRecipeIDs == [id])

    // neither a pick nor a prompt starts a recipe while the file is read
    kitchen.builder.toggle("tofu", in: .protein)
    kitchen.builder.toggle("tofu", in: .protein)
    kitchen.builder.submitRecipePrompt("soup")

    kitchen.service.writings[0].partial("F: braises\nT: Lemon Chicken Stew\nI:\n1. 2 pounds chicken thighs\n")
    await until("the page streams") { kitchen.builder.recipeMarkdown.contains("chicken thighs") }
    precondition(kitchen.builder.framework == .braises && kitchen.session.paperSheets.first { $0.id == id }!.framework == .braises)
    kitchen.service.writings[0].finish.resume(returning: reply())
    await until("the import ends") { !kitchen.builder.isBusy }

    let saved = kitchen.open
    precondition(saved.title == "Lemon Chicken Stew" && saved.framework == .braises && !saved.isBlank && !saved.isImporting)
    precondition(saved.source?.kind == .pdf && saved.review == nil && kitchen.store.originals(of: saved).count == 1)
    precondition(kitchen.builder.recipeServings == 6 && kitchen.builder.pendingRecipeEdit == nil && kitchen.builder.canScaleRecipeServings)
    let chips = kitchen.builder.selections.activeIngredients(for: RecipeFramework.braises.applicableCategories).map { $0.label.lowercased() }
    precondition(chips.contains { $0.contains("chicken") } && chips.contains { $0.contains("rice") }, "\(chips)")
    precondition(!kitchen.builder.hasStaleSelections)
    await settle()
    precondition(kitchen.service.generations == 0 && kitchen.service.writings.count == 1, "an import never generates")

    // another framework changes the label and the color, and the file with them
    let before = kitchen.builder.currentRecipe
    kitchen.session.changeFramework(to: .soups)
    precondition(kitchen.open.framework == .soups && kitchen.builder.framework == .soups && kitchen.builder.currentRecipe == before)
    precondition(kitchen.body(kitchen.open).contains("SOUPS") && !kitchen.body(kitchen.open).contains("BRAISES"))

    kitchen.session.delete(kitchen.open)
    precondition(kitchen.copies.isEmpty, "the copy goes with its recipe")
}

func stopsAndFails() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }

    // an untouched blank page is taken over, and is blank again after a stop
    let blank = kitchen.session.activeRecipeID
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    precondition(kitchen.session.activeRecipeID == blank && kitchen.store.recipes.count == 1)
    await until("the model starts") { kitchen.service.writings.count == 1 }
    kitchen.service.writings[0].partial("F: braises\nT: Lemon Chicken Stew\nI:\n1. 2 pounds chicken thighs\n")
    await until("the page streams") { kitchen.builder.framework == .braises }
    kitchen.builder.stopGeneration()
    kitchen.service.writings[0].finish.resume(returning: reply())
    await settle()
    precondition(kitchen.open.isBlank && kitchen.open.source == nil && kitchen.open.title == RecipeLibraryStore.blankPageTitle)
    precondition(kitchen.builder.framework == .bowls && kitchen.builder.recipeMarkdown.isEmpty && !kitchen.builder.isBusy && kitchen.copies.isEmpty)

    // beside a recipe the new page goes away, and the recipe opens again
    let pasta = kitchen.addPasta()
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the model starts again") { kitchen.service.writings.count == 2 }
    kitchen.builder.stopGeneration()
    kitchen.service.writings[1].finish.resume(returning: reply())
    await settle()
    precondition(kitchen.session.activeRecipeID == pasta && kitchen.store.recipes.count == 2 && kitchen.session.importFailures.isEmpty)

    kitchen.session.importFiles([kitchen.file("Letter.pdf", "Dear Sam,\nThank you for the lovely evening.")])
    await until("the letter is read") { kitchen.service.writings.count == 3 }
    kitchen.service.writings[2].finish.resume(returning: "F: bowls\nM: none")
    await until("the letter gets a second try") { kitchen.service.writings.count == 4 }
    kitchen.service.writings[3].finish.resume(returning: "F: bowls\nM: none")
    await until("the letter fails") { kitchen.session.importFailures.count == 1 }
    precondition(kitchen.session.importFailures[0].error == .noRecipe && kitchen.session.importFailures[0].fileName == "Letter.pdf")
    precondition(kitchen.session.activeRecipeID == pasta && kitchen.store.recipes.count == 2 && kitchen.copies.isEmpty)
    kitchen.session.dismissImportFailure()

    kitchen.session.importFiles([kitchen.file("Cookbook.pdf", String(repeating: page + "\n", count: 60))])
    await until("the cookbook fails") { kitchen.session.importFailures.first?.error == .tooLong }
    precondition(kitchen.service.writings.count == 4, "a file that is too long never reaches the model")
}

// a model that is let go ends its work with a CancellationError that nobody asked for
func saysWhenTheModelWasLetGo() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let pasta = kitchen.addPasta()
    let writings = { kitchen.service.writings }
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the model starts") { writings().count == 1 }
    writings()[0].finish.resume(throwing: CancellationError())
    await until("an import whose model was let go ends") { kitchen.session.generatingRecipeIDs.isEmpty }
    precondition(kitchen.session.importFailures.map(\.error) == [.modelStopped] && kitchen.session.importFailures[0].fileName == "Stew.pdf")
    precondition(kitchen.session.activeRecipeID == pasta && kitchen.store.recipes.count == 2 && kitchen.copies.isEmpty)
    kitchen.session.dismissImportFailure()

    // the same while the gaps of a whole copy are filled
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the model starts again") { writings().count == 2 }
    writings()[1].finish.resume(returning: reply(missing: "salt has no amount"))
    await until("the gaps are filled") { writings().count == 3 }
    writings()[2].finish.resume(throwing: CancellationError())
    await until("the second import ends") { kitchen.session.importFailures.map(\.error) == [.modelStopped] }
    kitchen.session.dismissImportFailure()

    // stopping an import says nothing
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the third import starts") { writings().count == 4 }
    kitchen.builder.stopGeneration()
    writings()[3].finish.resume(throwing: CancellationError())
    await settle()
    precondition(kitchen.session.importFailures.isEmpty && kitchen.session.activeRecipeID == pasta)

    // neither does deleting its page
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the fourth import starts") { writings().count == 5 }
    kitchen.session.delete(kitchen.open)
    writings()[4].finish.resume(throwing: CancellationError())
    await settle()
    precondition(kitchen.session.importFailures.isEmpty && kitchen.session.generatingRecipeIDs.isEmpty && kitchen.store.recipes.count == 2)

    // an import goes on behind another recipe
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    let id = kitchen.session.activeRecipeID
    await until("the fifth import starts") { writings().count == 6 }
    kitchen.session.open(pasta)
    await settle()
    precondition(kitchen.session.importFailures.isEmpty && kitchen.session.generatingRecipeIDs == [id])
    writings()[5].finish.resume(returning: reply())
    await until("it ends there") { kitchen.store.recipe(for: id)?.title == "Lemon Chicken Stew" }
    precondition(kitchen.session.importFailures.isEmpty && kitchen.session.activeRecipeID == pasta)
}

func triesAgain() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    _ = kitchen.addPasta()
    let half = reply().components(separatedBy: "\nP:")[0] + "\nM: steps"
    kitchen.session.importFiles([kitchen.file("Stew.heic")])
    await until("the model starts") { kitchen.service.writings.count == 1 }
    kitchen.service.writings[0].finish.resume(returning: half)
    await until("the model starts again") { kitchen.service.writings.count == 2 }
    precondition(kitchen.service.writings[1].request.temperature > kitchen.service.writings[0].request.temperature)
    precondition(kitchen.service.writings[1].request.userPrompt.hasPrefix(page))
    kitchen.service.writings[1].finish.resume(returning: reply())
    await until("the import ends") { !kitchen.builder.isBusy }
    precondition(kitchen.open.title == "Lemon Chicken Stew" && kitchen.session.importFailures.isEmpty)

    // a page with no steps says so
    kitchen.session.importFiles([kitchen.file("List.webp")])
    for count in [3, 4] {
        await until("try \(count - 2)") { kitchen.service.writings.count == count }
        kitchen.service.writings[count - 1].finish.resume(returning: half)
    }
    await until("the list fails") { kitchen.session.importFailures.count == 1 }
    precondition(kitchen.session.importFailures[0].error == .noSteps)
}

func takesPhotoTypes() {
    for name in ["heic", "HEIC", "heif", "webp", "png", "jpg", "jfif", "avif"] {
        precondition(RecipeSourceKind(fileExtension: name) == .photo, name)
    }
    for name in ["svg", "docx", "mov", ""] { precondition(RecipeSourceKind(fileExtension: name) == nil, name) }
}

//* a photo with a wrong letter in most words is still the file's own line
func readsMisreadLines() {
    let line = "Brown the chicken in a heavy pot."
    let lines = ["Lemon Chicken Stew", "2 pounds chicken thighs", "Brawn tbe chickcn in a hcavy pat."]
    precondition(RecipeImportCheck(RecipeImportText(lines: lines, isScanned: true)).verdict(on: line).sure != nil)
    precondition(RecipeImportCheck(RecipeImportText(lines: lines, isScanned: true)).verdict(on: "Bake the salmon with butter until golden.").sure == nil)
}

func keepsItsReview() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    _ = kitchen.addPasta()
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    await until("the model starts") { kitchen.service.writings.count == 1 }
    kitchen.service.writings[0].finish.resume(returning: reply(missing: "salt has no amount"))
    await until("the gaps are filled") { kitchen.service.writings.count == 2 }
    kitchen.service.writings[1].finish.resume(returning: "I: 1 teaspoon salt\nP: Season with the salt.")
    await until("the import ends") { !kitchen.builder.isGenerating && kitchen.builder.hasPendingRecipeEdit }
    let id = kitchen.session.activeRecipeID
    let waiting = kitchen.builder.pendingRecipeEdit!.changes.count
    precondition(waiting == 2 && kitchen.open.review?.changes.count == 2, "\(waiting)")
    precondition(!kitchen.body(kitchen.open).contains("salt"), "the saved recipe leaves suggestions out")

    kitchen.relaunch()
    kitchen.session.open(id)
    precondition(kitchen.builder.pendingRecipeEdit?.changes.count == 2 && kitchen.open.review?.changes.count == 2)
    kitchen.builder.acceptPendingRecipeEditChange(kitchen.builder.pendingRecipeEdit!.changes[0].id)
    precondition(kitchen.open.review?.changes.count == 1)
    kitchen.builder.rejectAllPendingRecipeEditChanges()
    precondition(kitchen.open.review == nil && kitchen.body(kitchen.open).contains("salt"))
    kitchen.relaunch()
    kitchen.session.open(id)
    precondition(kitchen.builder.pendingRecipeEdit == nil && kitchen.open.source?.isRead == true)
}

func joinsPhotoPages() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    _ = kitchen.addPasta()
    let lines = page.components(separatedBy: "\n")
    let first = kitchen.file("IMG_9.jpg", lines[0..<7].joined(separator: "\n"))
    let second = kitchen.file("IMG_10.jpg", lines[7...].joined(separator: "\n"))
    let other = kitchen.file("IMG_11.jpg", page.replacingOccurrences(of: "Lemon Chicken Stew", with: "Orange Duck Stew"))
    kitchen.session.importFiles([other, second, first])
    await until("the first recipe starts") { kitchen.service.writings.count == 2 }
    precondition(kitchen.store.recipes.count(where: \.isImporting) == 2 && kitchen.copies.count == 3)
    precondition(kitchen.open.source?.files.map { ($0 as NSString).lastPathComponent } == ["IMG_9.jpg", "IMG_10.jpg"])
    precondition(kitchen.service.writings[0].request.userPrompt == page)
    for writing in kitchen.service.writings { writing.finish.resume(returning: reply()) }
    await until("both end") { kitchen.session.generatingRecipeIDs.isEmpty && !kitchen.store.recipes.contains(where: \.isImporting) }
}

func reportsMissingPages() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let draft = kitchen.open
    let missing = kitchen.desk.appendingPathComponent("Missing.jpg")
    kitchen.session.importFiles([missing])
    precondition(kitchen.session.importFailures.first?.error == .couldNotSave)
    precondition(kitchen.session.importFailures.first?.fileName == "Missing.jpg")
    precondition(kitchen.open == draft && kitchen.copies.isEmpty)
    let next = UUID()
    precondition(kitchen.store.addImport(of: [kitchen.file("First.jpg")], kind: .photo, for: draft.id, framework: .bowls))
    precondition(!kitchen.store.addImport(of: [missing], kind: .photo, for: draft.id, framework: .bowls))
    precondition(kitchen.store.originals(of: kitchen.open).count == 1 && kitchen.copies.count == 1)
    precondition(kitchen.store.addImport(of: [kitchen.file("Next.jpg")], kind: .photo, for: next, framework: .bowls))
    let original = kitchen.store.originals(of: kitchen.store.recipe(for: next)!).first!
    try! FileManager.default.removeItem(at: original)
    precondition(!kitchen.store.joinImport(next, to: draft.id))
    precondition(kitchen.store.recipe(for: next) != nil && kitchen.open.source?.files.count == 1)
}

func takesItsOwnFiles() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let pasta = kitchen.addPasta()
    let copy = kitchen.desk.appendingPathComponent("Pasta.md")
    try! FileManager.default.copyItem(at: kitchen.store.fileURL(for: kitchen.open)!, to: copy)
    let count = kitchen.store.recipes.count
    if geteuid() != 0 {
        let previous = kitchen.open
        try! FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: kitchen.url.path)
        kitchen.session.importFiles([copy])
        precondition(kitchen.session.importFailures.first?.error == .couldNotSave)
        precondition(kitchen.store.recipes.count == count && kitchen.open == previous)
        kitchen.store.upsert(
            sessionID: pasta, title: "Unsaved", framework: .bowls, recipeMarkdown: "# Unsaved", selections: RecipeSelections()
        )
        precondition(kitchen.store.errorMessage != nil && kitchen.open == previous)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kitchen.url.path)
    }
    kitchen.session.importFiles([copy])
    await settle()
    precondition(kitchen.session.importFailures.isEmpty)
    precondition(kitchen.session.activeRecipeID != pasta && kitchen.store.recipes.count == count + 1)
    precondition(kitchen.open.title == "Pasta" && kitchen.open.framework == .sautes && kitchen.builder.recipeMarkdown.contains("Boil the pasta."))
    precondition(kitchen.service.writings.isEmpty && !kitchen.builder.isBusy)
}

func waitsForAModel() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    _ = kitchen.addPasta()
    kitchen.setup.modelAvailability = "No model"
    kitchen.session.importFiles([kitchen.file("Stew.pdf")])
    let id = kitchen.session.activeRecipeID
    await until("the setup opens") { kitchen.builder.asksForModel }
    precondition(kitchen.session.waitingRecipeIDs == [id] && kitchen.service.writings.isEmpty)

    // quitting keeps the file in line
    kitchen.relaunch()
    kitchen.session.open(id)
    precondition(kitchen.session.waitingRecipeIDs == [id])
    kitchen.setup.modelAvailability = nil
    await until("the file is read") { !kitchen.service.writings.isEmpty }
    let last = kitchen.service.writings.last!
    last.finish.resume(returning: reply())
    await until("the import ends") { kitchen.store.recipe(for: id)?.title == "Lemon Chicken Stew" }
}

func translates() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    _ = kitchen.addPasta()
    let before = kitchen.builder.recipeMarkdown
    precondition(kitchen.builder.canTranslateRecipe)
    kitchen.builder.translateRecipe(to: .spanish)
    await until("the translation starts") { kitchen.service.edits.count == 1 }
    precondition(kitchen.service.edits[0].prompt.contains("Spanish") && !kitchen.builder.canTranslateRecipe)
    kitchen.builder.stopGeneration()
    kitchen.service.edits[0].finish.resume(returning: "Tarde")
    await settle()
    precondition(kitchen.builder.recipeMarkdown == before && kitchen.builder.editPromptDraft.isEmpty && !kitchen.builder.isBusy)

    kitchen.builder.translateRecipe(to: .spanish)
    await until("the translation starts again") { kitchen.service.edits.count == 2 }
    kitchen.service.edits[1].finish.resume(returning: "Pasta de casa")
    await until("the translation ends") { !kitchen.builder.isGenerating }
    precondition(kitchen.builder.recipeMarkdown.contains("Pasta de casa") && kitchen.builder.pendingRecipeEdit == nil)
    precondition(kitchen.open.title == "Pasta de casa")
    kitchen.builder.recipeEditUndoManagerForPreview.undo()
    precondition(kitchen.builder.currentRecipe?.title == "Pasta", "one undo takes the translation back")
}

func readsServings() {
    for (line, count) in [("Serves: 6", 6), ("Yield: 4 to 6 servings", 4), ("Makes 8 servings", 8)] {
        let text = RecipeImportText(lines: page.components(separatedBy: "\n").map { $0 == "Serves 6" ? line : $0 })
        let recipe = RecipeImportReply(reply().replacingOccurrences(of: "N: 6 servings\n", with: ""), isComplete: true).recipe!
        precondition(RecipeImportCheck(text).review(recipe).recipe.macros?.servings == count, line)
    }
}

func titlesMatch() async {
    let titles = [
        ("chicken With shallots", "Chicken with Shallots"), ("LEMON CHICKEN STEW", "Lemon Chicken Stew"), ("one-pot mac & cheese", "One-Pot Mac & Cheese"),
        ("Pasta al limone", "Pasta al Limone"), ("BBQ ribs: the best", "BBQ Ribs: The Best"), ("Melt-in-your-mouth beef", "Melt-in-Your-Mouth Beef")
    ]
    for (typed, title) in titles {
        let cased = RecipeTitleCase.title(typed, in: .english)
        precondition(cased == title, cased)
        precondition(RecipeTitleCase.title(title, in: .english) == title, title)
    }
    precondition(RecipeTitleCase.title("Wrapuri cu fondue", in: .romanian) == "Wrapuri cu fondue" && RecipeTitleCase.title("Pui cu orez", in: nil) == "Pui cu orez")

    let kitchen = Kitchen()
    defer { kitchen.close() }
    let steps = "\n\nBy Sam.\n\n## Ingredients\n\n- 1 cup rice\n\n## Steps\n\n1. Rinse the rice with the water until clear.\n2. Boil the rice until soft."
    let head = "<p class=\"framework-label\">BOWLS</p>\n\n<h1 class=\"recipe-title\" style=\"color: \(RecipeFramework.bowls.htmlAccentHex)\">Rice with Peas</h1>"
    for old in ["# Rice With peas", "<p class=\"framework-label\">BOWLS</p>\n\n<h1 class=\"recipe-title\" style=\"color: #123456\">Rice With peas</h1>"] {
        let id = UUID()
        kitchen.store.upsert(sessionID: id, title: "Rice With peas", framework: .bowls, recipeMarkdown: old + steps, selections: RecipeSelections())
        let copy = kitchen.desk.appendingPathComponent("Rice.md")
        try? FileManager.default.removeItem(at: copy)
        try! FileManager.default.copyItem(at: kitchen.store.fileURL(for: kitchen.store.recipe(for: id)!)!, to: copy)
        kitchen.session.importFiles([copy])
        await settle()
        precondition(kitchen.session.activeRecipeID != id && kitchen.open.title == "Rice with Peas")
        let body = kitchen.body(kitchen.open).trimmingCharacters(in: .whitespacesAndNewlines)
        precondition(body == head + steps, body)
    }
    precondition(kitchen.service.writings.isEmpty)
}

readsServings()
reportsMissingPages()
takesPhotoTypes()
readsMisreadLines()
await triesAgain()
await titlesMatch()
await importsBesideAnOpenRecipe()
await stopsAndFails()
await saysWhenTheModelWasLetGo()
await keepsItsReview()
await joinsPhotoPages()
await takesItsOwnFiles()
await waitsForAModel()
await translates()
print("Imports, stops, failures, reviews, photo pages, own files, titles, waiting and translation pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
"$out/test"
