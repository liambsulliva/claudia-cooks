#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let categories = IngredientCategory.allCases
let items = categories.flatMap { IngredientCatalog.options(for: $0) }
precondition(items.count == 141 && Set(items).count == 141, "the catalogue changed, so check the pairing table")

// the table names catalogue items only, and lists each pair once
var seenPairs = Set<String>()
var paired = Set<String>()
for (item, partners) in ClassicIngredientPairings.table {
    precondition(items.contains(item), "\(item) is not a catalogue item")
    for partner in partners {
        precondition(items.contains(partner), "\(partner) under \(item) is not a catalogue item")
        precondition(partner != item, "\(item) pairs with itself")
        let pair = [item, partner].sorted().joined(separator: " + ")
        precondition(seenPairs.insert(pair).inserted, "\(pair) is listed twice")
        precondition(ClassicIngredientPairings.pairs(IngredientNameKey.key(item), IngredientNameKey.key(partner)))
        precondition(ClassicIngredientPairings.pairs(IngredientNameKey.key(partner), IngredientNameKey.key(item)))
        paired.formUnion([item, partner])
    }
}
let unpaired = items.filter { !paired.contains($0) }
precondition(seenPairs.count == 436, "the table holds \(seenPairs.count) pairs")
precondition(unpaired == ["Shortening"], "items with no pairing changed: \(unpaired)")

func shelves(
    _ chosen: [IngredientCategory: [String]],
    capped: Set<IngredientCategory> = [],
    shown: [IngredientCategory] = categories
) -> [IngredientSuggestionShelf] {
    shown.map { category in
        IngredientSuggestionShelf(
            category: category,
            options: IngredientCatalog.options(for: category),
            chosen: chosen[category, default: []],
            isAtCap: capped.contains(category)
        )
    }
}

func names(_ suggestions: [IngredientSuggestion]) -> [String] {
    suggestions.map(\.option)
}

precondition(IngredientSuggestions.suggestions(for: shelves([:])).isEmpty, "nothing picked should suggest nothing")
precondition(IngredientSuggestions.suggestions(for: shelves([.fats: ["Shortening"]])).isEmpty)

// equal scores take each category's first chip before any second one
let forChicken = IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"]]))
precondition(
    names(forChicken) == ["Rice", "Mushrooms", "Garlic", "Paprika", "Lemon", "Chicken Broth"],
    "chicken suggests \(names(forChicken))"
)
precondition(forChicken.map(\.category) == [.carbs, .produce, .aromatics, .spices, .acids, .liquids])

// honey goes with both picks, then a category with no pick yet goes ahead of one that has a pick
let forChickenAndLemon = IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"], .acids: ["Lemon"]]))
precondition(
    names(forChickenAndLemon) == ["Honey", "Rice", "Kale", "Ricotta", "Garlic", "Paprika"],
    "chicken and lemon suggest \(names(forChickenAndLemon))"
)

// a chip paired with two picks outranks one paired with a single pick
let forLambAndChicken = names(IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken", "Lamb"]])))
precondition(forLambAndChicken.first == "Garlic", "two partners should lead: \(forLambAndChicken)")

// a picked suggestion leaves the list at once
let afterRice = names(IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"], .carbs: ["Rice"]])))
precondition(!afterRice.contains("Rice") && !afterRice.contains("Chicken"), "picked chips stay out: \(afterRice)")

// a full category offers nothing, and a full dish offers nothing at all
let cappedCarbs = IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"]], capped: [.carbs]))
precondition(!cappedCarbs.contains { $0.category == .carbs } && cappedCarbs.count == 6)
precondition(IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"]], capped: Set(categories))).isEmpty)

// a hidden category is never suggested
let withoutLiquids = IngredientSuggestions.suggestions(
    for: shelves([.protein: ["Chicken"]], shown: categories.filter { $0 != .liquids })
)
precondition(!withoutLiquids.contains { $0.category == .liquids })

// name folding takes the longest catalogue item in the name, then the last one
let folding = IngredientPairings(recipes: [], catalogue: items)
let folded = [
    "boneless chicken thighs": "chicken", "Chicken Broth": "chicken broth", "low-sodium chicken broth": "chicken broth",
    "rice noodles": "noodle", "Rice Vinegar": "rice vinegar", "fresh garlic cloves": "garlic",
    "Jalapeños": "jalapeno", "cherry tomatoes": "tomato", "gochujang": "gochujang", "extra virgin olive oil": "olive oil",
    "red bell peppers": "bell pepper", "": "",
]
for (name, key) in folded {
    precondition(folding.key(for: name) == key, "\(name) folds to \(folding.key(for: name))")
}

// one shared recipe says nothing, so the classic table still decides
let thin = IngredientPairings(recipes: [["chicken thighs", "beets", "kale"]], catalogue: items)
precondition(thin.sharedRecipes("chicken", "beet") == 1)
precondition(
    IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"]]), library: thin) == forChicken,
    "a single recipe changed the suggestions"
)

// from the second shared recipe on, saved recipes lead, most shared first
let library = IngredientPairings(
    recipes: [
        ["chicken thighs", "beets", "kale", "salt"],
        ["Chicken", "roasted beets", "Kale", "feta"],
        ["chicken breast", "Beets", "quinoa"],
        ["salmon", "beets"],
    ],
    catalogue: items
)
precondition(library.sharedRecipes("chicken", "beet") == 3 && library.sharedRecipes("chicken", "kale") == 2)
let fromLibrary = IngredientSuggestions.suggestions(for: shelves([.protein: ["Chicken"]]), library: library)
precondition(
    names(fromLibrary) == ["Beets", "Kale", "Rice", "Garlic", "Paprika", "Lemon"],
    "saved recipes suggest \(names(fromLibrary))"
)

// a typed item counts as a pick under the catalogue item it names
let typed = IngredientSuggestions.suggestions(for: shelves([.protein: ["grilled chicken thighs"]]), library: library)
precondition(typed == fromLibrary, "a typed chicken item suggests \(names(typed))")
let typedOnly = IngredientPairings(recipes: [["gochujang", "tofu"], ["Gochujang", "firm tofu"]], catalogue: items)
precondition(
    names(IngredientSuggestions.suggestions(for: shelves([.enhancers: ["gochujang"]]), library: typedOnly)) == ["Tofu"]
)

// the limits and exclusions hold for any selection
var state: UInt64 = 0x9E37_79B9_7F4A_7C15
func next(_ bound: Int) -> Int {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Int((state >> 33) % UInt64(bound))
}
var cases = 0
var suggested = 0
for _ in 0..<4000 {
    var chosen: [IngredientCategory: [String]] = [:]
    for _ in 0..<next(9) {
        let category = categories[next(categories.count)]
        let options = IngredientCatalog.options(for: category)
        chosen[category, default: []].append(options[next(options.count)])
    }
    let capped = Set(categories.filter { _ in next(5) == 0 })
    let result = IngredientSuggestions.suggestions(
        for: shelves(chosen, capped: capped),
        library: next(2) == 0 ? library : IngredientPairings()
    )
    let chosenNames = Set(chosen.values.joined())
    precondition(result.count <= IngredientSuggestions.totalLimit)
    precondition(chosenNames.isEmpty ? result.isEmpty : true)
    for category in categories {
        let inCategory = result.filter { $0.category == category }
        precondition(inCategory.count <= IngredientSuggestions.perCategoryLimit)
        precondition(inCategory.isEmpty || !capped.contains(category), "a capped category got a suggestion")
        precondition(inCategory.allSatisfy { IngredientCatalog.options(for: category).contains($0.option) })
    }
    precondition(result.allSatisfy { !chosenNames.contains($0.option) }, "a picked chip was suggested")
    precondition(Set(result.map { "\($0.category) \($0.option)" }).count == result.count)
    cases += 1
    suggested += result.count
}

print("Pairs \(seenPairs.count) over \(paired.count) of \(items.count) items, \(cases) selections, \(suggested) suggestions")

// another name for an ingredient counts as that ingredient, so green onions never count as onions
let scallionLibrary = IngredientPairings(recipes: [["scallions", "tofu"], ["scallions", "tofu"], ["onion", "beef"]], catalogue: items)
for (name, wanted) in [("green onions", "scallion"), ("prawns", "shrimp"), ("aubergine", "eggplant"), ("rice noodles", "noodle"), ("dragon fruit", "dragon fruit")] {
    precondition(scallionLibrary.key(for: name) == wanted, "\(name) gives \(scallionLibrary.key(for: name))")
}
precondition(scallionLibrary.sharedRecipes(scallionLibrary.key(for: "green onions"), "tofu") == 2)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
