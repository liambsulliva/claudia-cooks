//
//  IngredientGraphBuilder.swift
//  claudia-cooks
//

import CoreGraphics
import Foundation

struct IngredientGraphData: Equatable {
    static let empty = IngredientGraphData()

    let nodes: [IngredientGraphNode]
    let edges: [IngredientGraphEdge]
    let recipeCount: Int
    let maxNodeOccurrences: Int
    let maxEdgeRecipeCount: Int
    let nodeIDsByRecipe: [UUID: Set<String>]
    let layoutKey: String

    init(
        nodes: [IngredientGraphNode] = [],
        edges: [IngredientGraphEdge] = [],
        recipeCount: Int = 0,
        maxNodeOccurrences: Int = 1,
        maxEdgeRecipeCount: Int = 1,
        nodeIDsByRecipe: [UUID: Set<String>] = [:]
    ) {
        self.nodes = nodes
        self.edges = edges
        self.recipeCount = recipeCount
        self.maxNodeOccurrences = maxNodeOccurrences
        self.maxEdgeRecipeCount = maxEdgeRecipeCount
        self.nodeIDsByRecipe = nodeIDsByRecipe
        self.layoutKey = nodes.map { "\($0.id):\($0.occurrenceCount)" }.joined(separator: "|")
            + edges.map { "\($0.id):\($0.recipeCount)" }.joined(separator: "|")
    }

    var visibleCategories: [IngredientCategory] {
        IngredientCategory.allCases.filter { category in
            nodes.contains { $0.category == category }
        }
    }

    //* returns nil when nothing should be dimmed, and puts a hover ahead of the pin
    func highlightedNodeIDs(
        hoveredRecipeID: UUID?,
        hoveredCategory: IngredientCategory?,
        pinnedCategory: IngredientCategory?
    ) -> Set<String>? {
        if let hoveredRecipeID, let nodeIDs = nodeIDsByRecipe[hoveredRecipeID] {
            return nodeIDs
        }

        return [hoveredCategory, pinnedCategory]
            .compactMap { $0 }
            .map { category in Set(nodes.filter { $0.category == category }.map(\.id)) }
            .first { !$0.isEmpty }
    }

    //* finds the node an ingredient name refers to, preferring an exact match and then the most-used matching node
    func node(matching name: String, catalogue: [String] = []) -> IngredientGraphNode? {
        let base = IngredientSelectionLabel.baseOption(from: name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            return nil
        }

        let normalized = IngredientLineParser.normalizedName(for: base)
        if let exact = nodes.first(where: { $0.id == normalized }) {
            return exact
        }

        let key = IngredientNameKey.key(base)
        guard !key.isEmpty else {
            return nil
        }
        if let sameKey = nodes.first(where: { IngredientNameKey.key($0.name) == key }) {
            return sameKey
        }

        let index = IngredientCatalogIndex.current
        let mergedKey = index.key(for: base)
        if let merged = nodes.first(where: { index.key(for: $0.name) == mergedKey }) {
            return merged
        }

        // a kind or a cut of a catalogue item has that item's node or none, so "rice" never finds rice vinegar
        if let item = index.itemNames(for: base).first {
            let itemKey = IngredientNameKey.key(item)
            return nodes.first { IngredientNameKey.key($0.name) == itemKey }
        }

        let baseWords = IngredientNameKey.words(base)
        let catalogueKeys = Set(catalogue.map(IngredientNameKey.key))
        return nodes.first { node in
            let words = IngredientNameKey.words(node.name)
            return Set(baseWords).isSubset(of: words) && !catalogueKeys.contains(IngredientNameKey.key(node.name))
                && !IngredientSense.isDerived(baseWords, with: words)
        }
    }

    var summary: String {
        "\(nodes.count) ingredients · \(edges.count) links · \(recipeCount) recipes"
    }

    func radius(for node: IngredientGraphNode) -> CGFloat {
        min(22 + CGFloat(node.occurrenceCount - 1) * 4, 36)
    }

    func lineWidth(for edge: IngredientGraphEdge) -> CGFloat {
        min(1.2 + CGFloat(edge.recipeCount - 1) * 1.4, 8)
    }
}

//* reads the ingredient names on each recipe's saved page, and reads a page again only after it changes on disk
enum IngredientGraphMarkdown {
    private struct Page {
        let modified: Date
        let size: Int
        let names: [String]
    }

    //! has to match RecipePreferenceCache.defaultLibraryURL
    static var libraryURL = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("RecipeLibrary", isDirectory: true)

    private static var pages: [UUID: Page] = [:]

    @MainActor
    static func names(for recipes: [SavedRecipe]) -> [UUID: [String]] {
        pages = recipes.reduce(into: [:]) { result, recipe in
            result[recipe.id] = page(for: recipe)
        }
        return pages.mapValues(\.names).filter { !$0.value.isEmpty }
    }

    @MainActor
    private static func page(for recipe: SavedRecipe) -> Page? {
        guard !recipe.isBlank, !recipe.fileName.isEmpty else {
            return nil
        }

        let path = libraryURL.appendingPathComponent(recipe.fileName, isDirectory: false).path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let modified = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? Int else {
            return nil
        }
        if let known = pages[recipe.id], known.modified == modified, known.size == size {
            return known
        }

        guard let markdown = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        let (metadata, body) = RecipeMarkdownFrontmatter.split(markdown)
        // a renamed recipe can leave its old file name to another one
        guard metadata == nil || metadata?.id == recipe.id else {
            return nil
        }

        let names = RecipeMarkdownIngredientsParser.ingredients(from: body)
            .flatMap { RecipeMarkdownIngredientsParser.ingredientNames(inLine: $0) }
        return Page(modified: modified, size: size, names: names)
    }
}

enum IngredientGraphBuilder {
    private(set) static var buildCount = 0
    private(set) static var recipeEntryBuildCount = 0
    private static var lastBuild: (source: IngredientGraphSource, graph: IngredientGraphData)?
    private static var cachedCatalogue: [[String]] = []
    private static var cachedRecipeEntries: [UUID: CachedRecipeEntries] = [:]

    //* keeps the last graph, so the graph screen and the chip suggestions share one build per library change
    @MainActor
    static func build(recipes: [SavedRecipe]) -> IngredientGraphData {
        let liveNames = IngredientGraphMarkdown.names(for: recipes)
        let catalogue = IngredientCategory.allCases.map(IngredientCatalog.options)
        let source = IngredientGraphSource(
            recipes: recipes,
            liveNames: liveNames,
            catalogue: catalogue
        )
        if let lastBuild, lastBuild.source == source {
            return lastBuild.graph
        }

        let graph = uncachedGraph(for: recipes, liveNames: liveNames, catalogue: catalogue)
        buildCount += 1
        lastBuild = (source, graph)
        return graph
    }

    @MainActor
    private static func uncachedGraph(
        for recipes: [SavedRecipe],
        liveNames: [UUID: [String]],
        catalogue: [[String]]
    ) -> IngredientGraphData {
        if cachedCatalogue != catalogue {
            cachedRecipeEntries.removeAll()
            cachedCatalogue = catalogue
        }

        var nextCache: [UUID: CachedRecipeEntries] = [:]
        nextCache.reserveCapacity(recipes.count)
        var pendingEntries: [IngredientGraphEntry] = []

        for recipe in recipes where !recipe.isBlank {
            let live = liveNames[recipe.id] ?? []
            let key: RecipeEntriesKey = live.isEmpty
                ? .stored(recipe.ingredientEntries, recipe.selections)
                : .live(live)

            if let cached = cachedRecipeEntries[recipe.id], cached.key == key {
                nextCache[recipe.id] = cached
                pendingEntries.append(contentsOf: cached.entries)
            } else {
                var parsed = entries(for: recipe, liveNames: live)
                parsed.removeAll { entry in
                    RecipeMarkdownIngredientsParser.isLikelyStepContent(entry.name)
                        || IngredientCatalogIndex.isOnlyPreparation(entry.name)
                }
                recipeEntryBuildCount += 1
                nextCache[recipe.id] = CachedRecipeEntries(key: key, entries: parsed)
                pendingEntries.append(contentsOf: parsed)
            }
        }

        cachedRecipeEntries = nextCache

        guard !pendingEntries.isEmpty else {
            return .empty
        }

        return graphData(from: pendingEntries)
    }

    private static func graphData(from entries: [IngredientGraphEntry]) -> IngredientGraphData {
        var nodeAccumulators: [String: IngredientNodeAccumulator] = [:]
        var edgeCounts: [IngredientEdgeKey: Int] = [:]
        var nodeIDsByRecipe: [UUID: Set<String>] = [:]
        let catalogIndex = IngredientCatalogIndex.current

        let nodeIDsByKey = Dictionary(grouping: entries, by: \.key).mapValues { group in
            let name = displayName(for: group, index: catalogIndex)
            let id = IngredientLineParser.normalizedName(for: name)
            nodeAccumulators[id] = IngredientNodeAccumulator(
                name: name,
                category: group.lazy.compactMap(\.catalogCategory).first,
                occurrenceCount: Set(group.map(\.recipeID)).count
            )
            return id
        }

        let entriesByRecipe = Dictionary(grouping: entries, by: \.recipeID)

        for (recipeID, recipeEntries) in entriesByRecipe {
            let uniqueInRecipe = Set(recipeEntries.compactMap { nodeIDsByKey[$0.key] })
            guard !uniqueInRecipe.isEmpty else {
                continue
            }

            nodeIDsByRecipe[recipeID] = uniqueInRecipe
            let ingredientIDs = uniqueInRecipe.sorted()

            for sourceIndex in ingredientIDs.indices {
                for targetIndex in ingredientIDs.index(after: sourceIndex)..<ingredientIDs.endIndex {
                    let edgeKey = IngredientEdgeKey(ingredientIDs[sourceIndex], ingredientIDs[targetIndex])
                    edgeCounts[edgeKey, default: 0] += 1
                }
            }
        }

        let nodes = nodeAccumulators.map { id, accumulator in
            IngredientGraphNode(
                id: id,
                name: accumulator.name,
                amount: nil,
                category: accumulator.category,
                occurrenceCount: accumulator.occurrenceCount
            )
        }
        .sorted { lhs, rhs in
            if lhs.occurrenceCount != rhs.occurrenceCount {
                return lhs.occurrenceCount > rhs.occurrenceCount
            }

            if lhs.category != rhs.category {
                return (lhs.category?.rawValue ?? "~") < (rhs.category?.rawValue ?? "~")
            }

            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        let edges = edgeCounts.map { key, recipeCount in
            IngredientGraphEdge(
                id: "\(key.sourceID)-\(key.targetID)",
                sourceID: key.sourceID,
                targetID: key.targetID,
                recipeCount: recipeCount
            )
        }
        .sorted { lhs, rhs in
            if lhs.recipeCount != rhs.recipeCount {
                return lhs.recipeCount > rhs.recipeCount
            }

            return lhs.id < rhs.id
        }

        return IngredientGraphData(
            nodes: nodes,
            edges: edges,
            recipeCount: nodeIDsByRecipe.count,
            maxNodeOccurrences: max(nodes.map(\.occurrenceCount).max() ?? 1, 1),
            maxEdgeRecipeCount: max(edges.map(\.recipeCount).max() ?? 1, 1),
            nodeIDsByRecipe: nodeIDsByRecipe
        )
    }

    //* names the node after its catalogue item, or else after the shortest spelling in the library
    private static func displayName(for group: [IngredientGraphEntry], index: IngredientCatalogIndex) -> String {
        index.catalogueName(forKey: group[0].key)
            ?? group.map(\.name).min { ($0.count, $0) < ($1.count, $1) }
            ?? group[0].name
    }

    private static func entries(for recipe: SavedRecipe, liveNames: [String]) -> [IngredientGraphEntry] {
        let index = IngredientCatalogIndex.current
        let names = liveNames.isEmpty
            ? recipe.ingredientEntries.flatMap { RecipeMarkdownIngredientsParser.ingredientNames(inLine: $0.name, amount: $0.quantity) }
            : liveNames
        let entries = names.map { entry(named: $0, recipeID: recipe.id, index: index) }
        return entries.isEmpty ? selectionEntries(for: recipe, index: index) : entries
    }

    private static func entry(
        named name: String,
        recipeID: UUID,
        index: IngredientCatalogIndex,
        pickedCategory: IngredientCategory? = nil
    ) -> IngredientGraphEntry {
        // "chicken breast" and "chicken thighs" are both the catalogue's Chicken
        let food = index.itemNames(for: name).first ?? name
        return IngredientGraphEntry(
            recipeID: recipeID,
            name: food,
            key: index.key(for: food),
            catalogCategory: RecipeMarkdownIngredientsParser.catalogCategory(for: food) ?? pickedCategory
        )
    }

    private static func selectionEntries(for recipe: SavedRecipe, index: IngredientCatalogIndex) -> [IngredientGraphEntry] {
        let selections = RecipeSelections(stored: recipe.selections)
        var entries: [IngredientGraphEntry] = []

        for category in IngredientCategory.allCases {
            for option in selections.selectedOptions[category, default: []] {
                let base = IngredientSelectionLabel.baseOption(from: option)
                guard !base.isEmpty else {
                    continue
                }

                entries.append(
                    entry(named: base, recipeID: recipe.id, index: index, pickedCategory: category)
                )
            }

            for otherIngredient in splitOtherIngredients(selections.otherText[category, default: ""]) {
                guard !RecipeMarkdownIngredientsParser.isLikelyStepContent(otherIngredient) else {
                    continue
                }

                entries.append(
                    entry(named: otherIngredient, recipeID: recipe.id, index: index, pickedCategory: category)
                )
            }
        }

        return entries
    }

    private static func splitOtherIngredients(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\n", with: ",")
            .components(separatedBy: CharacterSet(charactersIn: ",;/"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

struct IngredientGraphNode: Identifiable, Equatable {
    let id: String
    let name: String
    let amount: String?
    // nil when the catalogue doesn't know the ingredient
    let category: IngredientCategory?
    let occurrenceCount: Int
}

struct IngredientGraphEdge: Identifiable, Equatable {
    let id: String
    let sourceID: String
    let targetID: String
    let recipeCount: Int
}

// a build reads the recipes, their saved pages and, for each node's category, the catalogue
private struct IngredientGraphSource: Equatable {
    let recipes: [SavedRecipe]
    let liveNames: [UUID: [String]]
    let catalogue: [[String]]
}

private enum RecipeEntriesKey: Equatable {
    case live([String])
    case stored([GeneratedIngredient], StoredRecipeSelections)
}

private struct CachedRecipeEntries {
    let key: RecipeEntriesKey
    let entries: [IngredientGraphEntry]
}

private struct IngredientGraphEntry: Equatable {
    let recipeID: UUID
    let name: String
    let key: String
    let catalogCategory: IngredientCategory?
}

private struct IngredientNodeAccumulator: Equatable {
    let name: String
    let category: IngredientCategory?
    let occurrenceCount: Int
}

private struct IngredientEdgeKey: Hashable {
    let sourceID: String
    let targetID: String

    init(_ lhs: String, _ rhs: String) {
        if lhs < rhs {
            sourceID = lhs
            targetID = rhs
        } else {
            sourceID = rhs
            targetID = lhs
        }
    }
}
