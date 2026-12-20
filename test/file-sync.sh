#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()
    var isBusy = false
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

let files = FileManager.default

func text(_ title: String, step: String = "Cook the rice.", ingredient: String = "1 cup rice") -> String {
    "# \(title)\n\n## Ingredients\n\n- \(ingredient)\n\n## Steps\n\n1. \(step)"
}

@MainActor
final class Library {
    let url = files.temporaryDirectory.appendingPathComponent("file-sync-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.file-sync.\(UUID().uuidString)"
    lazy var defaults = UserDefaults(suiteName: suite)!

    func open(watching: Bool = false) -> RecipeLibraryStore {
        RecipeLibraryStore(libraryURL: url, userDefaults: defaults, watchDirectory: watching)
    }

    var names: [String] {
        ((try? files.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0 != "cache.md" }.sorted()
    }

    func read(_ name: String) -> String { try! String(contentsOf: url.appendingPathComponent(name), encoding: .utf8) }
    func write(_ contents: String, to name: String) {
        try! contents.write(to: url.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    func replace(_ old: String, with new: String, in name: String) {
        let contents = read(name)
        precondition(contents.contains(old), "\(name) has no \(old)")
        write(contents.replacingOccurrences(of: old, with: new), to: name)
    }
    func remove() {
        try? files.removeItem(at: url)
        defaults.removePersistentDomain(forName: suite)
    }
}

extension RecipeLibraryStore {
    @discardableResult
    func add(_ title: String, _ markdown: String? = nil) -> UUID {
        let id = UUID()
        upsert(
            sessionID: id, title: title, framework: .bowls,
            recipeMarkdown: markdown ?? text(title), selections: RecipeSelections()
        )
        precondition(errorMessage == nil, errorMessage ?? "")
        return id
    }
    func body(_ id: UUID) -> String? { recipe(for: id).flatMap(recipeMarkdown) }
}

@MainActor
func settle(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

@MainActor
func caseOnlyRename() {
    let library = Library()
    defer { library.remove() }
    let store = library.open()
    let id = store.add("lemon rice")
    precondition(library.names == ["lemon rice.md"])
    for title in ["Lemon Rice", "LEMON RICE", "lemon rice", "Lemon rice"] {
        store.updateRecipeMarkdown(text(title), for: id)
        precondition(store.errorMessage == nil)
        precondition(library.names == ["\(title).md"], "\(library.names) after renaming to \(title)")
        precondition(library.read("\(title).md").contains("# \(title)"))
        precondition(store.recipe(for: id)?.fileName == "\(title).md")
    }
    // a file whose case no longer matches its title is put right on launch
    try! files.moveItem(at: library.url.appendingPathComponent("Lemon rice.md"), to: library.url.appendingPathComponent("tmp"))
    try! files.moveItem(at: library.url.appendingPathComponent("tmp"), to: library.url.appendingPathComponent("lemon RICE.md"))
    let reopened = library.open()
    precondition(library.names == ["Lemon rice.md"] && reopened.body(id) == text("Lemon rice"))
}

@MainActor
func collidingTitles() {
    precondition(RecipeLibraryFileNaming.fileName(forTitle: "rice", occupiedFileNames: ["Rice.md", "RICE 2.md"]) == "rice 3.md")
    precondition(RecipeLibraryFileNaming.fileName(forTitle: "CRÈME", occupiedFileNames: ["crème.md"]) == "CRÈME 2.md")

    let library = Library()
    defer { library.remove() }
    let store = library.open()
    let upper = store.add("Rice Bowl"), lower = store.add("rice bowl", text("rice bowl", step: "Steam it."))
    let third = store.add("Soup")
    precondition(library.names == ["Rice Bowl.md", "Soup.md", "rice bowl 2.md"], "\(library.names)")

    // renaming onto a taken title keeps both files
    store.updateRecipeMarkdown(text("RICE BOWL", step: "Fry it."), for: third)
    precondition(library.names == ["RICE BOWL 3.md", "Rice Bowl.md", "rice bowl 2.md"], "\(library.names)")

    // a file the store hasn't read yet is never written over
    library.write("someone's notes", to: "Toast.md")
    let toast = store.add("toast")
    precondition(library.read("Toast.md") == "someone's notes" && store.recipe(for: toast)?.fileName == "toast 2.md")

    let reopened = library.open()
    precondition(reopened.body(upper) == text("Rice Bowl"))
    precondition(reopened.body(lower) == text("rice bowl", step: "Steam it."))
    precondition(reopened.body(third) == text("RICE BOWL", step: "Fry it."))
}

@MainActor
func roundTrips() {
    let recipe = SavedRecipe(
        id: UUID(), title: "Rice", framework: .bowls, createdAt: Date(), updatedAt: Date(), fileName: "Rice.md"
    )
    for body in [text("Rice"), text("Rice") + "\n", "\n\n\n" + text("Rice"), "  - indented\n\n\n- gap", "a\r\nb", ""] {
        let first = RecipeMarkdownFrontmatter.document(for: recipe, body: body)
        var document = first
        for _ in 0..<5 {
            document = RecipeMarkdownFrontmatter.document(for: recipe, body: RecipeMarkdownFrontmatter.renderableBody(document))
            precondition(document == first, "a save changed the document")
        }
        precondition(RecipeMarkdownFrontmatter.hasSameBody(document, body))
    }

    let library = Library()
    defer { library.remove() }
    var store = library.open()
    let id = store.add("Rice")
    let length = library.read("Rice.md").count
    for _ in 0..<5 {
        store = library.open()
        precondition(store.body(id) == text("Rice"))
        store.updateSelections(RecipeSelections(), for: id)
        store.updateRecipeMarkdown(store.body(id)!, for: id)
    }
    precondition(library.read("Rice.md").count == length, "the file grew over five launches")

    // a file that already grew loses the extra lines on its next save
    library.replace("\n---\n\n", with: "\n---\n\n\n\n\n\n", in: "Rice.md")
    store = library.open()
    store.updateSelections(RecipeSelections(), for: id)
    precondition(library.read("Rice.md").count == length)

    // reading our own saves back changes nothing, dates included
    let before = store.recipes
    store.syncFromDisk()
    precondition(store.recipes == before && store.externalEditRevisions.isEmpty)
}

@MainActor
func externalEdits() {
    let library = Library()
    defer { library.remove() }
    let store = library.open()
    let id = store.add("Rice"), other = store.add("Soup")

    library.replace("Cook the rice.", with: "Toast the rice.", in: "Rice.md")
    library.replace("1 cup rice", with: "2 cups barley", in: "Rice.md")
    store.syncFromDisk()
    precondition(store.externalEditRevisions == [id: 1], "\(store.externalEditRevisions)")
    precondition(store.body(id) == text("Rice", step: "Toast the rice.", ingredient: "2 cups barley"))
    precondition(store.recipe(for: id)?.ingredientEntries.map(\.name) == ["barley"])
    store.syncFromDisk()
    precondition(store.externalEditRevisions == [id: 1], "one edit counted twice")

    // an edit the folder watcher hasn't reported yet survives a selection save
    library.replace("Cook the rice.", with: "Boil the soup.", in: "Soup.md")
    var selections = RecipeSelections()
    selections.toggle("Garlic", in: .aromatics)
    store.updateSelections(selections, for: other)
    precondition(library.read("Soup.md").contains("Boil the soup.") && library.read("Soup.md").contains("Garlic"))
    precondition(store.externalEditRevisions[other] == 1 && store.body(other)!.contains("Boil the soup."))

    // text typed over an outside edit is saved, and the outside edit becomes its own recipe
    library.replace("Boil the soup.", with: "Chill the soup.", in: "Soup.md")
    store.scheduleMarkdownSave(text("Soup", step: "Typed."), for: other)
    store.syncFromDisk()
    precondition(library.names == ["Rice.md", "Soup 2.md", "Soup.md"], "\(library.names)")
    precondition(library.read("Soup.md").contains("Typed.") && library.read("Soup 2.md").contains("Chill the soup."))
    precondition(store.recipes.count == 3 && Set(store.recipes.map(\.id)).count == 3)

    // a file that lost its frontmatter keeps its identity, and an emptied one turns blank
    library.write(text("Rice", step: "Plain."), to: "Rice.md")
    store.syncFromDisk()
    precondition(store.body(id)?.contains("Plain.") == true)
    library.write("", to: "Rice.md")
    store.syncFromDisk()
    precondition(store.recipe(for: id)?.isBlank == true && store.body(id) == nil)

    // text added to a blank recipe's file shows up
    let blank = UUID()
    store.ensureBlankSession(sessionID: blank, framework: .bowls)
    let name = store.recipe(for: blank)!.fileName
    library.write(library.read(name) + "\n" + text("Filled"), to: name)
    store.syncFromDisk()
    precondition(store.body(blank) == text("Filled") && store.recipe(for: blank)?.title == "Filled")
}

@MainActor
func saveTargets() async {
    let library = Library()
    defer { library.remove() }
    let store = library.open()
    let a = store.add("Rice"), b = store.add("Soup")

    // typing in A and then in B saves both, each to its own file
    store.scheduleMarkdownSave(text("Rice", step: "Typed in A."), for: a, delay: .milliseconds(50))
    precondition(store.body(a)!.contains("Typed in A.") && !library.read("Rice.md").contains("Typed in A."))
    store.scheduleMarkdownSave(text("Soup", step: "Typed in B."), for: b, delay: .milliseconds(50))
    precondition(library.read("Rice.md").contains("Typed in A."), "switching dropped A's text")
    await settle(0.3)
    precondition(library.read("Soup.md").contains("Typed in B.") && !library.read("Soup.md").contains("in A."))
    precondition(library.read("Rice.md").contains("Typed in A.") && !library.read("Rice.md").contains("in B."))

    // the selection save that a switch makes takes the waiting text along
    store.scheduleMarkdownSave(text("Rice", step: "Second."), for: a, delay: .milliseconds(50))
    store.updateSelections(RecipeSelections(), for: a)
    precondition(library.read("Rice.md").contains("Second."))

    // only the last text of a burst is saved
    for word in ["One.", "Two.", "Three."] {
        store.scheduleMarkdownSave(text("Rice", step: word), for: a, delay: .milliseconds(50))
    }
    precondition(library.read("Rice.md").contains("Second."))
    await settle(0.3)
    precondition(library.read("Rice.md").contains("Three."))

    // a new generation, a clear or a delete replaces text still waiting on its save
    store.scheduleMarkdownSave(text("Rice", step: "Late."), for: a, delay: .milliseconds(50))
    store.upsert(
        sessionID: a, title: "Rice", framework: .bowls,
        recipeMarkdown: text("Rice", step: "Generated."), selections: RecipeSelections()
    )
    store.scheduleMarkdownSave(text("Soup", step: "Late."), for: b, delay: .milliseconds(50))
    store.delete(recipe: store.recipe(for: b)!)
    await settle(0.3)
    precondition(library.read("Rice.md").contains("Generated.") && library.names == ["Rice.md"], "\(library.names)")
}

@MainActor
func watching() async {
    let library = Library()
    defer { library.remove() }
    let store = library.open(watching: true)
    let id = store.add("Rice")
    await settle(1.5)

    var reports = 0
    let watcher = RecipeLibraryDirectoryWatcher(libraryURL: library.url) { reports += 1 }
    await settle(0.5)
    reports = 0
    for step in 1...3 {
        store.updateRecipeMarkdown(text("Rice", step: "Own save \(step)."), for: id)
        await settle(0.4)
    }
    await settle(1)
    precondition(reports == 0, "our own saves were reported \(reports) times")

    let editor = Process()
    editor.executableURL = URL(fileURLWithPath: "/usr/bin/sed")
    editor.arguments = ["-i", "", "s/Own save 3/Edited outside/", library.url.appendingPathComponent("Rice.md").path]
    try! editor.run()
    editor.waitUntilExit()
    for _ in 0..<50 where store.externalEditRevisions[id] == nil { await settle(0.1) }
    precondition(reports > 0 && store.externalEditRevisions[id] == 1, "the outside edit was missed")
    precondition(store.body(id)!.contains("Edited outside."))
    withExtendedLifetime(watcher) {}
}

// a file duplicated in Finder becomes its own recipe, and the original keeps its id
@MainActor
func copiedFiles() {
    let library = Library()
    defer { library.remove() }
    let store = library.open()
    let id = store.add("Rice")
    library.write(library.read("Rice.md").replacingOccurrences(of: "Cook the rice.", with: "Copied."), to: "Rice copy.md")
    store.syncFromDisk()
    precondition(store.recipes.count == 2 && Set(store.recipes.map(\.id)).count == 2, "a copy shares its original's id")
    precondition(store.body(id)!.contains("Cook the rice."), "the original took the copy's text")
    let copy = store.recipes.first { $0.id != id }!
    precondition(store.body(copy.id)!.contains("Copied."), "the copy lost its text")

    let reopened = library.open()
    precondition(Set(reopened.recipes.map(\.id)) == [id, copy.id], "the ids changed after a relaunch")
    reopened.delete(recipe: reopened.recipe(for: copy.id)!)
    precondition(reopened.recipes.map(\.id) == [id] && reopened.body(id)!.contains("Cook the rice."))
    precondition(library.names.count == 1, "\(library.names)")
}

@MainActor
func damagedManifest() {
    let library = Library()
    defer { library.remove() }
    let id = library.open().add("Rice")
    library.write("{ not json", to: "manifest.json")
    let store = library.open()
    precondition(store.recipes.map(\.id) == [id] && store.errorMessage == nil, "a damaged manifest hid the recipes")
}

Task { @MainActor in
    copiedFiles()
    damagedManifest()
    caseOnlyRename()
    collidingTitles()
    roundTrips()
    externalEdits()
    await saveTargets()
    await watching()
    print("file sync: case renames, colliding titles, round trips, outside edits, save targets and the watcher pass")
    exit(0)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { fatalError("timed out") }
RunLoop.main.run()
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift \
    Services/RecipeLibraryStore.swift "$out/main.swift" -o "$out/test"
"$out/test"
