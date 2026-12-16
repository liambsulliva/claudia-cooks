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

    fileprivate init(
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
    }

    var visibleCategories: [IngredientCategory] {
        IngredientCategory.allCases.filter { category in
            nodes.contains { $0.category == category }
        }
    }

    // ingredients without a category sit together after the known ones
    private var clusters: [IngredientCategory?] {
        visibleCategories + (nodes.contains { $0.category == nil } ? [nil] : [])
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

        let baseWords = Set(IngredientNameKey.words(base))
        let pairings = IngredientPairings(recipes: [], catalogue: catalogue)
        let targetKey = pairings.key(for: base)
        let catalogueKeys = Set(catalogue.map(IngredientNameKey.key).filter { !$0.isEmpty })

        // a typed name such as "chicken thighs" prefers a node with all its words before falling back to its catalogue item
        if let specific = nodes.first(where: { node in
            baseWords.isSubset(of: Set(IngredientNameKey.words(node.name)))
                && pairings.key(for: node.name) == targetKey
        }) {
            return specific
        }

        if catalogueKeys.contains(targetKey) {
            return nodes.first { pairings.key(for: $0.name) == targetKey }
        }

        return nodes.first { node in
            baseWords.isSubset(of: Set(IngredientNameKey.words(node.name)))
        }
    }

    var summary: String {
        "\(nodes.count) ingredients · \(edges.count) links · \(recipeCount) recipes"
    }

    var layoutKey: String {
        nodes.map { "\($0.id):\($0.occurrenceCount)" }.joined(separator: "|")
            + edges.map { "\($0.id):\($0.recipeCount)" }.joined(separator: "|")
    }

    func radius(for node: IngredientGraphNode) -> CGFloat {
        min(15 + CGFloat(node.occurrenceCount - 1) * 5, 38)
    }

    func lineWidth(for edge: IngredientGraphEdge) -> CGFloat {
        min(1.2 + CGFloat(edge.recipeCount - 1) * 1.4, 8)
    }

    /// Scales edge length and layout radii as the graph grows so connected nodes stay separated.
    func spacingMultiplier(in size: CGSize) -> CGFloat {
        guard nodes.count > 1 else {
            return 1
        }

        let count = CGFloat(nodes.count)
        let densityBoost = sqrt(count / 3)
        let canvasSide = max(min(size.width, size.height) - 110, 1)
        let canvasBoost = canvasSide / 320
        let requestedMultiplier = min(max(densityBoost, canvasBoost, 1), 3.4)
        return IngredientGraphPhysics.stableSpacingMultiplier(
            requestedMultiplier: requestedMultiplier,
            nodeCount: nodes.count,
            canvasSize: size
        )
    }

    func positions(in size: CGSize) -> [String: CGPoint] {
        guard !nodes.isEmpty else {
            return [:]
        }

        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let drawableSide = max(min(size.width, size.height) - 110, 1)
        let spacingScale = spacingMultiplier(in: size)
        let mainRadius = max(drawableSide * 0.34 * spacingScale, nodes.count == 1 ? 0 : 72 * spacingScale)
        let categories = clusters

        return categories.enumerated().reduce(into: [:]) { result, categoryEntry in
            let categoryNodes = nodes
                .filter { $0.category == categoryEntry.element }
                .sorted { lhs, rhs in
                    if lhs.occurrenceCount != rhs.occurrenceCount {
                        return lhs.occurrenceCount > rhs.occurrenceCount
                    }

                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }

            let categoryAngle = Self.layoutAngle(
                for: categoryEntry.offset,
                count: max(categories.count, 1)
            )
            let categoryCenter = categories.count == 1
                ? center
                : Self.layoutPoint(from: center, angle: categoryAngle, radius: mainRadius)
            let clusterRadius = min(
                max(CGFloat(categoryNodes.count) * 8 * spacingScale, 24 * spacingScale),
                max(mainRadius * 0.34, 24 * spacingScale)
            )

            for nodeEntry in categoryNodes.enumerated() {
                let node = nodeEntry.element
                let radius = radius(for: node)
                let point: CGPoint

                if categoryNodes.count == 1 {
                    point = categoryCenter
                } else {
                    let nodeAngle = categoryAngle
                        + Self.layoutAngle(
                            for: nodeEntry.offset,
                            count: categoryNodes.count,
                            startsAtTop: false
                        )
                    point = Self.layoutPoint(from: categoryCenter, angle: nodeAngle, radius: clusterRadius)
                }

                result[node.id] = IngredientGraphPhysics.clamp(point, radius: radius, in: size)
            }
        }
    }

    private static func layoutAngle(for index: Int, count: Int, startsAtTop: Bool = true) -> Double {
        guard count > 0 else {
            return 0
        }

        let offset = startsAtTop ? -Double.pi / 2 : 0
        return offset + (2 * Double.pi * Double(index) / Double(count))
    }

    private static func layoutPoint(from center: CGPoint, angle: Double, radius: CGFloat) -> CGPoint {
        CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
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
    private static var lastBuild: (source: IngredientGraphSource, graph: IngredientGraphData)?

    //* keeps the last graph, so the graph screen and the chip suggestions share one build per library change
    @MainActor
    static func build(recipes: [SavedRecipe]) -> IngredientGraphData {
        let liveNames = IngredientGraphMarkdown.names(for: recipes)
        let source = IngredientGraphSource(
            recipes: recipes,
            liveNames: liveNames,
            catalogue: IngredientCategory.allCases.map(IngredientCatalog.options)
        )
        if let lastBuild, lastBuild.source == source {
            return lastBuild.graph
        }

        let graph = uncachedGraph(for: recipes, liveNames: liveNames)
        buildCount += 1
        lastBuild = (source, graph)
        return graph
    }

    @MainActor
    private static func uncachedGraph(for recipes: [SavedRecipe], liveNames: [UUID: [String]]) -> IngredientGraphData {
        var pendingEntries: [IngredientGraphEntry] = []

        for recipe in recipes where !recipe.isBlank {
            pendingEntries.append(contentsOf: entries(for: recipe, liveNames: liveNames[recipe.id] ?? []))
        }

        pendingEntries.removeAll { entry in
            RecipeMarkdownIngredientsParser.isLikelyStepContent(entry.name)
        }

        guard !pendingEntries.isEmpty else {
            return .empty
        }

        return graphData(from: pendingEntries)
    }

    private static func graphData(from entries: [IngredientGraphEntry]) -> IngredientGraphData {
        var nodeAccumulators: [String: IngredientNodeAccumulator] = [:]
        var edgeCounts: [IngredientEdgeKey: Int] = [:]
        var nodeIDsByRecipe: [UUID: Set<String>] = [:]

        let nodeIDsByKey = Dictionary(grouping: entries, by: \.key).mapValues { group in
            let name = displayName(for: group)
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

    //* keeps the only spelling of an ingredient, and names merged ones after their catalogue item or else the shortest
    private static func displayName(for group: [IngredientGraphEntry]) -> String {
        let spellings = Dictionary(grouping: group) { IngredientLineParser.normalizedName(for: $0.name) }
        guard spellings.count > 1 else {
            return group[0].name
        }

        return IngredientCatalogIndex.current.catalogueName(forKey: group[0].key)
            ?? group.map(\.name).min { ($0.count, $0) < ($1.count, $1) }
            ?? group[0].name
    }

    private static func entries(for recipe: SavedRecipe, liveNames: [String]) -> [IngredientGraphEntry] {
        let names = liveNames.isEmpty
            ? recipe.ingredientEntries.flatMap { RecipeMarkdownIngredientsParser.ingredientNames(inLine: $0.name, amount: $0.quantity) }
            : liveNames
        let entries = names.map { entry(named: $0, recipeID: recipe.id) }
        return entries.isEmpty ? selectionEntries(for: recipe) : entries
    }

    private static func entry(
        named name: String,
        recipeID: UUID,
        pickedCategory: IngredientCategory? = nil
    ) -> IngredientGraphEntry {
        IngredientGraphEntry(
            recipeID: recipeID,
            name: name,
            key: IngredientCatalogIndex.current.key(for: name),
            catalogCategory: RecipeMarkdownIngredientsParser.catalogCategory(for: name) ?? pickedCategory
        )
    }

    private static func selectionEntries(for recipe: SavedRecipe) -> [IngredientGraphEntry] {
        let selections = RecipeSelections(stored: recipe.selections)
        var entries: [IngredientGraphEntry] = []

        for category in IngredientCategory.allCases {
            for option in selections.selectedOptions[category, default: []] {
                let base = IngredientSelectionLabel.baseOption(from: option)
                guard !base.isEmpty else {
                    continue
                }

                entries.append(
                    entry(named: base, recipeID: recipe.id, pickedCategory: category)
                )
            }

            for otherIngredient in splitOtherIngredients(selections.otherText[category, default: ""]) {
                guard !RecipeMarkdownIngredientsParser.isLikelyStepContent(otherIngredient) else {
                    continue
                }

                entries.append(
                    entry(named: otherIngredient, recipeID: recipe.id, pickedCategory: category)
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
