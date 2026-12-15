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

print("sidebar reorder: edge split, drag up/down, no-ops, search lock, step targets, ordering and persistence pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift \
    Services/RecipeLibraryStore.swift "$out/main.swift" -o "$out/test"
"$out/test"
