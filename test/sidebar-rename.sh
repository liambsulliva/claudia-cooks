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
import SwiftUI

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

// holds every request open until the test finishes it
final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var generations: [CheckedContinuation<GeneratedRecipe, Error>] = []
    var edits: [CheckedContinuation<String, Error>] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        try await withCheckedThrowingContinuation { generations.append($0) }
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let title = try await withCheckedThrowingContinuation { edits.append($0) }
        return RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: title))], to: recipe)
    }
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func settle(_ milliseconds: Int = 80) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

let files = FileManager.default

// text as the app writes it, with the framework label above a styled heading
func page(_ title: String, step: String = "Cook the rice.") -> String {
    "<p class=\"framework-label\">BOWLS</p>\n\n<h1 class=\"recipe-title\" style=\"color: #123456\">\(MarkdownToHTML.escapeHTML(title))</h1>\n\nA quick dinner.\n\n## Ingredients\n\n- 1 cup rice\n\n## Steps\n\n1. \(step)"
}

// a library in a scratch folder with one open blank recipe
final class Kitchen {
    let url = files.temporaryDirectory.appendingPathComponent("sidebar-rename-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.sidebar-rename.\(UUID().uuidString)"
    let store: RecipeLibraryStore
    let service = RecipeGenerationService()
    let blank = UUID()
    let session: RecipeSessionController

    init(watching: Bool = false) {
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: watching)
        session = RecipeSessionController(recipeID: blank, framework: .bowls, libraryStore: store, generationService: service)
    }
    func add(_ title: String, _ markdown: String? = nil) -> UUID {
        let id = UUID()
        store.upsert(sessionID: id, title: title, framework: .bowls, recipeMarkdown: markdown ?? page(title), selections: RecipeSelections())
        precondition(store.errorMessage == nil)
        return id
    }
    func saved(_ id: UUID) -> SavedRecipe { store.recipe(for: id)! }
    func body(_ id: UUID) -> String? { store.recipeMarkdown(for: saved(id)) }
    func file(_ name: String) -> String { try! String(contentsOf: url.appendingPathComponent(name), encoding: .utf8) }
    var names: [String] { try! files.contentsOfDirectory(atPath: url.path).filter { $0 != "cache.md" }.sorted() }
    func reopened() -> RecipeLibraryStore {
        RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
    }
    func close() {
        try? files.removeItem(at: url)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

func titles() {
    func title(_ typed: String) -> String? { SidebarRecipeRename.newTitle(from: typed, replacing: "Rice") }
    precondition(title("") == nil && title("  \n\t ") == nil && title("Rice") == nil && title(" Rice ") == nil)
    precondition(title(" Fried\n rice ") == "Fried rice" && title("rice") == "rice")

    // the menu item is off for a multi-selection and a busy recipe, and on for a row outside the selection
    let a = UUID(), b = UUID(), c = UUID()
    var selection = SidebarRecipeSelection()
    selection.select(a)
    precondition(SidebarRecipeRename.isAllowed(for: a, in: selection, isBusy: false))
    precondition(!SidebarRecipeRename.isAllowed(for: a, in: selection, isBusy: true))
    selection.click(b, .toggle, openID: a, visibleIDs: [a, b, c])
    precondition(!SidebarRecipeRename.isAllowed(for: a, in: selection, isBusy: false))
    precondition(!SidebarRecipeRename.isAllowed(for: b, in: selection, isBusy: false))
    precondition(SidebarRecipeRename.isAllowed(for: c, in: selection, isBusy: false))
}

func headings() {
    func parsed(_ markdown: String) -> String? { RecipeMarkdownRecipeParser.parse(markdown, framework: .bowls)?.title }
    let rest = "\n\n## Ingredients\n\n- 1 cup rice\n\n## Steps\n\n1. Cook."
    for title in ["Fried Rice", "Mac & Cheese", "A < B > C", "<hot> tacos", "1 + 1 *bowl* #2", "\"Best\" (quick)", "Crème brûlée $1 \\0"] {
        for markdown in [page("Rice"), "# Rice" + rest, "# Rice\n\n# Second" + rest, "Notes first" + rest, "<p class=\"framework-label\">BOWLS</p>" + rest] {
            let renamed = SidebarRecipeRename.markdown(markdown, titled: title, framework: .bowls)
            precondition(parsed(renamed) == title, "\(title) read back as \(parsed(renamed) ?? "nothing")")
            precondition(SidebarRecipeRename.markdown(renamed, titled: title, framework: .bowls) == renamed)
            precondition(renamed.hasSuffix(rest) || markdown == page("Rice"))
        }
    }
    precondition(SidebarRecipeRename.markdown(page("Rice"), titled: "Fried Rice", framework: .bowls) == page("Fried Rice"))
    precondition(SidebarRecipeRename.markdown("# Rice\n\njust notes\n\n# More", titled: "Plan", framework: .bowls) == "# Plan\n\njust notes\n\n# More")
}

func renames() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (store, session) = (kitchen.store, kitchen.session)
    let id = kitchen.add("lemon rice")

    // a recipe nobody opened this launch gets a new title, heading and file name
    session.rename(id, to: "  Fried  rice ")
    precondition(kitchen.saved(id).title == "Fried rice" && kitchen.saved(id).fileName == "Fried rice.md")
    precondition(kitchen.names == ["Blank Page.md", "Fried rice.md"] && kitchen.body(id) == page("Fried rice"))
    precondition(session.builder(for: id) == nil)

    // only the case changes
    for title in ["Fried Rice", "FRIED RICE", "fried rice", "Fried Rice"] {
        session.rename(id, to: title)
        precondition(kitchen.names == ["Blank Page.md", "\(title).md"], "\(kitchen.names) after renaming to \(title)")
        precondition(kitchen.file("\(title).md").contains(">\(title)</h1>") && store.errorMessage == nil)
    }

    // a taken title keeps both files, and someone else's file is left alone
    let soup = kitchen.add("Soup", page("Soup", step: "Simmer."))
    try! "notes".write(to: kitchen.url.appendingPathComponent("Stew.md"), atomically: true, encoding: .utf8)
    session.rename(soup, to: "FRIED RICE")
    precondition(kitchen.saved(soup).title == "FRIED RICE" && kitchen.saved(soup).fileName == "FRIED RICE 2.md")
    precondition(kitchen.file("Fried Rice.md").contains("Cook the rice.") && kitchen.file("FRIED RICE 2.md").contains("Simmer."))
    session.rename(soup, to: "stew")
    precondition(kitchen.saved(soup).fileName == "stew 2.md" && kitchen.file("Stew.md") == "notes")

    // empty, blank and unchanged titles write nothing
    let before = (kitchen.saved(id), kitchen.names, kitchen.file("Fried Rice.md"))
    for title in ["", " \n ", "Fried Rice", " Fried Rice "] { session.rename(id, to: title) }
    precondition(kitchen.saved(id) == before.0 && kitchen.names == before.1 && kitchen.file("Fried Rice.md") == before.2)

    // the next launch reads the same titles and text
    let reopened = kitchen.reopened()
    precondition(reopened.recipe(for: id)?.title == "Fried Rice" && reopened.recipe(for: soup)?.title == "stew")
    precondition(reopened.recipe(for: soup).flatMap(reopened.recipeMarkdown) == page("stew", step: "Simmer."))
}

func renamesOpenRecipe() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (store, session) = (kitchen.store, kitchen.session)
    let id = kitchen.add("Rice"), other = kitchen.add("Soup")
    session.open(id)

    // text typed just before the rename is kept, and the paper shows the new heading
    session.updateMarkdown(page("Rice", step: "Steam it."), for: id)
    session.rename(id, to: "Mac & Rice")
    let expected = page("Mac & Rice", step: "Steam it.")
    precondition(session.activeBuilder.recipeMarkdown == expected && session.activeBuilder.currentRecipe?.title == "Mac & Rice")
    precondition(session.paperSheets.first { $0.id == id }?.markdown == expected && kitchen.body(id) == expected)

    // the next save and a selection change both keep it
    session.updateMarkdown(page("Mac & Rice", step: "Fry it."), for: id)
    store.flushPendingMarkdownSave()
    store.updateSelections(RecipeSelections(), for: id)
    precondition(kitchen.saved(id).title == "Mac & Rice" && kitchen.file("Mac & Rice.md").contains("Fry it."))

    // a recipe left behind keeps its builder, which shows the new title when it is opened again
    session.open(other)
    session.rename(id, to: "Pilaf")
    precondition(session.builder(for: id)?.recipeMarkdown == page("Pilaf", step: "Fry it."))
    precondition(session.activeRecipeID == other && session.activeBuilder.recipeMarkdown == page("Soup"))
    session.open(id)
    precondition(session.activeBuilder.recipeMarkdown == page("Pilaf", step: "Fry it.") && kitchen.saved(id).title == "Pilaf")
}

func distinguishesDrafts() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, blank) = (kitchen.session, kitchen.blank)
    precondition(session.listTitle(for: kitchen.saved(blank)) == "Bowls draft")
    session.startRecipe(with: .bowls)
    precondition(session.activeRecipeID == blank)
    session.activeBuilder.promptDraft = "  Quick\n lunch "
    precondition(session.listTitle(for: kitchen.saved(blank)) == "Quick lunch")
    session.startRecipe(with: .bowls)
    let next = session.activeRecipeID
    precondition(next != blank)
    session.activeBuilder.toggle("Chicken", in: .protein)
    precondition(session.listTitle(for: kitchen.saved(next)) == "Chicken")
    precondition(kitchen.saved(next).title == RecipeLibraryStore.blankPageTitle)
    session.open(blank)
    precondition(session.activeBuilder.promptDraft == "  Quick\n lunch ")
    session.rename(blank, to: "Friday dinner")
    precondition(session.listTitle(for: kitchen.saved(blank)) == "Friday dinner")
}

func keepsUnsentPrompts() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, blank) = (kitchen.session, kitchen.blank)
    func relaunched() -> RecipeSessionController {
        RecipeSessionController(recipeID: blank, framework: .bowls, libraryStore: kitchen.reopened(), generationService: kitchen.service)
    }
    session.activeBuilder.promptDraft = "Quick lunch"
    await settle(500)
    precondition(relaunched().activeBuilder.promptDraft == "Quick lunch", "a request that wasn't sent is lost")
    session.rename(blank, to: "Friday")
    session.activeBuilder.promptDraft = "Quick lunch without beans"
    kitchen.store.flushPendingMarkdownSave()
    let next = relaunched()
    precondition(kitchen.reopened().recipe(for: blank)?.title == "Friday" && kitchen.saved(blank).isBlank)
    precondition(next.activeBuilder.promptDraft == "Quick lunch without beans", "a renamed page lost its request")

    session.activeBuilder.promptDraft = ""
    session.startRecipe(with: .sautes)
    precondition(kitchen.saved(blank).selections.customPrompt.isEmpty, "a cleared request came back")

    // a pending save can't bring back a page that was deleted, and reopening the library doesn't either
    let page = session.activeRecipeID
    session.activeBuilder.promptDraft = "Beans"
    session.delete(kitchen.saved(page))
    kitchen.store.flushPendingMarkdownSave()
    precondition(kitchen.store.recipe(for: page) == nil && kitchen.reopened().recipe(for: page) == nil)
}

func renamesBlankRecipe() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, blank) = (kitchen.session, kitchen.blank)
    session.rename(blank, to: "Friday dinner")
    precondition(kitchen.saved(blank).title == "Friday dinner" && kitchen.saved(blank).isBlank)
    precondition(kitchen.names == ["Friday dinner.md"] && kitchen.body(blank) == nil && session.activeBuilder.recipeMarkdown.isEmpty)
    let reopened = kitchen.reopened()
    precondition(reopened.recipe(for: blank)?.title == "Friday dinner" && reopened.recipe(for: blank)?.isBlank == true)

    // a named page is in use, so a new recipe gets its own
    session.startRecipe(with: .bowls)
    precondition(session.activeRecipeID != blank && kitchen.names == ["Blank Page.md", "Friday dinner.md"])
}

func keepsOtherAppsText() {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let id = kitchen.add("Rice")
    kitchen.session.open(id)
    let edited = kitchen.file("Rice.md").replacingOccurrences(of: "Cook the rice.", with: "Bake it.")
    try! edited.write(to: kitchen.url.appendingPathComponent("Rice.md"), atomically: true, encoding: .utf8)
    kitchen.session.rename(id, to: "Baked rice")
    precondition(kitchen.file("Baked rice.md").contains("Bake it.") && kitchen.names == ["Baked rice.md", "Blank Page.md"])
    precondition(kitchen.session.activeBuilder.recipeMarkdown == page("Baked rice", step: "Bake it."))

    // a folder that can't be written leaves the title, the text and the file as they were
    try! files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: kitchen.url.path)
    kitchen.session.rename(id, to: "Lost")
    try! files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: kitchen.url.path)
    precondition(kitchen.store.errorMessage != nil && kitchen.saved(id).title == "Baked rice")
    precondition(kitchen.session.activeBuilder.recipeMarkdown == page("Baked rice", step: "Bake it."))
    precondition(kitchen.names == ["Baked rice.md", "Blank Page.md"])
}

func waitsForPrompts() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let (session, service, blank) = (kitchen.session, kitchen.service, kitchen.blank)

    // a generation writes its own title when it finishes, so the recipe keeps its name until then
    session.activeBuilder.submitRecipePrompt("rice dinner")
    await until("the recipe starts") { service.generations.count == 1 && session.isBusy(blank) }
    session.rename(blank, to: "Too early")
    precondition(kitchen.saved(blank).title == "Blank Page")
    var recipe = GeneratedRecipe(title: "Rice", summary: "Quick.", macros: nil, ingredients: [], steps: ["Cook."], tips: [])
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 cup", name: "rice")])
    service.generations[0].resume(returning: recipe)
    await until("the recipe finishes") { !session.isBusy(blank) }
    session.rename(blank, to: "Weeknight rice")
    precondition(kitchen.saved(blank).title == "Weeknight rice")

    // an edit and its review compare against the text they started from
    precondition(session.activeBuilder.submitRecipeEditPrompt("shorter title"))
    await until("the edit starts") { service.edits.count == 1 }
    session.rename(blank, to: "Too early")
    service.edits[0].resume(returning: "Short rice")
    await until("the review opens") { session.activeBuilder.hasPendingRecipeEdit }
    session.rename(blank, to: "Too early")
    precondition(session.isBusy(blank) && kitchen.saved(blank).title == "Weeknight rice")
}

func ignoresItsOwnSave() async {
    let kitchen = Kitchen(watching: true)
    defer { kitchen.close() }
    let id = kitchen.add("Rice")
    kitchen.session.open(id)
    await settle(900)
    let revisions = kitchen.store.externalEditRevisions
    for title in ["rice", "Pilaf"] {
        kitchen.session.rename(id, to: title)
        let saved = kitchen.store.recipes
        // the watcher skips this process, so the sync it would start runs here too
        kitchen.store.syncFromDisk()
        await settle(900)
        precondition(kitchen.store.recipes == saved, "the rename was read back as a change")
        precondition(kitchen.store.externalEditRevisions == revisions)
        precondition(kitchen.session.activeBuilder.recipeMarkdown == page(title))
    }
}

// MARK: - The sidebar itself, offscreen and without taking the Mac's focus

final class TestApp: NSApplication {
    static var window: NSWindow?
    static var event: NSEvent?
    override var keyWindow: NSWindow? { Self.window }
    override var currentEvent: NSEvent? { Self.event ?? super.currentEvent }
}
final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
    var delivered = false
    override func sendEvent(_ event: NSEvent) {
        delivered = true
        super.sendEvent(event)
    }
}

struct Sidebar: View {
    let kitchen: Kitchen
    var body: some View {
        FileSystemSection(
            recipes: kitchen.store.recipes, selectedRecipeID: kitchen.session.activeRecipeID,
            generatingRecipeIDs: kitchen.session.generatingRecipeIDs, accentColor: .orange,
            activeModelDisplayName: "fake", isModelReady: true,
            recipeMarkdown: kitchen.session.markdown, isBlank: kitchen.session.isBlankSheet,
            fileURL: kitchen.store.fileURL, libraryFolderURL: kitchen.url,
            onSelectRecipe: { kitchen.session.open($0.id) }, onMoveRecipe: kitchen.store.moveRecipe,
            isBusy: kitchen.session.isBusy, onRenameRecipe: kitchen.session.rename,
            onPasteRecipe: { _, _ in }, onDeleteRecipes: { _ in }, onAddMore: {}, onOpenModelSetup: {}
        )
        .frame(width: 260, height: 420)
    }
}

func sidebar() async {
    let app = TestApp.shared
    app.setActivationPolicy(.accessory)
    ClickAwayFocus.install()
    let kitchen = Kitchen()
    defer { kitchen.close() }
    let added = (1...14).map { kitchen.add("Dish \($0)") }
    let order = kitchen.store.recipes.map(\.id)
    let top = order[0], second = order[1]

    let hosting = NSHostingView(rootView: Sidebar(kitchen: kitchen))
    let window = TestWindow(
        contentRect: CGRect(x: -3000, y: 0, width: 260, height: 420), styleMask: [.borderless], backing: .buffered, defer: false
    )
    window.contentView = hosting
    TestApp.window = window
    window.orderFrontRegardless()
    await settle(400)
    precondition(added.count == 14)

    func fields(in view: NSView) -> [NSTextField] {
        (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields)
    }
    func field() -> NSTextField? { fields(in: hosting).first { $0.isEditable && ($0.placeholderAttributedString?.string ?? $0.placeholderString)?.hasPrefix("Search") != true } }
    func send(_ event: NSEvent) {
        TestApp.event = event
        window.delivered = false
        let isClick = event.type == .leftMouseDown || event.type == .leftMouseUp
        // the app runs its event monitors, and passes nothing on while it is in the background
        app.sendEvent(event)
        if !window.delivered, isClick || window.firstResponder is NSTextView {
            window.sendEvent(event)
        }
        TestApp.event = nil
    }
    // rows are 53 points tall under an 84 point top bar, with the title in the lower half
    func point(_ row: Int, onTitle: Bool = true) -> CGPoint {
        let frame = rowFrame(row)
        return CGPoint(x: frame.minX + (onTitle ? 62 : 20), y: frame.minY + 17)
    }
    func rowElement(_ row: Int) -> NSObject {
        let title = kitchen.store.recipes[row].title
        func find(_ node: NSObject) -> NSObject? {
            func read(_ name: String) -> Any? {
                node.responds(to: NSSelectorFromString(name)) ? node.perform(NSSelectorFromString(name))?.takeUnretainedValue() : nil
            }
            if (read("accessibilityLabel") as? String)?.hasPrefix("\(title), ") == true { return node }
            return (read("accessibilityChildren") as? [NSObject] ?? []).lazy.compactMap(find).first
        }
        guard let node = find(hosting) else { preconditionFailure("no row for \(title)") }
        return node
    }
    func rowFrame(_ row: Int) -> CGRect {
        let node = rowElement(row)
        typealias Frame = @convention(c) (NSObject, Selector) -> CGRect
        let selector = NSSelectorFromString("accessibilityFrame")
        return window.convertFromScreen(unsafeBitCast(node.method(for: selector), to: Frame.self)(node, selector))
    }
    func click(_ location: CGPoint, count: Int = 1, _ modifiers: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            send(NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1
            )!)
            await settle(20)
        }
    }
    func doubleClick(_ location: CGPoint, _ modifiers: NSEvent.ModifierFlags = []) async {
        await click(location, modifiers)
        await click(location, count: 2, modifiers)
        await settle()
    }
    func click(_ location: CGPoint, _ modifiers: NSEvent.ModifierFlags) async { await click(location, count: 1, modifiers) }
    func key(_ characters: String, _ code: UInt16) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            send(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code
            )!)
        }
        await settle()
    }
    func type(_ text: String) async {
        (window.firstResponder as! NSTextView).insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await settle(30)
    }
    // the row context menu, as a right-click builds it
    func menuItem(_ name: String, _ row: Int) -> NSMenuItem? {
        let event = NSEvent.mouseEvent(
            with: .rightMouseDown, location: point(row), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
        let menu = hosting.menu(for: event)
        menu?.update()
        return menu?.items.first { $0.title == name }
    }
    func title(_ id: UUID) -> String { kitchen.saved(id).title }
    func openID() -> UUID { kitchen.session.activeRecipeID }

    app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    await settle()

    // one click opens a recipe at once, and two on its picture or with a modifier start no rename
    await click(point(1))
    precondition(openID() == second && field() == nil, "a click did not open the second recipe")
    await doubleClick(point(0, onTitle: false))
    precondition(openID() == top && field() == nil, "the picture started a rename")
    await doubleClick(point(0), .command)
    precondition(field() == nil, "a command-click started a rename")
    // two quick clicks on different rows are two clicks
    await click(point(0))
    await click(point(1), count: 2)
    await settle()
    precondition(openID() == second && field() == nil, "a second click on another row started a rename")

    // a double-click edits the title with all of it selected
    await doubleClick(point(0))
    await until("the field opens") { field()?.currentEditor() != nil }
    precondition(openID() == top && field()!.stringValue == title(top))
    precondition(field()!.currentEditor()!.selectedRange == NSRange(location: 0, length: title(top).count), "the title is not selected")

    // the field keeps the arrow and delete keys, and a click inside it
    await key("\u{F701}", 125)
    precondition(openID() == top && field() != nil, "the down arrow left the field")
    let windows = app.windows.count
    let length = title(top).count
    field()!.currentEditor()!.selectedRange = NSRange(location: length, length: 0)
    await key("\u{7F}", 51)
    precondition(field()!.stringValue.count == length - 1, "delete did not reach the field")
    precondition(window.attachedSheet == nil && app.windows.count == windows && kitchen.store.recipe(for: top) != nil, "delete asked to delete the recipe")
    let inside = field()!.convert(CGPoint(x: 20, y: field()!.bounds.midY), to: nil)
    await click(inside)
    precondition(field()?.currentEditor() != nil, "a click inside the field closed it")

    // return saves, and the arrow keys work again
    field()!.currentEditor()!.selectAll(nil)
    await type("Noodles")
    await key("\r", 36)
    await until("return saves") { title(top) == "Noodles" && field() == nil }
    precondition(kitchen.names.contains("Noodles.md") && kitchen.session.activeBuilder.recipeMarkdown == page("Noodles"))
    await key("\u{F701}", 125)
    precondition(openID() == second, "the down arrow did not move on")

    // escape keeps the old title, and so does an empty one
    let old = title(second)
    await doubleClick(point(1))
    await until("the field opens again") { field()?.currentEditor() != nil }
    await type("Discarded")
    await key("\u{1B}", 53)
    precondition(title(second) == old && field() == nil, "escape saved or left the field open")
    await doubleClick(point(1))
    await until("the field opens a third time") { field()?.currentEditor() != nil }
    await type("   ")
    await key("\r", 36)
    precondition(title(second) == old && field() == nil)

    // clicking another row saves and opens that row, and an empty title goes back
    await doubleClick(point(1))
    await until("the field opens a fourth time") { field()?.currentEditor() != nil }
    await type("Dumplings")
    await click(point(2))
    await settle()
    precondition(title(second) == "Dumplings" && field() == nil && openID() == order[2])
    await doubleClick(point(1))
    await until("the field opens a fifth time") { field()?.currentEditor() != nil }
    await type(" ")
    await click(point(2))
    await settle()
    precondition(title(second) == "Dumplings" && field() == nil)

    // the menu renames a row without opening it, and is off for every row of a multi-selection
    let rename = menuItem("Rename", 0)!
    precondition(rename.isEnabled && rename.image != nil && openID() == order[2])
    rename.menu!.performActionForItem(at: rename.menu!.index(of: rename))
    await until("the menu opens the field") { field()?.currentEditor() != nil }
    await type("Menu noodles")
    await key("\r", 36)
    precondition(title(top) == "Menu noodles" && openID() == order[2])
    await click(point(1), .command)
    await settle()
    precondition(menuItem("Rename", 1)?.isEnabled == false && menuItem("Rename", 2)?.isEnabled == false)
    precondition(menuItem("Copy Recipe", 1)?.isEnabled == false && menuItem("Rename", 0)?.isEnabled == true)

    // a row further down stays under the pointer between the two clicks
    await click(point(1))
    await settle(300)
    let low = point(4)
    await click(low)
    await settle(300)
    precondition(openID() == order[4] && point(4) == low, "the clicked row moved away")
    await doubleClick(low)
    await until("the lower field opens") { field()?.stringValue == title(order[4]) }
    await key("\u{1B}", 53)

    // a recipe with a prompt running on it can't be renamed
    await click(point(0))
    await settle()
    precondition(kitchen.session.activeBuilder.submitRecipeEditPrompt("shorter"))
    await until("the edit starts") { kitchen.service.edits.count == 1 }
    await settle()
    precondition(menuItem("Rename", 0)?.isEnabled == false)
    await doubleClick(point(0))
    precondition(field() == nil, "a busy recipe opened the field")

    window.orderOut(nil)
}

_ = TestApp.shared
// a test that hangs fails instead of holding the Mac
DispatchQueue.global().asyncAfter(deadline: .now() + 90) { fatalError("the test ran out of time") }
titles()
headings()
renames()
renamesOpenRecipe()
distinguishesDrafts()
await keepsUnsentPrompts()
renamesBlankRecipe()
keepsOtherAppsText()
await waitsForPrompts()
await ignoresItsOwnSave()
await sidebar()
print("Renames keep titles, headings, files and open recipes in step, and the sidebar field saves and cancels")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Utilities/HorizontalArrowKeyMonitor.swift Utilities/CommandKeyHold.swift Utilities/ClickAwayFocus.swift Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Views/IngredientCategory+Style.swift Utilities/ThemeStore.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    Views/FileSystemSection.swift Views/DonationButton.swift Views/SolarIcon.swift Views/BlankPageView.swift Views/GhostButtonStyle.swift \
    Views/ClickablePointer.swift Views/RecipeFramework+Style.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
"$out/test"
