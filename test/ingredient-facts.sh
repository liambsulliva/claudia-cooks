#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/facts.json" <<'JSON'
{
  "version": 1,
  "ingredients": {
    "chicken": {
      "name": "Chicken", "flavour": "Mild and savoury.", "storage": "Keep it cold and covered.",
      "prep": "Pat it dry before searing.",
      "per100g": {"kcal": 165, "protein": 31, "carbs": 0, "fat": 3.6},
      "gramsPerCup": 140, "fridgeDays": 2,
      "sources": {"nutrition": "Fixture table", "fridgeDays": "Fixture chart"}
    },
    "garlic": {
      "name": "Garlic", "flavour": "Sharp raw, sweet when cooked.", "storage": "Keep it dry and in the dark.",
      "prep": "Crush the clove to loosen the skin.",
      "per100g": null, "gramsPerCup": null, "fridgeDays": null,
      "sources": {"nutrition": "", "fridgeDays": ""}
    },
    "jalapeno": {
      "name": "Jalapeño", "flavour": "Grassy heat.", "storage": "Keep it in the crisper.", "prep": "Seed it for less heat.",
      "per100g": {"kcal": 29, "protein": 0.9, "carbs": 6.5, "fat": 0.4}, "gramsPerCup": 90, "fridgeDays": 7,
      "sources": {"nutrition": "Fixture table", "fridgeDays": "Fixture chart"}
    },
    "olive oil": {"name": "Olive Oil", "storage": "This record has no flavour or prep line."},
    "lemon": "not a record"
  }
}
JSON
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let fixtureURL = URL(fileURLWithPath: CommandLine.arguments[1])

// a file loads once into typed records, and a broken record costs only itself
let file = IngredientFactsFile(url: fixtureURL)
precondition(file.count == 3, "the fixture gave \(file.count) records")
let chicken = file.facts(forKey: "chicken")!
precondition(chicken.name == "Chicken" && chicken.flavour == "Mild and savoury." && chicken.prep == "Pat it dry before searing.")
precondition(chicken.per100g == IngredientFacts.Nutrition(kcal: 165, protein: 31, carbs: 0, fat: 3.6))
precondition(chicken.gramsPerCup == 140 && chicken.fridgeDays == 2)
precondition(chicken.sources?.nutrition == "Fixture table" && chicken.sources?.fridgeDays == "Fixture chart")
let garlic = file.facts(forKey: "garlic")!
precondition(garlic.per100g == nil && garlic.gramsPerCup == nil && garlic.fridgeDays == nil)
precondition(file.facts(forKey: "olive oil") == nil && file.facts(forKey: "lemon") == nil)

// a missing, unreadable or newer file is no facts at all
precondition(IngredientFactsFile(url: nil).count == 0)
precondition(IngredientFactsFile(url: fixtureURL.appendingPathExtension("missing")).count == 0)
precondition(IngredientFactsFile(data: Data("{".utf8)).count == 0)
precondition(IngredientFactsFile(data: Data(#"{"version": 2, "ingredients": {}}"#.utf8)).count == 0)
precondition(IngredientFactsFile(data: Data(#"{"version": 1}"#.utf8)).count == 0)
precondition(IngredientFactsLibrary.shared.facts(for: "Chicken") == nil, "a script has no bundled file")

// the lookup takes a name as any view has it, and a record covers every variant of its item
let library = IngredientFactsLibrary(sources: [file])
for name in ["Chicken", "chicken", "  CHICKEN ", "Chicken · Thigh", "Chicken · Whole"] {
    precondition(library.facts(for: name) == chicken, "\(name) found no record")
}
precondition(library.facts(for: "Jalapeño")?.name == "Jalapeño" && library.facts(for: "jalapenos")?.name == "Jalapeño")
for name in ["", "   ", "Tofu", "chicken thighs", "Chicken Broth", "gochujang", "Olive Oil"] {
    precondition(library.facts(for: name) == nil, "\(name) should have no facts")
}

// a second source fills in what the file lacks and never replaces a file record
struct TypedRecords: IngredientFactsSource {
    func facts(forKey key: String) -> IngredientFacts? {
        guard ["gochujang", "chicken"].contains(key) else { return nil }
        return IngredientFacts(name: "From the second source", flavour: "f", storage: "s", prep: "p")
    }
}
library.addSource(TypedRecords())
precondition(library.facts(for: "Gochujang")?.name == "From the second source")
precondition(library.facts(for: "Chicken") == chicken && library.facts(for: "Tofu") == nil)
precondition(IngredientFactsLibrary().facts(for: "Chicken") == nil)

// the inspector holds what any view asked to see
let inspector = IngredientInspector()
inspector.inspect("Chicken · Thigh", category: .protein)
precondition(inspector.inspected == InspectedIngredient(name: "Chicken · Thigh", category: .protein))
inspector.close()
precondition(inspector.inspected == nil)

let shelves = IngredientCategory.allCases.map { category in
    (category: category, options: IngredientCatalog.defaultOptionGroups(for: category).flatMap(\.options))
}
let catalogue = shelves.flatMap(\.options)
let bowl = UUID(), roast = UUID(), salad = UUID(), stew = UUID()
let namesByRecipe: [UUID: Set<String>] = [
    bowl: ["chicken thighs", "jasmine rice", "garlic cloves", "gochujang"],
    roast: ["chicken", "garlic", "lemon", "gochujang paste"],
    salad: ["chicken broth", "rice vinegar", "kale"],
    stew: ["beef", "red wine", "garlic"],
]
let inspection = IngredientInspection(
    catalogue: shelves,
    library: IngredientPairings(recipes: Array(namesByRecipe.values), catalogue: catalogue)
)

// a selection, a typed item and a name from a recipe each find their catalogue item
let thigh = inspection.identity(of: "Chicken · Thigh", category: .protein)
precondition(thigh == IngredientIdentity(name: "Chicken", key: "chicken", category: .protein, catalogueOption: "Chicken", variant: "Thigh"))
precondition(inspection.identity(of: "jalapeños").catalogueOption == "Jalapeño")
precondition(inspection.identity(of: "Garlic").category == .aromatics)
let typedThighs = inspection.identity(of: "chicken thighs", category: .protein)
precondition(typedThighs == IngredientIdentity(name: "chicken thighs", key: "chicken", category: .protein, catalogueOption: nil, variant: nil))
let gochujang = inspection.identity(of: "Gochujang", category: .enhancers)
precondition(gochujang.key == "gochujang" && gochujang.catalogueOption == nil && gochujang.category == .enhancers)
precondition(inspection.identity(of: "dragon fruit").category == nil)

// in this recipe, the ingredient's own lines with their amounts
let ingredients = [
    GeneratedIngredient(quantity: "1 lb", name: "boneless chicken thighs"),
    GeneratedIngredient(quantity: "2 cups", name: "chicken broth"),
    GeneratedIngredient(quantity: " ", name: "rice vinegar"),
    GeneratedIngredient(quantity: "1 cup", name: "jasmine rice"),
    GeneratedIngredient(quantity: "2 tbsp", name: "gochujang paste"),
    GeneratedIngredient(name: "garlic cloves"),
]
precondition(inspection.recipeLines(for: thigh, in: ingredients) == [IngredientRecipeLine(amount: "1 lb", name: "boneless chicken thighs")])
precondition(inspection.recipeLines(for: typedThighs, in: ingredients).map(\.name) == ["boneless chicken thighs"])
precondition(inspection.recipeLines(for: inspection.identity(of: "Rice"), in: ingredients) == [IngredientRecipeLine(amount: "1 cup", name: "jasmine rice")])
precondition(inspection.recipeLines(for: inspection.identity(of: "Chicken Broth"), in: ingredients).map(\.amount) == ["2 cups"])
precondition(inspection.recipeLines(for: inspection.identity(of: "Rice Vinegar"), in: ingredients) == [IngredientRecipeLine(amount: nil, name: "rice vinegar")])
precondition(inspection.recipeLines(for: gochujang, in: ingredients).map(\.amount) == ["2 tbsp"])
precondition(inspection.recipeLines(for: inspection.identity(of: "Garlic"), in: ingredients) == [IngredientRecipeLine(amount: nil, name: "garlic cloves")])
precondition(inspection.recipeLines(for: inspection.identity(of: "Tofu"), in: ingredients).isEmpty)
precondition(inspection.recipeLines(for: thigh, in: []).isEmpty)

// the steps that mention it, numbered as the recipe numbers them
let steps = [
    "Pat the chicken thighs dry and season them.",
    "Simmer the rice in the chicken broth until tender.",
    "Whisk the gochujang with the rice vinegar.",
    "Sear the CHICKEN, then add the garlic.",
    "Serve.",
]
precondition(inspection.steps(mentioning: thigh, in: steps).map(\.number) == [1, 4])
precondition(inspection.steps(mentioning: thigh, in: steps).first?.text == steps[0])
precondition(inspection.steps(mentioning: inspection.identity(of: "Chicken Broth"), in: steps).map(\.number) == [2])
precondition(inspection.steps(mentioning: inspection.identity(of: "Rice"), in: steps).map(\.number) == [2])
precondition(inspection.steps(mentioning: inspection.identity(of: "Rice Vinegar"), in: steps).map(\.number) == [3])
precondition(inspection.steps(mentioning: gochujang, in: steps).map(\.number) == [3])
precondition(inspection.steps(mentioning: inspection.identity(of: "Garlic"), in: steps).map(\.number) == [4])
precondition(inspection.steps(mentioning: inspection.identity(of: "Tofu"), in: steps).isEmpty)

// in your recipes, the saved recipes that contain it
precondition(inspection.recipeIDs(containing: thigh, namesByRecipe: namesByRecipe) == [bowl, roast])
precondition(inspection.recipeIDs(containing: typedThighs, namesByRecipe: namesByRecipe) == [bowl, roast])
precondition(inspection.recipeIDs(containing: inspection.identity(of: "Garlic"), namesByRecipe: namesByRecipe) == [bowl, roast, stew])
precondition(inspection.recipeIDs(containing: inspection.identity(of: "Rice"), namesByRecipe: namesByRecipe) == [bowl])
precondition(inspection.recipeIDs(containing: inspection.identity(of: "Chicken Broth"), namesByRecipe: namesByRecipe) == [salad])
precondition(inspection.recipeIDs(containing: gochujang, namesByRecipe: namesByRecipe) == [bowl, roast])
precondition(inspection.recipeIDs(containing: inspection.identity(of: "Tofu"), namesByRecipe: namesByRecipe).isEmpty)
precondition(inspection.recipeIDs(containing: inspection.identity(of: ""), namesByRecipe: namesByRecipe).isEmpty)

// goes well with, pairs from two or more saved recipes ahead of the classic table
let partners = inspection.partners(of: thigh)
precondition(partners.first == IngredientPartner(category: .aromatics, option: "Garlic", sharedRecipes: 2), "\(partners)")
precondition(partners.count == IngredientInspection.partnerLimit && !partners.contains { $0.option == "Chicken" })
precondition(partners.dropFirst().allSatisfy { $0.sharedRecipes == 0 })
precondition(
    partners.dropFirst().map(\.option) == ["Rice", "Mushrooms", "Paprika", "Thyme", "Lemon", "Chicken Broth", "White Wine"],
    "\(partners.map(\.option))"
)
precondition(inspection.partners(of: gochujang).isEmpty && inspection.partners(of: inspection.identity(of: "Shortening")).isEmpty)

// fridge durations stay in days up to 60 days and round to whole months above 60 days
precondition(IngredientFacts.formattedFridgeDuration(1) == "1 day")
precondition(IngredientFacts.formattedFridgeDuration(1.5) == "1.5 days")
precondition(IngredientFacts.formattedFridgeDuration(2) == "2 days")
precondition(IngredientFacts.formattedFridgeDuration(30) == "30 days")
precondition(IngredientFacts.formattedFridgeDuration(60) == "60 days")
precondition(IngredientFacts.formattedFridgeDuration(61) == "2 months")
precondition(IngredientFacts.formattedFridgeDuration(90) == "3 months")
precondition(IngredientFacts.formattedFridgeDuration(120) == "4 months")
precondition(IngredientFacts.formattedFridgeDuration(180) == "6 months")
precondition(IngredientFacts.formattedFridgeDuration(365) == "12 months")
precondition(IngredientFacts.formattedFridgeDuration(540) == "18 months")
precondition(IngredientFacts.formattedFridgeDuration(730) == "24 months")

print("Facts 3 of 5 fixture records, fridge duration formatting, lookups for lines, steps, saved recipes and \(partners.count) partners pass")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test" "$out/facts.json"
