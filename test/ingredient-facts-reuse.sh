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
      "name": "Chicken",
      "flavour": "Mild and savoury.",
      "storage": "Keep cold and covered on the bottom shelf.",
      "prep": "Pat dry before searing for crisp skin.",
      "per100g": {"kcal": 165, "protein": 31, "carbs": 0, "fat": 3.6},
      "gramsPerCup": 140,
      "fridgeDays": 2,
      "sources": {"nutrition": "USDA FDC", "fridgeDays": "USDA FoodKeeper"}
    },
    "rice": {
      "name": "Rice",
      "flavour": "Clean and mildly nutty.",
      "storage": "Keep dry in a sealed jar.",
      "prep": "Rinse until the water runs clear.",
      "per100g": {"kcal": 360, "protein": 7, "carbs": 80, "fat": 0.6},
      "gramsPerCup": 185,
      "fridgeDays": 4,
      "sources": {"nutrition": "USDA FDC", "fridgeDays": "USDA FoodKeeper"}
    },
    "olive oil": {
      "name": "Olive Oil",
      "flavour": "Fruity and peppery.",
      "storage": "Store away from heat and light.",
      "prep": "Warm gently without smoking.",
      "per100g": {"kcal": 884, "protein": 0, "carbs": 0, "fat": 100},
      "gramsPerCup": 216,
      "fridgeDays": null,
      "sources": {"nutrition": "USDA FDC", "fridgeDays": ""}
    },
    "garlic": {
      "name": "Garlic",
      "flavour": "Sharp raw, sweet roasted.",
      "storage": "Keep dry and ventilated.",
      "prep": "Smash cloves to peel.",
      "per100g": {"kcal": 149, "protein": 6.4, "carbs": 33, "fat": 0.5},
      "gramsPerCup": null,
      "fridgeDays": 14,
      "sources": {"nutrition": "USDA FDC", "fridgeDays": "USDA FoodKeeper"}
    },
    "mystery spice": {
      "name": "Mystery Spice",
      "flavour": "Warm.",
      "storage": "Keep sealed.",
      "prep": "Toast lightly.",
      "per100g": null,
      "gramsPerCup": null,
      "fridgeDays": null,
      "sources": {"nutrition": "", "fridgeDays": ""}
    }
  }
}
JSON
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func approx(_ lhs: Double?, _ rhs: Double, tolerance: Double = 0.2) -> Bool {
    guard let lhs else { return false }
    return abs(lhs - rhs) <= tolerance
}

let fixtureURL = URL(fileURLWithPath: CommandLine.arguments[1])
let file = IngredientFactsFile(url: fixtureURL)
let library = IngredientFactsLibrary(sources: [file])
let chicken = library.facts(for: "Chicken")!
let rice = library.facts(for: "Rice")!
let oil = library.facts(for: "Olive Oil")!
let garlic = library.facts(for: "Garlic")!

// weight conversions: g, kg, oz, lb, compact forms, fractions and ranges
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "200 g", facts: chicken), 200))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "450g", facts: chicken), 450))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "0.5 kg", facts: chicken), 500))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "4 oz", facts: chicken), 113.398))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1 lb", facts: chicken), 453.592))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1 1/2 lb", facts: chicken), 680.388))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1-2 oz", facts: chicken), 42.524))

// volume conversions via gramsPerCup: cup, tbsp, tsp, ml, l, unicode fractions
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1 cup", facts: rice), 185))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1½ cups", facts: rice), 277.5))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "2 tbsp", facts: oil), 27.0))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "3 tsp", facts: oil), 13.5))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "236.588 ml", facts: oil), 216.0))
precondition(approx(RecipeMacroCalculator.grams(forQuantity: "1 l", facts: rice), 185.0 * 1000.0 / 236.588))
precondition(RecipeMacroCalculator.grams(forQuantity: "1 cup", facts: garlic) == nil, "volume without gramsPerCup cannot convert")

// multi-ingredient per-serving totals with catalog-backed matching and pantry pinch exclusion
var bowl = GeneratedRecipe(
    title: "Garlic Chicken Rice Bowl",
    summary: "Seared chicken over steamed rice.",
    macros: RecipeMacros(servings: 2, calories: 999, proteinGrams: 10, carbsGrams: 10, fatGrams: 10),
    ingredients: [],
    steps: ["Simmer the rice.", "Sear the chicken in olive oil."],
    tips: []
)
bowl.applyStructuredIngredientEntries([
    GeneratedIngredient(quantity: "400 g", name: "boneless chicken thighs"),
    GeneratedIngredient(quantity: "1 cup", name: "jasmine rice"),
    GeneratedIngredient(quantity: "2 tbsp", name: "extra-virgin olive oil"),
    GeneratedIngredient(quantity: "to taste", name: "kosher salt"),
    GeneratedIngredient(quantity: "pinch", name: "black pepper")
])

// expected totals:
// chicken 400g -> 660 kcal, 124 P, 0 C, 14.4 F
// rice 185g -> 666 kcal, 12.95 P, 148 C, 1.11 F
// oil 27g -> 238.68 kcal, 0 P, 0 C, 27.0 F
// total -> 1564.68 kcal, 136.95 P, 148 C, 42.51 F
// per serving (2): 782 kcal, 68 P, 74 C, 21 F
let calculated2 = RecipeMacroCalculator.resolvedMacros(for: bowl, library: library)!
precondition(calculated2 == RecipeMacros(servings: 2, calories: 782, proteinGrams: 68, carbsGrams: 74, fatGrams: 21), "got \(calculated2)")

// defaults to 4 servings when recipe has no serving count, and works from plain markdown lines too
var plainLinesRecipe = GeneratedRecipe(
    title: "Simple Bowl",
    summary: "Quick bowl.",
    macros: nil,
    ingredients: ["400 g chicken", "1 cup rice", "2 tbsp olive oil"],
    steps: ["Cook."],
    tips: []
)
let calculated4 = RecipeMacroCalculator.calculate(for: plainLinesRecipe, library: library)!
precondition(calculated4 == RecipeMacros(servings: 4, calories: 391, proteinGrams: 34, carbsGrams: 37, fatGrams: 11), "got \(calculated4)")

// servings-only N: line parsing preserves serving count without requiring model macro arithmetic
precondition(RecipeMacros.parseServings(fromLineFormat: "T: Bowl\nN: 3 servings\nX: Layers: Rice > Chicken") == 3)
precondition(RecipeMacros.parseServings(fromLineFormat: "N: 6 servings, 480 kcal, 32 P, 40 C, 18 F") == 6)
precondition(RecipeMacros.parseServings(fromLineFormat: "T: Bowl\nI:\n1. 1 lb | chicken") == nil)

// low USDA coverage falls back cleanly to the model's N: estimate
let modelEstimate = RecipeMacros(servings: 3, calories: 410, proteinGrams: 22, carbsGrams: 35, fatGrams: 18)
var customDish = GeneratedRecipe(
    title: "Custom Stir-Fry",
    summary: "Uses mostly uncatalogued ingredients.",
    macros: modelEstimate,
    ingredients: [],
    steps: ["Stir-fry everything."],
    tips: []
)
customDish.applyStructuredIngredientEntries([
    GeneratedIngredient(quantity: "200 g", name: "chicken"),
    GeneratedIngredient(quantity: "1 cup", name: "dragon fruit"),
    GeneratedIngredient(quantity: "100 g", name: "mystery spice"),
    GeneratedIngredient(quantity: "2", name: "lotus roots")
])
precondition(RecipeMacroCalculator.calculate(for: customDish, library: library) == nil)
precondition(RecipeMacroCalculator.resolvedMacros(for: customDish, library: library) == modelEstimate)

// prompt mode switches to servingsOnly when all selected ingredients have USDA per100g coverage
var coveredSelections = RecipeSelections()
coveredSelections.toggle("Chicken", in: .protein)
coveredSelections.toggle("Rice", in: .carbs)
coveredSelections.toggle("Olive Oil", in: .fats)
precondition(RecipeMacroCalculator.promptMode(includeMacros: true, framework: .bowls, selections: coveredSelections, library: library) == .servingsOnly)

// custom ingredient without USDA per100g or custom free-text prompt falls back to full macro prompt
var uncoveredSelections = coveredSelections
precondition(uncoveredSelections.addCustomItem("dragon fruit", in: .produce))
precondition(RecipeMacroCalculator.promptMode(includeMacros: true, framework: .bowls, selections: uncoveredSelections, library: library) == .full)
precondition(RecipeMacroCalculator.promptMode(includeMacros: false, framework: .bowls, selections: uncoveredSelections, library: library) == .servingsOnly)

var promptedSelections = coveredSelections
promptedSelections.customPrompt = "add avocado and crispy shallots"
precondition(RecipeMacroCalculator.promptMode(includeMacros: true, framework: .bowls, selections: promptedSelections, library: library) == .full)

// offline storage and prep guidance helper surfaces vetted notes when non-redundant and stays idempotent
let tips = RecipeMarkdownRenderer.offlineGuidanceTips(for: bowl, library: library)
precondition(tips.count == 2, "got \(tips)")
precondition(tips[0] == "Chicken prep: Pat dry before searing for crisp skin.")
precondition(tips[1] == "Chicken storage: Keep cold and covered on the bottom shelf (2 days in the fridge).")

let renderedWithOffline = RecipeMarkdownRenderer.render(recipe: bowl, framework: .bowls, factsLibrary: library)
precondition(renderedWithOffline.contains("## Tips") && renderedWithOffline.contains("Chicken prep:"))
let reparsed = RecipeMarkdownRecipeParser.parse(renderedWithOffline, framework: .bowls)!
precondition(RecipeMarkdownRenderer.offlineGuidanceTips(for: reparsed, library: library).isEmpty, "re-rendering does not duplicate offline notes")

var alreadyHasStorage = bowl
alreadyHasStorage.extras = ["Storage: Chill overnight"]
let tipsWithoutStorage = RecipeMarkdownRenderer.offlineGuidanceTips(for: alreadyHasStorage, library: library)
precondition(tipsWithoutStorage.allSatisfy { !$0.contains("storage:") }, "skips storage when recipe already has one")

print("ingredient facts reuse: weight/volume conversions, per-serving totals, fallback, servings-only prompt mode and offline tips pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/test"
"$out/test" "$out/facts.json"
