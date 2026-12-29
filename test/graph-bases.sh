#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

var checks = 0
var failures = 0
func expect<T: Equatable>(_ found: T, _ wanted: T, _ label: String) {
    checks += 1
    if found != wanted {
        failures += 1
        print("FAIL \(label): got \(found), wanted \(wanted)")
    }
}
func base(_ name: String, _ language: RecipeGenerationLanguage = .english) -> String? {
    IngredientBase.resolved(name, in: language)?.name.lowercased()
}

// adjectives, cuts and forms go under the food they describe
for (name, wanted) in [
    ("garlic powder", "garlic"), ("broken walnuts", "nuts"), ("bone-in short ribs", "beef"), ("frozen edamame", "edamame"),
    ("finely chopped chives", "chives"), ("anchovy fillets", "anchovy"), ("Cheddar Powder", "cheddar"), ("leftover cheese", "cheese"),
    ("leftover cheese fondue", "cheese"), ("tarragon sprigs", "tarragon"), ("all-purpose flour", "flour"), ("ground sumac", "sumac"),
    ("pitted Kalamata olives", "olives"), ("whole-milk yogurt", "yogurt"), ("chicken bone broth", "chicken broth"),
    ("oiled ovenproof pan", nil), ("aluminum foil", nil),
    // these stay foods of their own
    ("half and half", "half and half"), ("rice milk", "rice milk"), ("Cottage Cheese", "cottage cheese"), ("Parmesan", "parmesan"),
    ("Red Wine Vinegar", "red wine vinegar"), ("Rice Vinegar", "rice vinegar"), ("Olive Oil", "olive oil"), ("Tomato Paste", "tomato paste"),
    ("curry powder", "curry powder"), ("baking powder", "baking powder"), ("water chestnuts", "water chestnuts"),
    ("buttermilk", "buttermilk"), ("Red Pepper Flakes", "red pepper flakes"), ("Italian dressing mix", "italian dressing mix"),
] as [(String, String?)] {
    expect(base(name), wanted, "the base of \(name)")
}
for category in IngredientCategory.allCases {
    for option in IngredientCatalog.options(for: category) {
        expect(IngredientBase.resolved(option)?.name, option, "the base of a chip")
    }
}

// every language reaches the same food
for (language, name, wanted) in [
    (.romanian, "brânză fondue", "cheese"), (.romanian, "ulei", "oil"), (.romanian, "lapte", "milk"), (.romanian, "cubuleți cartofi", "potatoes"),
    (.romanian, "tocată fin ceapă", "onion"), (.romanian, "usturoi", "garlic"), (.spanish, "dientes de ajo picados", "garlic"),
    (.spanish, "aceite de oliva virgen extra", "olive oil"), (.french, "pommes de terre", "potatoes"), (.german, "Knoblauch, gehackt", "garlic"),
    (.italian, "aglio tritato", "garlic"), (.portuguese, "alho picado", "garlic"), (.dutch, "knoflook", "garlic"), (.polish, "czosnek", "garlic"),
    (.swedish, "vitlök", "garlic"), (.finnish, "valkosipuli", "garlic"), (.czech, "česnek", "garlic"), (.turkish, "sarımsak", "garlic"),
    (.russian, "чеснок", "garlic"), (.ukrainian, "часник", "garlic"), (.japanese, "にんにく", "garlic"), (.korean, "다진 마늘", "garlic"),
    (.simplifiedChinese, "大蒜", "garlic"), (.traditionalChinese, "橄欖油", "olive oil"), (.thai, "กระเทียม", "garlic"), (.hindi, "लहसुन", "garlic"),
    (.vietnamese, "tỏi băm", "garlic"), (.indonesian, "bawang putih", "garlic"), (.danish, "hvidløg", "garlic"), (.norwegian, "hvitløk", "garlic"),
] as [(RecipeGenerationLanguage, String, String)] {
    expect(base(name, language), wanted, "\(language) \(name)")
}
for (language, table) in IngredientTranslations.tables {
    for food in Set(table.terms.map(\.english)).sorted() {
        guard let found = IngredientBase.resolved(food) else { expect(false, true, "\(food) has no base"); continue }
        expect(found.isKnown, true, "\(food) is in the tables and no list knows it")
        if IngredientTranslations.name(for: found.name, in: language) == nil { expect("none", food, "\(language) label for \(found.name)") }
    }
}

// a library in two languages
IngredientGraphMarkdown.libraryURL = URL(fileURLWithPath: CommandLine.arguments[1])
func recipe(_ stored: [String]) -> SavedRecipe {
    SavedRecipe(
        id: UUID(), title: "Recipe", framework: .bowls, createdAt: .now, updatedAt: .now, fileName: "none.md", isBlank: false,
        ingredientEntries: stored.map { GeneratedIngredient(name: $0) }
    )
}
func build(_ recipes: [SavedRecipe], _ language: RecipeGenerationLanguage = .english) -> IngredientGraphData {
    MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: recipes, language: language) }
}
let romanian = recipe(["brânză fondue", "ulei", "lapte", "oțet de mere", "cubuleți cartofi", "tocată fin ceapă"])
let powder = recipe(["garlic powder", "onion", "milk", "leftover cheese"])
let cloves = recipe(["garlic", "potatoes", "oiled ovenproof pan"])
let library = [romanian, powder, cloves]
let graph = build(library)
expect(Set(graph.nodes.map { $0.name.lowercased() }), ["cheese", "oil", "milk", "apple cider vinegar", "potatoes", "onion", "garlic"], "one node per food")
func node(_ name: String, in graph: IngredientGraphData) -> IngredientGraphNode? { graph.nodes.first { $0.name.lowercased() == name } }
expect(node("onion", in: graph)?.occurrenceCount, 2, "onion in both languages")
expect(node("onion", in: graph)?.label, "Onion", "an English label")
let spanish = build(library, .spanish)
expect(node("garlic", in: spanish)?.label, "Ajo", "a Spanish label")
expect(spanish.nodes.map(\.id).sorted(), graph.nodes.map(\.id).sorted(), "ids don't follow the language")
expect(graph.recipeIDs(writing: "garlic powder"), [powder.id], "recipes that write garlic powder")

// splitting and joining
let garlic = node("garlic", in: graph)!
expect(garlic.canSplit, true, "garlic has kinds")
expect(node("oil", in: graph)?.canSplit, false, "oil has one kind")
let split = graph.splitting([garlic.id])
expect(split.nodes.filter { $0.baseID == garlic.id }.map(\.label).sorted(), ["Garlic", "garlic powder"], "garlic's kinds")
expect(split.nodes.count, graph.nodes.count + 1, "only garlic split")
expect(split.nodes.contains { $0.id == garlic.id }, true, "plain garlic keeps its id")
expect(split.nodeIDsByRecipe[powder.id]?.contains(garlic.id), false, "the powder recipe leaves plain garlic")
expect(split.edges.allSatisfy { edge in Set(split.nodes.map(\.id)).isSuperset(of: [edge.sourceID, edge.targetID]) }, true, "links reach a node")
expect(split.nodes.contains(where: \.canSplit) && split.nodes.filter { $0.baseID != nil }.contains(where: \.canSplit), false, "a kind splits again")
expect(split.recipeCount, graph.recipeCount, "recipes in a split graph")
expect(graph.splitting([]), graph, "a joined graph")
expect(graph.splitting(["none", node("oil", in: graph)!.id]), graph, "nothing to split")
expect(graph.node(matching: "garlic powder")?.id, garlic.id, "a kind finds its base")

// the kinds leave from the node's own place, and come back to it
let size = CGSize(width: 1100, height: 800)
var before = IngredientGraphPhysics(graph: graph, size: size, seed: 7)
before.settle()
let burst = IngredientGraphPhysics(graph: split, size: size, keeping: before)
let start = before.position(of: garlic.id)!
for kind in split.nodes where kind.baseID == garlic.id {
    let point = burst.position(of: kind.id)!
    expect(hypot(point.x - start.x, point.y - start.y) < 20, true, "\(kind.name) starts at garlic")
}
let powderOnly = build([recipe(["garlic powder"]), recipe(["minced garlic", "granulated garlic"])])
if let base = powderOnly.nodes.first, base.canSplit {
    let kinds = powderOnly.splitting([base.id])
    var apart = IngredientGraphPhysics(graph: kinds, size: size, keeping: IngredientGraphPhysics(graph: powderOnly, size: size, seed: 3))
    apart.settle()
    let joined = IngredientGraphPhysics(graph: powderOnly, size: size, keeping: apart).position(of: base.id)!
    let xs = kinds.nodes.map { apart.position(of: $0.id)!.x }
    expect(joined.x > xs.min()! - 20 && joined.x < xs.max()! + 20, true, "a joined node starts among its kinds")
} else {
    expect(false, true, "garlic without a plain kind splits")
}

guard failures == 0 else {
    print("graph bases: \(failures) of \(checks) checks failed")
    exit(1)
}
print("graph bases: \(checks) checks passed")
SWIFT
# the tables are private to the app, and the test reads every row
sed 's/private static let tables/static let tables/; s/private struct T/struct T/' Models/IngredientTranslations.swift > "$out/IngredientTranslations.swift"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document|IngredientTranslations/") \
    "$out/IngredientTranslations.swift" \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test" "$out/library"
