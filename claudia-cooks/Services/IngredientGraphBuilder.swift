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
        self.layoutKey = nodes.map { "\($0.id):\($0.label):\($0.occurrenceCount)" }.joined(separator: "|")
            + edges.map { "\($0.id):\($0.recipeCount)" }.joined(separator: "|")
    }

    //* links the nodes that share a recipe, and puts the most used nodes and links first
    init(nodes: [IngredientGraphNode], nodeIDsByRecipe: [UUID: Set<String>]) {
        var edgeCounts: [IngredientEdgeKey: Int] = [:]
        for ingredientIDs in nodeIDsByRecipe.values.map({ $0.sorted() }) {
            for sourceIndex in ingredientIDs.indices {
                for targetIndex in ingredientIDs.index(after: sourceIndex)..<ingredientIDs.endIndex {
                    edgeCounts[IngredientEdgeKey(ingredientIDs[sourceIndex], ingredientIDs[targetIndex]), default: 0] += 1
                }
            }
        }

        let nodes = nodes.sorted { lhs, rhs in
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

        self.init(
            nodes: nodes,
            edges: edges,
            recipeCount: nodeIDsByRecipe.count,
            maxNodeOccurrences: max(nodes.map(\.occurrenceCount).max() ?? 1, 1),
            maxEdgeRecipeCount: max(edges.map(\.recipeCount).max() ?? 1, 1),
            nodeIDsByRecipe: nodeIDsByRecipe
        )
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
        if let ofKind = nodes.first(where: { $0.kinds.contains { IngredientNameKey.key($0.name) == key } }) {
            return ofKind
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

        if let food = IngredientBase.resolved(base), food.isKnown,
           let node = nodes.first(where: { IngredientNameKey.key($0.name) == IngredientNameKey.key(food.name) }) {
            return node
        }

        let baseWords = IngredientNameKey.words(base)
        let catalogueKeys = Set(catalogue.map(IngredientNameKey.key))
        return nodes.first { node in
            let words = IngredientNameKey.words(node.name)
            return Set(baseWords).isSubset(of: words) && !catalogueKeys.contains(IngredientNameKey.key(node.name))
                && !IngredientSense.isDerived(baseWords, with: words)
        }
    }

    //* the recipes that write an ingredient this way, such as the ones with "garlic powder" among all with Garlic
    func recipeIDs(writing name: String) -> Set<UUID> {
        let key = IngredientNameKey.key(name)
        return nodes.reduce(into: []) { result, node in
            for kind in node.kinds where IngredientNameKey.key(kind.name) == key { result.formUnion(kind.recipeIDs) }
        }
    }

    //* the same graph with some nodes broken up into the kinds of food they stand for
    func splitting(_ ids: Set<String>) -> IngredientGraphData {
        let split = nodes.filter { ids.contains($0.id) && $0.canSplit }
        guard !split.isEmpty else { return self }

        let splitIDs = Set(split.map(\.id))
        let kinds = split.flatMap { node in
            node.kinds.map { kind in
                let isPlain = kind.name == node.name
                return IngredientGraphNode(
                    // the plain food keeps its id, so a node that is held while it splits stays in hand
                    id: isPlain ? node.id : "\(node.id)/\(IngredientLineParser.normalizedName(for: kind.name))",
                    name: kind.name,
                    label: isPlain ? node.label : kind.name,
                    amount: nil,
                    category: node.category,
                    occurrenceCount: kind.recipeIDs.count,
                    kinds: [kind],
                    baseID: node.id
                )
            }
        }
        var idsByRecipe = nodeIDsByRecipe.mapValues { $0.subtracting(splitIDs) }
        for node in kinds {
            for recipeID in node.kinds[0].recipeIDs { idsByRecipe[recipeID, default: []].insert(node.id) }
        }
        return IngredientGraphData(nodes: nodes.filter { !splitIDs.contains($0.id) } + kinds, nodeIDsByRecipe: idsByRecipe)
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
        let version: Version
        let ingredients: Ingredients
    }

    private struct Version: Equatable {
        let seconds: Int
        let nanoseconds: Int
        let size: Int

        //! FileManager also reads extended attributes, which takes 20 times as long on an iPhone
        init?(path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
            size = Int(info.st_size)
        }
    }

    struct Ingredients: Equatable {
        var names: [String] = []
        var language = RecipeGenerationLanguage.english
    }

    //! has to match RecipePreferenceCache.defaultLibraryURL
    static var libraryURL: URL = {
        #if os(iOS)
        let (parent, name) = (FileManager.SearchPathDirectory.documentDirectory, "Recipes")
        #else
        let (parent, name) = (FileManager.SearchPathDirectory.applicationSupportDirectory, "RecipeLibrary")
        #endif
        return (FileManager.default.urls(for: parent, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent(name, isDirectory: true)
    }()

    private static var pages: [UUID: Page] = [:]

    @MainActor
    static func ingredients(for recipes: [SavedRecipe]) -> [UUID: Ingredients] {
        pages = recipes.reduce(into: [:]) { result, recipe in
            result[recipe.id] = page(for: recipe)
        }
        return pages.mapValues(\.ingredients).filter { !$0.value.names.isEmpty }
    }

    //* reads the pages ahead of time with a pause after each, so a tap meanwhile isn't held up
    @MainActor
    static func warm(_ recipes: [SavedRecipe]) async {
        for recipe in recipes where pages[recipe.id] == nil {
            pages[recipe.id] = page(for: recipe)
            guard (try? await Task.sleep(for: .milliseconds(2))) != nil else { return }
        }
    }

    @MainActor
    private static func page(for recipe: SavedRecipe) -> Page? {
        guard !recipe.isBlank, !recipe.fileName.isEmpty else {
            return nil
        }

        let path = libraryURL.appendingPathComponent(recipe.fileName, isDirectory: false).path
        guard let version = Version(path: path) else {
            return nil
        }
        if let known = pages[recipe.id], known.version == version {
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
        return Page(
            version: version,
            ingredients: Ingredients(names: names, language: RecipeMarkdownIngredientsParser.language(of: body))
        )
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
    static func build(recipes: [SavedRecipe], language: RecipeGenerationLanguage = .english) -> IngredientGraphData {
        let live = IngredientGraphMarkdown.ingredients(for: recipes)
        let catalogue = IngredientCategory.allCases.map(IngredientCatalog.options)
        let source = IngredientGraphSource(
            recipes: recipes,
            live: live,
            catalogue: catalogue,
            language: language
        )
        if let lastBuild, lastBuild.source == source {
            return lastBuild.graph
        }

        let graph = uncachedGraph(for: source)
        buildCount += 1
        lastBuild = (source, graph)
        return graph
    }

    @MainActor
    private static func uncachedGraph(for source: IngredientGraphSource) -> IngredientGraphData {
        if cachedCatalogue != source.catalogue {
            cachedRecipeEntries.removeAll()
            cachedCatalogue = source.catalogue
        }

        var nextCache: [UUID: CachedRecipeEntries] = [:]
        nextCache.reserveCapacity(source.recipes.count)
        var pendingEntries: [IngredientGraphEntry] = []

        for recipe in source.recipes where !recipe.isBlank {
            let live = source.live[recipe.id] ?? .init()
            let key: RecipeEntriesKey = live.names.isEmpty
                ? .stored(recipe.ingredientEntries, recipe.selections)
                : .live(live)

            if let cached = cachedRecipeEntries[recipe.id], cached.key == key {
                nextCache[recipe.id] = cached
                pendingEntries.append(contentsOf: cached.entries)
            } else {
                var parsed = entries(for: recipe, live: live)
                parsed.removeAll { entry in
                    RecipeMarkdownIngredientsParser.isLikelyStepContent(entry.kind)
                        || IngredientCatalogIndex.isOnlyPreparation(entry.kind)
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

        return graphData(from: pendingEntries, language: source.language)
    }

    private static func graphData(from entries: [IngredientGraphEntry], language: RecipeGenerationLanguage) -> IngredientGraphData {
        let catalogIndex = IngredientCatalogIndex.current
        var nodeIDsByRecipe: [UUID: Set<String>] = [:]

        // two keys can still give one name, so the nodes are grouped by it
        let names = Dictionary(grouping: entries, by: \.key).mapValues { displayName(for: $0, index: catalogIndex) }
        let groups = Dictionary(grouping: entries) { IngredientLineParser.normalizedName(for: names[$0.key] ?? $0.name) }

        let nodes = groups.map { id, group in
            let recipeIDs = Set(group.map(\.recipeID))
            for recipeID in recipeIDs { nodeIDsByRecipe[recipeID, default: []].insert(id) }
            let name = names[group[0].key] ?? group[0].name
            return IngredientGraphNode(
                id: id,
                name: name,
                label: IngredientTranslations.name(for: name, in: language),
                amount: nil,
                category: group.lazy.compactMap(\.catalogCategory).first,
                occurrenceCount: recipeIDs.count,
                kinds: kinds(in: group, of: name)
            )
        }
        return IngredientGraphData(nodes: nodes, nodeIDsByRecipe: nodeIDsByRecipe)
    }

    //* "Garlic Cloves" and "garlic clove" are one kind, under the shortest spelling
    private static func kinds(in group: [IngredientGraphEntry], of name: String) -> [IngredientGraphNode.Kind] {
        let plain = IngredientNameKey.key(name)
        return Dictionary(grouping: group) { IngredientNameKey.key($0.kind) }
            .map { key, entries in
                let spelling = entries.map(\.kind).min { ($0.count, $0) < ($1.count, $1) } ?? name
                return IngredientGraphNode.Kind(name: key == plain ? name : spelling, recipeIDs: Set(entries.map(\.recipeID)))
            }
            .sorted { ($1.recipeIDs.count, $0.name) < ($0.recipeIDs.count, $1.name) }
    }

    //* names the node after its catalogue item, or else after the shortest spelling in the library
    private static func displayName(for group: [IngredientGraphEntry], index: IngredientCatalogIndex) -> String {
        index.catalogueName(forKey: group[0].key)
            ?? group.map(\.name).min { ($0.count, $0) < ($1.count, $1) }
            ?? group[0].name
    }

    private static func entries(for recipe: SavedRecipe, live: IngredientGraphMarkdown.Ingredients) -> [IngredientGraphEntry] {
        let names = live.names.isEmpty
            ? recipe.ingredientEntries.flatMap { RecipeMarkdownIngredientsParser.ingredientNames(inLine: $0.name, amount: $0.quantity) }
            : live.names
        guard !names.isEmpty else { return selectionEntries(for: recipe) }

        // stored entries carry no language, and a page can have English headings over another language's foods
        let isEnglish = names.count { IngredientBase.resolved($0)?.isKnown != false } * 2 >= names.count
        let language = live.language != .english || isEnglish ? live.language : IngredientTranslations.language(of: names) ?? .english
        return names.compactMap { entry(named: $0, recipeID: recipe.id, language: language) }
    }

    private static func entry(
        named written: String,
        recipeID: UUID,
        language: RecipeGenerationLanguage = .english,
        pickedCategory: IngredientCategory? = nil
    ) -> IngredientGraphEntry? {
        guard let base = IngredientBase.resolved(written, in: language) else { return nil }
        return IngredientGraphEntry(
            recipeID: recipeID,
            name: base.name,
            key: base.key,
            kind: base.kind,
            catalogCategory: RecipeMarkdownIngredientsParser.catalogCategory(for: base.name)
                ?? RecipeMarkdownIngredientsParser.catalogCategory(for: base.kind) ?? pickedCategory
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

                entry(named: base, recipeID: recipe.id, pickedCategory: category).map { entries.append($0) }
            }

            for otherIngredient in splitOtherIngredients(selections.otherText[category, default: ""]) {
                guard !RecipeMarkdownIngredientsParser.isLikelyStepContent(otherIngredient) else {
                    continue
                }

                entry(named: otherIngredient, recipeID: recipe.id, pickedCategory: category).map { entries.append($0) }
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
    //* the name in the language recipes are written in
    var label: String
    let amount: String?
    // nil when the catalogue doesn't know the ingredient
    let category: IngredientCategory?
    let occurrenceCount: Int
    //* the ways recipes write this food, the most used first
    var kinds: [Kind] = []
    //* the node this one split off from
    var baseID: String?

    struct Kind: Equatable {
        let name: String
        let recipeIDs: Set<UUID>
    }

    init(
        id: String, name: String, label: String? = nil, amount: String?, category: IngredientCategory?, occurrenceCount: Int,
        kinds: [Kind] = [], baseID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.label = label ?? name
        self.amount = amount
        self.category = category
        self.occurrenceCount = occurrenceCount
        self.kinds = kinds
        self.baseID = baseID
    }

    var canSplit: Bool { kinds.count > 1 }
}

struct IngredientGraphEdge: Identifiable, Equatable {
    let id: String
    let sourceID: String
    let targetID: String
    let recipeCount: Int
}

// a build reads the recipes, their saved pages, the catalogue and the language that names the nodes
private struct IngredientGraphSource: Equatable {
    let recipes: [SavedRecipe]
    let live: [UUID: IngredientGraphMarkdown.Ingredients]
    let catalogue: [[String]]
    let language: RecipeGenerationLanguage
}

private enum RecipeEntriesKey: Equatable {
    case live(IngredientGraphMarkdown.Ingredients)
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
    let kind: String
    let catalogCategory: IngredientCategory?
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
