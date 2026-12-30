#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI
import UniformTypeIdentifiers

actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()
    var isBusy = false
}

enum RecipeGenerationService {
    static func summarizePreferenceCache(_ cacheText: String) async throws -> String { cacheText }
}

struct Item: Identifiable, Equatable {
    let id: UUID
    let label: String
}

let a = UUID(), b = UUID(), c = UUID(), d = UUID(), missing = UUID()
let ids = [a, b, c, d]
let items = [
    Item(id: a, label: "A"),
    Item(id: b, label: "B"),
    Item(id: c, label: "C"),
    Item(id: d, label: "D")
]

func labels(_ list: [Item]) -> [String] { list.map(\.label) }

func applyDrag(_ dragged: UUID, to hovered: UUID, edge: SidebarRecipeReorder.Edge, isFiltering: Bool = false) -> [String]? {
    guard let target = SidebarRecipeReorder.targetRecipeID(
        moving: dragged,
        toHovered: hovered,
        edge: edge,
        in: ids,
        isFiltering: isFiltering
    ) else {
        return nil
    }
    return labels(SidebarRecipeReorder.moved(items, id: dragged, to: target))
}

// pointer position splits a row into top (.before) and bottom (.after) halves
precondition(SidebarRecipeReorder.edge(forLocationY: 0, rowHeight: 50) == .before)
precondition(SidebarRecipeReorder.edge(forLocationY: 24.9, rowHeight: 50) == .before)
precondition(SidebarRecipeReorder.edge(forLocationY: 25, rowHeight: 50) == .after)
precondition(SidebarRecipeReorder.edge(forLocationY: 50, rowHeight: 50) == .after)
precondition(SidebarRecipeReorder.edge(forLocationY: 10, rowHeight: 0) == .before)

// dragging down lands at the exact gap shown by the drop indicator
precondition(applyDrag(a, to: b, edge: .after) == ["B", "A", "C", "D"])
precondition(applyDrag(a, to: c, edge: .before) == ["B", "A", "C", "D"])
precondition(applyDrag(a, to: c, edge: .after) == ["B", "C", "A", "D"])
precondition(applyDrag(a, to: d, edge: .before) == ["B", "C", "A", "D"])
precondition(applyDrag(a, to: d, edge: .after) == ["B", "C", "D", "A"])
precondition(applyDrag(b, to: d, edge: .after) == ["A", "C", "D", "B"])

// dragging up lands at the exact gap shown by the drop indicator
precondition(applyDrag(d, to: a, edge: .before) == ["D", "A", "B", "C"])
precondition(applyDrag(d, to: a, edge: .after) == ["A", "D", "B", "C"])
precondition(applyDrag(d, to: b, edge: .before) == ["A", "D", "B", "C"])
precondition(applyDrag(d, to: b, edge: .after) == ["A", "B", "D", "C"])
precondition(applyDrag(d, to: c, edge: .before) == ["A", "B", "D", "C"])
precondition(applyDrag(c, to: a, edge: .before) == ["C", "A", "B", "D"])

// no-op drops (self or adjacent edge that keeps the same order) produce nil target and no indicator
for edge in [SidebarRecipeReorder.Edge.before, .after] {
    precondition(applyDrag(a, to: a, edge: edge) == nil)
    precondition(SidebarRecipeReorder.dropPlacement(moving: a, toHovered: a, edge: edge, in: ids) == nil)
}
precondition(applyDrag(a, to: b, edge: .before) == nil)
precondition(SidebarRecipeReorder.dropPlacement(moving: a, toHovered: b, edge: .before, in: ids) == nil)
precondition(applyDrag(b, to: a, edge: .after) == nil)
precondition(applyDrag(b, to: c, edge: .before) == nil)
precondition(applyDrag(d, to: c, edge: .after) == nil)
precondition(SidebarRecipeReorder.dropPlacement(moving: d, toHovered: c, edge: .after, in: ids) == nil)

// valid drops return the hovered row and edge for the indicator
precondition(
    SidebarRecipeReorder.dropPlacement(moving: a, toHovered: c, edge: .before, in: ids)
        == SidebarRecipeReorder.DropPlacement(recipeID: c, edge: .before)
)
precondition(
    SidebarRecipeReorder.dropPlacement(moving: a, toHovered: d, edge: .after, in: ids)
        == SidebarRecipeReorder.DropPlacement(recipeID: d, edge: .after)
)

// drag reorder is disabled while a search filter is active
precondition(applyDrag(a, to: d, edge: .after, isFiltering: true) == nil)
precondition(SidebarRecipeReorder.dropPlacement(moving: a, toHovered: d, edge: .after, in: ids, isFiltering: true) == nil)
precondition(applyDrag(d, to: a, edge: .before, isFiltering: true) == nil)

// unknown ids and short lists stay unchanged
precondition(applyDrag(missing, to: a, edge: .before) == nil)
precondition(applyDrag(a, to: missing, edge: .after) == nil)
precondition(SidebarRecipeReorder.targetRecipeID(moving: a, toHovered: a, edge: .after, in: [a]) == nil)
precondition(SidebarRecipeReorder.targetRecipeID(moving: a, toHovered: b, edge: .before, in: []) == nil)
precondition(labels(SidebarRecipeReorder.moved(items, id: a, to: a)) == ["A", "B", "C", "D"])
precondition(labels(SidebarRecipeReorder.moved(items, id: missing, to: b)) == ["A", "B", "C", "D"])
precondition(labels(SidebarRecipeReorder.moved(items, id: a, to: missing)) == ["A", "B", "C", "D"])

// Move Up and Move Down step targets respect list bounds
precondition(SidebarRecipeReorder.stepTarget(for: a, offset: -1, in: ids) == nil)
precondition(SidebarRecipeReorder.stepTarget(for: a, offset: 1, in: ids) == b)
precondition(SidebarRecipeReorder.stepTarget(for: c, offset: -1, in: ids) == b)
precondition(SidebarRecipeReorder.stepTarget(for: c, offset: 1, in: ids) == d)
precondition(SidebarRecipeReorder.stepTarget(for: d, offset: 1, in: ids) == nil)
precondition(SidebarRecipeReorder.stepTarget(for: b, offset: 0, in: ids) == nil)
precondition(SidebarRecipeReorder.stepTarget(for: missing, offset: 1, in: ids) == nil)

// saved order puts newly created recipes first by date, then preserves manual order and ignores stale or duplicate ids
let t1 = Date(timeIntervalSince1970: 100)
let t2 = Date(timeIntervalSince1970: 200)
let t3 = Date(timeIntervalSince1970: 300)
let t4 = Date(timeIntervalSince1970: 400)
func saved(_ id: UUID, title: String, createdAt: Date) -> SavedRecipe {
    SavedRecipe(
        id: id,
        title: title,
        framework: .bowls,
        createdAt: createdAt,
        updatedAt: createdAt,
        fileName: "\(title.lowercased()).md",
        isBlank: false,
        selections: StoredRecipeSelections()
    )
}
let ordered = SidebarRecipeReorder.ordered(
    [
        saved(a, title: "A", createdAt: t1),
        saved(b, title: "B", createdAt: t2),
        saved(c, title: "C", createdAt: t3),
        saved(d, title: "D", createdAt: t4)
    ],
    savedOrder: [missing.uuidString, b.uuidString, a.uuidString, b.uuidString]
)
precondition(ordered.map(\.id) == [d, c, b, a], "new recipes should sort newest first ahead of saved order")

// live RecipeLibraryStore persists reorders and deletions across reloads
MainActor.assumeIsolated {
    let suiteName = "com.claudia-cooks.test.sidebar-reorder.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let tempLibrary = FileManager.default.temporaryDirectory.appendingPathComponent("sidebar-reorder-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempLibrary) }

    let store = RecipeLibraryStore(libraryURL: tempLibrary, userDefaults: defaults, watchDirectory: false)
    let r1 = UUID(), r2 = UUID(), r3 = UUID(), r4 = UUID()
    for (id, title) in [(r1, "First Bowl"), (r2, "Second Bowl"), (r3, "Third Bowl"), (r4, "Fourth Bowl")] {
        store.upsert(
            sessionID: id,
            title: title,
            framework: .bowls,
            recipeMarkdown: "# \(title)\n\n## Ingredients\n- 1 cup rice\n\n## Steps\n1. Cook rice.\n",
            selections: RecipeSelections()
        )
        Thread.sleep(forTimeInterval: 0.01)
    }
    precondition(store.recipes.map(\.id) == [r4, r3, r2, r1])

    // drag top item (r4) to bottom of r2 -> [r3, r2, r4, r1]
    let downTarget = SidebarRecipeReorder.targetRecipeID(
        moving: r4,
        toHovered: r2,
        edge: .after,
        in: store.recipes.map(\.id)
    )!
    store.moveRecipe(r4, to: downTarget)
    precondition(store.recipes.map(\.id) == [r3, r2, r4, r1])

    // drag bottom item (r1) before top item (r3) -> [r1, r3, r2, r4]
    let upTarget = SidebarRecipeReorder.targetRecipeID(
        moving: r1,
        toHovered: r3,
        edge: .before,
        in: store.recipes.map(\.id)
    )!
    store.moveRecipe(r1, to: upTarget)
    precondition(store.recipes.map(\.id) == [r1, r3, r2, r4])

    let reloaded = RecipeLibraryStore(libraryURL: tempLibrary, userDefaults: defaults, watchDirectory: false)
    precondition(reloaded.recipes.map(\.id) == [r1, r3, r2, r4], "reloaded library must keep the reordered sequence")

    // deleting a recipe keeps the remaining manual order intact on reload
    reloaded.delete(recipe: reloaded.recipe(for: r3)!)
    precondition(reloaded.recipes.map(\.id) == [r1, r2, r4])
    let afterDelete = RecipeLibraryStore(libraryURL: tempLibrary, userDefaults: defaults, watchDirectory: false)
    precondition(afterDelete.recipes.map(\.id) == [r1, r2, r4])
}

// MARK: - The sidebar itself, offscreen, with the drag's items caught before AppKit starts a session

func settle(_ milliseconds: Int = 150) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

final class TestApp: NSApplication {
    static var window: NSWindow?
    static var event: NSEvent?
    override var keyWindow: NSWindow? { Self.window }
    override var currentEvent: NSEvent? { Self.event ?? super.currentEvent }
}
final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}

enum CaughtDrag {
    static var item: NSPasteboardItem?
    static var source: NSDraggingSource?
    static let session = NSDraggingSession()
}
extension NSView {
    @objc func catchDrag(_ items: [NSDraggingItem], gesture: NSObject, source: NSDraggingSource) -> NSDraggingSession? {
        precondition(items.count == 1)
        CaughtDrag.item = items[0].item as? NSPasteboardItem
        CaughtDrag.source = source
        return nil
    }
}

// the test Mac has no pasteboard server, so this answers the questions SwiftUI asks with the same UTType rules
final class DragPasteboard: NSPasteboard {
    static var item = NSPasteboardItem()
    static func holding(_ item: NSPasteboardItem) -> NSPasteboard {
        Self.item = item
        return class_createInstance(DragPasteboard.self, 0) as! NSPasteboard
    }
    override var name: NSPasteboard.Name { .drag }
    override var changeCount: Int { 1 }
    override var types: [NSPasteboard.PasteboardType]? { Self.item.types }
    override var pasteboardItems: [NSPasteboardItem]? { [Self.item] }
    override func data(forType type: NSPasteboard.PasteboardType) -> Data? { Self.item.data(forType: type) }
    override func canReadItem(withDataConformingToTypes wanted: [String]) -> Bool {
        Self.item.types.contains { held in
            wanted.contains { name in
                held.rawValue == name || UTType(held.rawValue).flatMap { type in UTType(name).map(type.conforms) } == true
            }
        }
    }
    override func canReadObject(forClasses classes: [AnyClass], options: [NSPasteboard.ReadingOptionKey: Any]?) -> Bool { false }
    override func readObjects(forClasses classes: [AnyClass], options: [NSPasteboard.ReadingOptionKey: Any]?) -> [Any]? { nil }
}

final class DragInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingDestinationWindow: NSWindow?
    var draggingLocation: NSPoint
    init(_ item: NSPasteboardItem, in window: NSWindow, at location: CGPoint) {
        draggingPasteboard = DragPasteboard.holding(item)
        draggingDestinationWindow = window
        draggingLocation = location
    }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic, .link] }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

// a 260 by 420 window that starts drags, hovers them and drops them
final class Stage {
    let window = TestWindow(
        contentRect: CGRect(x: -3000, y: 0, width: 260, height: 420), styleMask: [.borderless], backing: .buffered, defer: false
    )
    let hosting: NSView
    var hovered: NSView?
    var info: DragInfo?

    init(_ view: some View) {
        hosting = NSHostingView(rootView: view.frame(width: 260, height: 420))
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        TestApp.window = window
        window.orderFrontRegardless()
    }
    // points are measured from the top left, as the view lays them out
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, count: Int = 1, _ modifiers: NSEvent.ModifierFlags = []) async {
        let event = NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: 420 - y), modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1
        )!
        TestApp.event = event
        window.sendEvent(event)
        TestApp.event = nil
        await settle(20)
    }
    func click(_ x: CGFloat, _ y: CGFloat, count: Int = 1, _ modifiers: NSEvent.ModifierFlags = []) async {
        await mouse(.leftMouseDown, x, y, count: count, modifiers)
        await mouse(.leftMouseUp, x, y, count: count, modifiers)
    }
    //* presses and pulls from a point, and returns what the view hands to AppKit
    func pull(_ x: CGFloat, _ y: CGFloat) async -> NSPasteboardItem? {
        CaughtDrag.item = nil
        await mouse(.leftMouseDown, x, y)
        for step in 1...6 { await mouse(.leftMouseDragged, x, y + CGFloat(step * 3)) }
        // SwiftUI's own item fills itself in lazily, so the pasteboard gets a plain copy
        return CaughtDrag.item.map { item in
            let copy = NSPasteboardItem()
            for type in item.types { copy.setData(item.data(forType: type) ?? Data(), forType: type) }
            return copy
        }
    }
    func targets(in view: NSView) -> [NSView] {
        (view.registeredDraggedTypes.isEmpty ? [] : [view]) + view.subviews.flatMap(targets)
    }
    func hover(_ item: NSPasteboardItem, _ x: CGFloat, _ y: CGFloat) async -> NSDragOperation {
        let info = DragInfo(item, in: window, at: CGPoint(x: x, y: 420 - y))
        self.info = info
        let target = targets(in: hosting).last { $0.convert($0.bounds, to: nil).contains(info.draggingLocation) }
        if target !== hovered {
            hovered?.draggingExited(info)
            hovered = target
            _ = target?.draggingEntered(info)
        }
        let operation = target?.draggingUpdated(info) ?? []
        await settle()
        return operation
    }
    func drop(_ item: NSPasteboardItem, _ x: CGFloat, _ y: CGFloat) async -> Bool {
        guard await hover(item, x, y) != [], let target = hovered, let info else { return false }
        let dropped = target.prepareForDragOperation(info) && target.performDragOperation(info)
        target.concludeDragOperation(info)
        hovered = nil
        return dropped
    }
    func end() async {
        hovered?.draggingExited(info)
        hovered = nil
        CaughtDrag.source?.draggingSession?(CaughtDrag.session, endedAt: .zero, operation: [])
        CaughtDrag.source = nil
        await mouse(.leftMouseUp, 0, 0)
        await settle()
    }
    //* the distances from the top where a magenta drop line crosses the middle of the list
    func lines() -> [CGFloat] {
        let image = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)!
        hosting.cacheDisplay(in: hosting.bounds, to: image)
        let scale = CGFloat(image.pixelsHigh) / 420
        let rows = (Int(77 * scale)..<image.pixelsHigh).filter { y in
            guard let color = image.colorAt(x: Int(130 * scale), y: y)?.usingColorSpace(.sRGB) else { return false }
            return color.redComponent > 0.8 && color.blueComponent > 0.8 && color.greenComponent < 0.4
        }
        return rows.filter { !rows.contains($0 - 1) }.map { (CGFloat($0) / scale).rounded() }
    }
    func close() {
        TestApp.window = nil
        window.orderOut(nil)
    }
}

struct DropLog: DropDelegate {
    static var calls: [String] = []
    func validateDrop(info: DropInfo) -> Bool { Self.calls.append("validate"); return true }
    func dropEntered(info: DropInfo) { Self.calls.append("enter") }
    func performDrop(info: DropInfo) -> Bool { Self.calls.append("perform"); return true }
}
struct TypePair: View {
    let provider: () -> NSItemProvider
    let accepted: [String]
    var body: some View {
        VStack(spacing: 0) {
            Color.gray.onDrag(provider)
            Color.white.onDrop(of: accepted, delegate: DropLog())
        }
    }
}

// the type this sidebar used to register is declared nowhere, so SwiftUI never asks the delegate about it
func dropTypes() async {
    let undeclared = "com.claudia-cooks.recipe-id"
    precondition(UTType(undeclared) == nil)
    for (type, visibility) in [(undeclared, NSItemProviderRepresentationVisibility.ownProcess), (undeclared, .all), (UTType.utf8PlainText.identifier, .ownProcess)] {
        DropLog.calls = []
        let stage = Stage(TypePair(provider: {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: visibility) { $0(Data("id".utf8), nil); return nil }
            return provider
        }, accepted: [type]))
        await settle(300)
        let item = await stage.pull(130, 100)!
        precondition(item.types.map(\.rawValue) == [type])
        let dropped = await stage.drop(item, 130, 300)
        let works = type != undeclared
        precondition(dropped == works, "\(type) dropped: \(dropped)")
        precondition(works ? DropLog.calls.first == "validate" && DropLog.calls.suffix(1) == ["perform"] : DropLog.calls.isEmpty, "\(type): \(DropLog.calls)")
        await stage.end()
        stage.close()
    }
}

final class Kitchen {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sidebar-drag-\(UUID().uuidString)")
    let suite = "com.claudia-cooks.test.sidebar-drag.\(UUID().uuidString)"
    let store: RecipeLibraryStore
    let open: Open

    @Observable final class Open {
        var id = UUID()
        var hasNoFiles = false
    }

    // rows run Page, D, C, B, A from the top
    init() {
        store = RecipeLibraryStore(libraryURL: url, userDefaults: UserDefaults(suiteName: suite)!, watchDirectory: false)
        open = Open()
        for title in ["A rice bowl", "B rice bowl", "C rice bowl", "D rice bowl"] {
            store.upsert(
                sessionID: UUID(), title: title, framework: .bowls,
                recipeMarkdown: "# \(title)\n\n## Steps\n1. Cook.\n", selections: RecipeSelections()
            )
            Thread.sleep(forTimeInterval: 0.01)
        }
        let blank = UUID()
        store.ensureBlankSession(sessionID: blank, framework: .bowls)
        open.id = blank
    }
    var order: String { store.recipes.map { $0.isBlank ? "_" : String($0.title.prefix(1)) }.joined() }
    func close() {
        try? FileManager.default.removeItem(at: url)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

struct Sidebar: View {
    let kitchen: Kitchen
    var body: some View {
        FileSystemSection(
            recipes: kitchen.store.recipes, selectedRecipeID: kitchen.open.id, generatingRecipeIDs: [],
            accentColor: Color(red: 1, green: 0, blue: 1), activeModelDisplayName: "fake", isModelReady: true,
            recipeMarkdown: kitchen.store.recipeMarkdown, isBlank: \.isBlank,
            fileURL: { kitchen.open.hasNoFiles ? nil : kitchen.store.fileURL(for: $0) }, libraryFolderURL: kitchen.url,
            onSelectRecipe: { kitchen.open.id = $0.id }, onMoveRecipe: kitchen.store.moveRecipe,
            isBusy: { _ in false }, onRenameRecipe: { _, _ in },
            onPasteRecipe: { _, _ in }, onDeleteRecipes: { _ in }, onAddMore: {}, onOpenModelSetup: {}
        )
    }
}

func sidebar() async {
    let kitchen = Kitchen()
    defer { kitchen.close() }
    precondition(kitchen.order == "_DCBA")
    let stage = Stage(Sidebar(kitchen: kitchen))
    defer { stage.close() }
    await settle(400)

    // rows are 53 points tall and start 79.5 points down, with the title in the lower half
    func top(_ row: Int) -> CGFloat { 79.5 + CGFloat(row) * 53 }
    let title = (x: CGFloat(72), y: CGFloat(36)), picture = (x: CGFloat(30), y: CGFloat(26)), side = (x: CGFloat(200), y: CGFloat(36))
    func pull(_ row: Int, _ grip: (x: CGFloat, y: CGFloat)) async -> NSPasteboardItem? { await stage.pull(grip.x, top(row) + grip.y) }
    func isLine(_ y: CGFloat) -> Bool {
        let lines = stage.lines()
        return lines.count == 1 && abs(lines[0] - y) <= 2
    }

    // the list ends above the footer, so no row scrolls under its buttons
    func scrollViews(in view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews) }
    let list = scrollViews(in: stage.hosting).first!
    let listBottom = list.convert(list.bounds, to: nil).minY
    precondition(listBottom >= 44, "the list ends \(listBottom) points above the window edge, under the footer")

    // every part of a saved row and of a blank page drags, and the line shows the gap the drop fills
    for (row, grip, target, half, expected) in [
        (1, title, 3, CGFloat(45), "_CBDA"), (3, title, 1, 8, "_DCBA"),
        (4, picture, 0, 8, "A_DCB"), (0, side, 4, 45, "_DCBA"),
        (0, title, 2, 45, "DC_BA"), (2, picture, 0, 8, "_DCBA"), (0, side, 3, 8, "DC_BA"), (2, title, 0, 8, "_DCBA")
    ] {
        let before = kitchen.order, name = kitchen.store.recipes[row].fileName, open = kitchen.open.id
        guard let item = await pull(row, grip) else { preconditionFailure("no drag from row \(row) at \(grip)") }
        // Finder copies the file this names
        let url = item.string(forType: .fileURL).flatMap(URL.init(string:))
        precondition(url?.lastPathComponent == name && FileManager.default.fileExists(atPath: url!.path), "row \(row) drags \(url as Any)")
        precondition(stage.lines().isEmpty)
        // its own row takes the drag and shows no line
        let own = await stage.hover(item, 130, top(row) + 26)
        precondition(own == .move, "the list refused the drag")
        precondition(stage.lines().isEmpty, "a line on the dragged row")
        // the other half of the target gives the other line, or none where nothing would move
        _ = await stage.hover(item, 130, top(target) + 53 - half)
        let other = half < 26 ? top(target) + 50 : top(target) + 3
        precondition(stage.lines().isEmpty || isLine(other), "\(stage.lines()) in the other half of row \(target)")
        let over = await stage.hover(item, 130, top(target) + half)
        precondition(over == .move && isLine(half < 26 ? top(target) + 3 : top(target) + 50), "\(stage.lines()) over row \(target)")
        precondition(kitchen.order == before)
        let dropped = await stage.drop(item, 130, top(target) + half)
        precondition(dropped && kitchen.order == expected, "\(before) became \(kitchen.order), expected \(expected)")
        await stage.end()
        precondition(stage.lines().isEmpty && kitchen.open.id == open, "the drop left a line or opened a recipe")
    }

    // the space under the last row takes a drop too
    var item = await pull(1, title)!
    _ = await stage.hover(item, 130, top(5) + 18)
    precondition(isLine(top(4) + 50), "\(stage.lines()) under the list")
    var dropped = await stage.drop(item, 130, top(5) + 18)
    precondition(dropped && kitchen.order == "_CBAD")
    await stage.end()

    // a drag let go elsewhere is over, so a file from Finder moves nothing
    item = await pull(1, title)!
    _ = await stage.hover(item, 130, top(3) + 45)
    precondition(!stage.lines().isEmpty)
    await stage.end()
    precondition(stage.lines().isEmpty)
    dropped = await stage.drop(item, 130, top(3) + 45)
    precondition(!dropped && kitchen.order == "_CBAD", "a file from outside reordered the list")
    await stage.end()

    // a blank page with no file yet still moves
    kitchen.open.hasNoFiles = true
    await settle()
    item = await pull(0, title)!
    precondition(item.types.map(\.rawValue) == [UTType.utf8PlainText.identifier], "\(item.types)")
    dropped = await stage.drop(item, 130, top(1) + 45)
    precondition(dropped && kitchen.order == "C_BAD")
    await stage.end()
    kitchen.open.hasNoFiles = false

    // clicks still work after a drag
    await stage.click(title.x, top(3) + title.y)
    await settle()
    precondition(kitchen.open.id == kitchen.store.recipes[3].id, "a click opened nothing")

    func fields(in view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
    func isSearch(_ field: NSTextField) -> Bool { (field.placeholderAttributedString?.string ?? field.placeholderString)?.hasPrefix("Search") == true }

    // while a title is open for editing, its text selects by dragging and no row reorders
    await stage.click(title.x, top(0) + title.y)
    await stage.click(title.x, top(0) + title.y, count: 2)
    await settle(300)
    precondition(fields(in: stage.hosting).contains { $0.isEditable && !isSearch($0) }, "a double-click opened no field")
    let inField = await pull(0, title)
    precondition(inField == nil, "a drag inside the title field moved the row")
    await stage.end()
    for row in [0, 2] {
        item = await pull(row, picture)!
        precondition(fields(in: stage.hosting).contains { $0.isEditable && !isSearch($0) })
        dropped = await stage.drop(item, 130, top(4) + 45)
        precondition(!dropped && kitchen.order == "C_BAD" && stage.lines().isEmpty, "a rename allowed a reorder")
        await stage.end()
    }
    stage.window.makeFirstResponder(nil)
    await settle(300)

    // a search still drags files out and reorders nothing
    let search = fields(in: stage.hosting).first(where: isSearch)!
    stage.window.makeFirstResponder(search)
    (search.currentEditor() as! NSTextView).insertText("bowl", replacementRange: NSRange(location: 0, length: 0))
    await settle(400)
    item = await pull(0, title)!
    precondition(item.types.contains(.fileURL))
    dropped = await stage.drop(item, 130, top(2) + 45)
    precondition(!dropped && kitchen.order == "C_BAD" && stage.lines().isEmpty, "a search allowed a reorder")
    await stage.end()
}

method_exchangeImplementations(
    class_getInstanceMethod(NSView.self, NSSelectorFromString("beginDraggingSessionWithItems:gesture:source:"))!,
    class_getInstanceMethod(NSView.self, #selector(NSView.catchDrag(_:gesture:source:)))!
)
TestApp.shared.setActivationPolicy(.accessory)
await dropTypes()
await sidebar()

print("sidebar reorder: edge split, drag up/down, no-ops, search lock, step targets, ordering, persistence, drop types and sidebar drags pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Utilities/HorizontalArrowKeyMonitor.swift Utilities/CommandKeyHold.swift Utilities/ClickAwayFocus.swift Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Views/IngredientCategory+Style.swift Utilities/ThemeStore.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Utilities/SwitchPacer.swift Views/FileSystemSection.swift Views/DonationButton.swift Views/SolarIcon.swift Views/BlankPageView.swift Views/GhostButtonStyle.swift \
    Views/ClickablePointer.swift Views/RecipeFramework+Style.swift "$out/main.swift" -o "$out/test"
"$out/test"
