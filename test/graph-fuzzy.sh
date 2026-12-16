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

// the ingredient line keeps every word of the name, whatever the variant
for (quantity, name, variant, wanted) in [
    ("2 cups", "butternut squash", "roasted", "2 cups roasted butternut squash"),
    (nil, "roasted butternut squash", "roasted", "roasted butternut squash"),
    (nil, "buttermilk", "cold", "cold buttermilk"),
    (nil, "watermelon", "cubed", "cubed watermelon"),
    (nil, "butter", "unsalted", "unsalted butter"),
    ("1 can", "tomato sauce", "canned", "1 can canned tomato sauce"),
    ("1 lb", "boneless chicken thighs", "thigh", "1 lb boneless chicken thighs"),
    ("2", "Chicken", "Breast", "2 chicken breasts"),
    (nil, "chicken", "chicken breast", "chicken breasts"),
    (nil, "chicken broth", "low-sodium", "low-sodium chicken broth"),
    (nil, "beef", "ground", "ground beef"),
    (nil, "Pork", "Belly (incl. Bacon)", "pork belly"),
    (nil, "rice", "Jasmine", "jasmine rice"),
    (nil, "jasmine rice", "Jasmine", "jasmine rice"),
    (nil, "tomatoes", "Roma", "roma tomatoes"),
    (nil, "olive oil", "Extra Virgin", "extra virgin olive oil"),
    (nil, "extra virgin olive oil", "Extra Virgin", "extra virgin olive oil"),
    (nil, "garlic", "cloves", "garlic cloves"),
    (nil, "Dragon Fruit", nil, "Dragon Fruit"),
    (nil, "  ", "fresh", ""),
] as [(String?, String, String?, String)] {
    expect(GeneratedIngredient(quantity: quantity, name: name, variant: variant).displayLine, wanted, "line for \(name)")
}

// categories come from whole words, and an unknown name has none
for (name, wanted) in [
    ("buttermilk", nil), ("watermelon", nil), ("butternut squash", nil), ("peppermint", nil), ("limeade", nil),
    ("sugar", nil), ("dragon fruit", nil),
    ("tomato", .produce), ("cherry tomatoes", .produce), ("carrot", .produce), ("eggplant", .produce), ("egg", .protein),
    ("egg noodles", .carbs), ("2 large eggs", .protein), ("potato", .carbs), ("unsalted butter", .fats),
    ("peanut butter", .enhancers), ("butter lettuce", .produce), ("green beans", .produce), ("black beans", .protein),
    ("chicken stock", .liquids), ("chicken thighs", .protein), ("red wine vinegar", .acids), ("red wine", .liquids),
    ("rice vinegar", .acids), ("rice noodles", .carbs), ("walnut oil", .fats), ("jalapenos", .aromatics),
    ("feta cheese", .dairy), ("scallions", .aromatics), ("green onions", .aromatics), ("lemon juice", .acids),
    ("water", .liquids), ("water chestnuts", .produce), ("ground cumin", .spices), ("mozarella", .dairy),
    ("Chicken · Thigh", .protein),
] as [(String, IngredientCategory?)] {
    expect(RecipeMarkdownIngredientsParser.catalogCategory(for: name), wanted, "category of \(name)")
}
for category in IngredientCategory.allCases {
    for option in IngredientCatalog.options(for: category) {
        expect(RecipeMarkdownIngredientsParser.catalogCategory(for: option), category, "category of \(option)")
    }
}

let index = IngredientCatalogIndex.current

// spellings, prep, pack sizes and plurals share a key
let families = [
    ["tomatoes", "Tomato", "cherry tomatoes", "diced tomatoes", "roma tomato", "tomatoes, chopped", "canned crushed tomatoes", "fire-roasted tomatoes"],
    ["garlic", "garlic cloves", "minced garlic", "cloves garlic", "clove of garlic", "garlic, finely minced", "roasted garlic"],
    ["scallions", "green onions", "spring onion", "thinly sliced scallions"],
    ["onion", "red onion", "yellow onions, diced", "red or yellow onion"],
    ["chickpeas", "garbanzo beans", "chickpeas (drained and rinsed)"],
    ["chicken thighs", "boneless, skinless chicken thighs", "bone-in chicken thigh"],
    ["jalapeño", "jalapenos", "jalapeño pepper, seeded"],
    ["bell pepper", "red bell peppers", "green bell pepper"],
    ["olive oil", "extra-virgin olive oil", "olive oil, divided"],
    ["chicken broth", "chicken stock", "low-sodium chicken broth"],
    ["black pepper", "freshly ground black pepper", "pepper"],
    ["salt", "kosher salt", "sea salt to taste"],
    ["parmesan", "grated parmesan cheese", "parmesean"],
    ["mozzarella", "mozarella", "shredded mozzarella cheese"],
    ["yogurt", "yoghurt"], ["chiles", "chilies", "chilli"], ["basil", "fresh basil leaves"],
    ["cumin", "ground cumin"], ["water", "warm water"], ["egg", "large eggs", "eggs, beaten"],
    ["lemon juice", "freshly squeezed lemon juice", "juice of 1 lemon"],
    ["half and half"], ["cremini mushrooms", "button mushrooms"], ["shrimp", "prawns", "large shrimp, peeled and deveined"],
]
let familyKeys = families.map { names in
    let keys = Set(names.map(index.key(for:)))
    expect(keys.count, 1, "keys of \(names) \(keys)")
    return keys.first!
}
expect(Set(familyKeys).count, families.count, "two families share a key")

// foods that only look alike stay apart
for names in [
    ["tomato", "tomato paste", "tomato sauce", "sun-dried tomatoes", "tomato juice"],
    ["garlic", "garlic powder", "cloves", "ground cloves"],
    ["butter", "buttermilk", "butternut squash", "peanut butter", "butter lettuce"],
    ["water", "watermelon", "coconut water"],
    ["egg", "eggplant", "egg noodles", "egg yolks"],
    ["rice", "jasmine rice", "rice vinegar", "rice noodles", "rice flour"],
    ["beef", "ground beef", "beef broth"], ["chicken", "chicken breast", "chicken thighs", "chicken broth"],
    ["onion", "scallions", "shallot", "onion powder"], ["ginger", "ground ginger"],
    ["basil", "dried basil", "thai basil"], ["lemon", "lemon juice", "lemongrass", "lemon zest"],
    ["lime", "lime leaves"], ["bell pepper", "black pepper", "red pepper flakes", "peppers"],
    ["potato", "sweet potato"], ["flour", "almond flour", "whole wheat flour", "flour tortillas"],
    ["sugar", "brown sugar"], ["milk", "coconut milk", "condensed milk"], ["cream", "sour cream", "cream cheese"],
    ["beans", "green beans", "black beans"], ["coriander", "cilantro"], ["mustard", "custard"],
    ["corn", "baby corn", "cornstarch"], ["paprika", "smoked paprika"], ["turmeric", "turmeric root"],
    ["scallions", "scallops"], ["cherries", "cherry tomatoes"],
] {
    let keys = names.map(index.key(for:))
    expect(Set(keys).count, names.count, "false merge in \(names) \(keys)")
}

// amounts and notes come off a line
for (line, wanted) in [
    ("1 1/2 cups all-purpose flour", ["all-purpose flour"]), ("2½ cups water", ["water"]), ("2-3 carrots", ["carrots"]),
    ("2 to 3 cloves garlic, minced", ["garlic"]), ("500g beef", ["beef"]), ("1 lb. ground beef", ["ground beef"]),
    ("1 (15 oz) can black beans, drained", ["black beans"]), ("1 tsp ground cloves", ["ground cloves"]),
    ("a pinch of salt", ["salt"]), ("Salt and pepper to taste", ["Salt", "pepper"]), ("5 cloves", ["cloves"]),
    ("Kosher salt & freshly ground black pepper", ["Kosher salt", "freshly ground black pepper"]), ("basil", ["basil"]),
    ("bone-in chicken thighs", ["bone-in chicken thighs"]), ("", []),
    // a segment that only says how the food is cut or kept is no name
    ("1.5 lb bone-in, skin-on chicken thighs", ["skin-on chicken thighs"]), ("4 bone-in or thick-cut pork chops", ["thick-cut pork chops"]),
    ("2 peeled and cut into 1-inch pieces carrots", ["carrots"]), ("1 lb peeled and cut into 1-inch pieces taro", ["taro"]),
    ("2 lbs lamb shoulder, cut into 2-inch chunks", ["lamb shoulder"]), ("1 head cut into florets broccoli", ["broccoli"]),
    ("2 lbs sliced 1/8 in yukon gold potatoes", ["yukon gold potatoes"]), ("2 large 1 in cubes sweet potato", ["sweet potato"]),
    ("2 medium 1/2 in slices zucchini", ["zucchini"]), ("1 optional, for garnish parsley", ["parsley"]),
    ("bone-in", []), ("peeled and", []), ("3 large, peeled", []), ("1 cup half and half", ["half and half"]), ("2 cups greens", ["greens"]),
    // a bare cut gives way to the food it came from
    ("3 lbs breast, cubed chicken", ["cubed chicken"]), ("1 lb shoulder, cubed lamb", ["cubed lamb"]),
    ("100 g leaves and stems, chopped chard", ["chopped chard"]), ("2 breasts, tossed in hot sauce", ["breasts"]),
    ("2 tsp cloves, ground", ["cloves"]), ("chicken, breast", ["chicken"]),
    ("4 flour or corn tortillas", ["flour tortillas"]), ("2 lbs fusilli or penne pasta", ["fusilli pasta"]), ("2 cups rice or egg noodles", ["rice"]),
] as [(String, [String])] {
    expect(RecipeMarkdownIngredientsParser.ingredientNames(inLine: line), wanted, "names in \(line)")
}

// the graph reads the saved page ahead of the stored entries
let library = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
IngredientGraphMarkdown.libraryURL = library

func recipe(_ file: String, stored: [String] = [], blank: Bool = false) -> SavedRecipe {
    SavedRecipe(
        id: UUID(), title: "Recipe", framework: .bowls, createdAt: .now, updatedAt: .now, fileName: file, isBlank: blank,
        ingredientEntries: stored.map { GeneratedIngredient(name: $0) }
    )
}
func write(_ recipe: SavedRecipe, _ lines: [String]) throws {
    let body = "# Recipe\n\n## Ingredients\n\n" + lines.joined(separator: "\n") + "\n\n## Steps\n\n1. Add the saffron.\n- Stir in the vodka.\n"
    try RecipeMarkdownFrontmatter.document(for: recipe, body: body)
        .write(to: library.appendingPathComponent(recipe.fileName), atomically: true, encoding: .utf8)
}
func build(_ recipes: [SavedRecipe]) -> IngredientGraphData {
    MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: recipes) }
}
func names(_ graph: IngredientGraphData) -> Set<String> { Set(graph.nodes.map(\.name)) }

let pasta = recipe("pasta.md", stored: ["beef", "anchovies"])
let salad = recipe("salad.md", stored: ["tofu"])
let stew = recipe("stew.md", stored: ["roma tomato", "minced garlic", "dragon fruit"])
try write(pasta, ["- 2 cups cherry tomatoes, halved", "- 1 \\(14 oz\\) can diced tomatoes", "* **4** garlic cloves", "- [ ] 1 lb rice noodles"])
try write(salad, ["- 1 cup buttermilk", "- 3 cups watermelon", "- 2 tbsp unsalted butter"])
let graph = build([pasta, salad, stew])
expect(
    names(graph),
    ["Tomatoes", "Garlic", "Noodles", "buttermilk", "watermelon", "Butter", "dragon fruit"], "node names"
)
let tomatoes = graph.nodes.first { $0.name == "Tomatoes" }!
expect(tomatoes.id, "tomatoes", "merged id")
expect(tomatoes.occurrenceCount, 2, "two tomato lines in one recipe count once")
expect(graph.nodeIDsByRecipe[pasta.id], ["tomatoes", "garlic", "noodles"], "pasta's nodes")
expect(graph.edges.first { Set([$0.sourceID, $0.targetID]) == ["tomatoes", "garlic"] }?.recipeCount, 2, "merged link")
expect(graph.edges.contains { $0.sourceID == $0.targetID }, false, "a node links to itself")
expect(graph.node(matching: "cherry tomatoes")?.id, "tomatoes", "a merged spelling finds its node")
expect(graph.node(matching: "minced garlic")?.id, "garlic", "a merged spelling finds its node")

// an unknown ingredient has no category and still gets a place on the canvas
for name in ["buttermilk", "watermelon", "dragon fruit"] {
    expect(graph.nodes.first { $0.name == name }!.category, nil, "\(name) has a colour")
}
expect(graph.visibleCategories, [.carbs, .produce, .fats, .aromatics], "legend")
expect(Set(IngredientGraphPhysics(graph: graph, size: CGSize(width: 900, height: 700)).positions.keys), Set(graph.nodes.map(\.id)), "placed nodes")

// an edited page rebuilds the graph although the recipe's own record is unchanged
let builds = IngredientGraphBuilder.buildCount
expect(build([pasta, salad, stew]), graph, "an unchanged library")
expect(IngredientGraphBuilder.buildCount, builds, "builds for an unchanged library")
try write(salad, ["- 1 cucumber"])
expect(names(build([pasta, salad, stew])).contains("Cucumber"), true, "an edited page")
expect(names(build([pasta, salad, stew])).contains("buttermilk"), false, "a dropped line")

// a page without ingredients, a missing page and another recipe's page leave the stored entries in place
try write(salad, [])
expect(names(build([salad])), ["Tofu"], "an empty section")
try FileManager.default.removeItem(at: library.appendingPathComponent("salad.md"))
expect(names(build([salad])), ["Tofu"], "a missing page")
expect(names(build([recipe("pasta.md", stored: ["kale"])])), ["Kale"], "another recipe's page")
expect(build([recipe("pasta.md", stored: ["kale"], blank: true)]), .empty, "a blank recipe")

// a page with no metadata is an older file and still counts
try "# Old\n\n## Ingredients\n- 2 leeks\n".write(to: library.appendingPathComponent("old.md"), atomically: true, encoding: .utf8)
expect(names(build([recipe("old.md")])), ["Leeks"], "an older file")

// a kind or a cut of a catalogue item is that item's node, even when the library spells it one way
func nodeNames(_ lines: [String]) -> Set<String> { names(build([recipe("none.md", stored: lines)])) }
for (line, wanted) in [
    ("chicken breast", "Chicken"), ("boneless, skinless chicken thighs", "Chicken"), ("breast", "Chicken"), ("2 thighs", "Chicken"),
    ("drumsticks", "Chicken"), ("boneless skinless breasts", "Chicken"), ("duck breasts", "Duck"), ("beef short ribs", "Beef"),
    ("minced garlic", "Garlic"), ("thick sourdough bread", "Bread"), ("white rice", "Rice"), ("shredded cabbage", "Cabbage"),
    ("broccoli florets", "Broccoli"), ("dried noodles", "Noodles"), ("dry white wine", "White Wine"), ("green onions", "Scallions"),
    ("chicken stock", "Chicken Broth"),
    // these are other foods, or ones the catalogue doesn't list
    ("rice milk", "rice milk"), ("rice flour", "rice flour"), ("chicken sausage", "chicken sausage"), ("garlic powder", "garlic powder"),
    ("sliced almonds", "sliced almonds"), ("sliced celery stalks", "sliced celery stalks"), ("salt", "salt"), ("half and half", "half and half"),
] {
    expect(nodeNames([line]), [wanted], "the node of \(line)")
}
expect(nodeNames(["bone-in", "peeled and", "diced", "kale"]), ["Kale"], "prep words became a node")
let parts = recipe("none.md", stored: ["chicken breast", "chicken thighs", "minced garlic", "garlic cloves", "lime"])
let wings = recipe("none.md", stored: ["chicken wings", "green onions", "gochujang paste"])
let folded = build([parts, wings])
expect(names(folded), ["Chicken", "Garlic", "Lime", "Scallions", "gochujang paste"], "folded nodes")
expect(folded.nodes.first { $0.name == "Chicken" }?.occurrenceCount, 2, "two cuts in one recipe count once")
expect(folded.nodes.first { $0.name == "Garlic" }?.occurrenceCount, 1, "two spellings in one recipe count once")
expect(folded.edges.contains { $0.sourceID == $0.targetID }, false, "a folded node links to itself")
expect(folded.edges.count, 6, "folded links")
expect(build([recipe("none.md", stored: ["sliced almonds"]), recipe("none.md", stored: ["almonds"])]).nodes.map(\.name), ["almonds"], "an unlisted food")
for (name, wanted) in [
    ("Chicken · Breast", "Chicken"), ("boneless chicken thighs", "Chicken"), ("thighs", "Chicken"), ("green onions", "Scallions"),
    ("spring onion", "Scallions"), ("Gochujang", "gochujang paste"), ("chicken broth", nil), ("rice", nil), ("onion", nil), ("paste", "gochujang paste"),
] as [(String, String?)] {
    expect(folded.node(matching: name, catalogue: IngredientCategory.allCases.flatMap(IngredientCatalog.options))?.name, wanted, "the node for \(name)")
}
// the modal finds the recipes under the catalogue's name for a food typed another way
let shelves = IngredientCategory.allCases.map { (category: $0, options: IngredientCatalog.options(for: $0)) }
let inspection = IngredientInspection(
    catalogue: shelves,
    library: IngredientPairings(recipes: Array(folded.nodeIDsByRecipe.values), catalogue: shelves.flatMap(\.options))
)
for (name, wanted) in [
    ("chicken breast", [parts.id, wings.id]), ("green onions", [wings.id]), ("onion", []), ("dragon fruit", []), ("gochujang", [wings.id]),
] as [(String, Set<UUID>)] {
    expect(inspection.recipeIDs(containing: inspection.identity(of: name), namesByRecipe: folded.nodeIDsByRecipe), wanted, "recipes with \(name)")
}
expect(build([recipe("none.md", stored: ["rice milk"])]).node(matching: "rice"), nil, "rice finds rice milk")

// a large library builds on the main thread
let large = (0..<300).map { recipe("large-\($0).md") }
for (number, recipe) in large.enumerated() {
    try write(recipe, (0..<12).map { "- \($0 + 1) cups \(families[(number + $0) % families.count][0]), chopped" })
}
let clock = ContinuousClock()
let cold = clock.measure { _ = build(large) }
let warm = clock.measure { _ = build(large) }
guard failures == 0 else {
    print("graph fuzzy: \(failures) of \(checks) checks failed")
    exit(1)
}
print("graph fuzzy: \(checks) checks passed, 300 recipes build in \(cold), then \(warm) unchanged")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test" "$out/library"
