#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

// MARK: - The amount a line opens with

func split(_ line: String) -> String {
    let parsed = IngredientLineParser.parse(line)
    return (parsed.amount ?? "") + "|" + parsed.name
}
let lines: [(String, String)] = [
    ("2 cups rice", "2 cups|rice"), ("2 cups of rice", "2 cups of|rice"), ("2 cups - rice", "2 cups|rice"), ("1 lb, chicken", "1 lb|chicken"),
    ("2 cups: rice", "2 cups|rice"), ("1 1/2 cups flour", "1 1/2 cups|flour"), ("1½ cups flour", "1½ cups|flour"), ("1 ½ cups flour", "1 ½ cups|flour"),
    ("1-1/2 cups flour", "1-1/2 cups|flour"), ("1 and 1/2 cups flour", "1 and 1/2 cups|flour"), ("1.5 cups flour", "1.5 cups|flour"),
    ("2-3 tbsp oil", "2-3 tbsp|oil"), ("2 to 3 tbsp oil", "2 to 3 tbsp|oil"), ("200g flour", "200g|flour"), ("200 g. flour", "200 g.|flour"),
    ("2 tbsp. butter", "2 tbsp.|butter"), ("8 fl oz cream", "8 fl oz|cream"), ("8 fl. oz. cream", "8 fl. oz.|cream"), ("2 T butter", "2 T|butter"),
    ("1 t salt", "1 t|salt"), ("1,200 g beef", "1,200 g|beef"), ("1,5 kg pork", "1,5 kg|pork"), ("about 2 cups rice", "about 2 cups|rice"),
    ("~2 cups rice", "~2 cups|rice"), ("2 heaping tbsp cocoa", "2 heaping tbsp|cocoa"), ("1 (14 oz) can tomatoes", "1 (14 oz) can|tomatoes"),
    ("1 14-oz can tomatoes", "1 14-oz can|tomatoes"), ("2 x 400g cans beans", "2 x 400g cans|beans"), ("1 large can tomatoes", "1 large can|tomatoes"),
    ("2 cloves garlic", "2 cloves|garlic"), ("2 large eggs", "2|large eggs"), ("3 eggs", "3|eggs"), ("one cup rice", "one cup|rice"),
    ("Two onions", "Two|onions"), ("half a lemon", "half a|lemon"), ("half a cup of milk", "half a cup of|milk"), ("a pinch of salt", "a pinch of|salt"),
    ("a cup of rice", "a cup of|rice"), ("1 dozen eggs", "1 dozen|eggs"), ("2 1/2-inch pieces ginger", "2|1/2-inch pieces ginger"),
    // a name that opens with a number, a unit or a ratio keeps it
    ("1 pound cake", "1|pound cake"), ("half and half", "|half and half"), ("five spice powder", "|five spice powder"), ("80/20 ground beef", "|80/20 ground beef"),
    ("2% milk", "|2% milk"), ("7up", "|7up"), ("1 cup half and half", "1 cup|half and half"), ("1 tsp five-spice powder", "1 tsp|five-spice powder"),
    ("a lemon", "|lemon"), ("salt to taste", "|salt to taste"), ("5 cloves", "|5 cloves"), ("around the world spice", "|around the world spice"),
    // the app's other languages
    ("200 Gramm Mehl", "200 Gramm|Mehl"), ("2 EL Olivenöl", "2 EL|Olivenöl"), ("1 TL Salz", "1 TL|Salz"), ("2 cucharadas aceite", "2 cucharadas|aceite"),
    ("2 cuillères à soupe d'huile", "2 cuillères à soupe|d'huile"), ("1 c. à c. sel", "1 c. à c.|sel"), ("3 spicchi aglio", "3 spicchi|aglio"),
    ("2 colheres de sopa azeite", "2 colheres de sopa|azeite"), ("2 eetlepels olie", "2 eetlepels|olie"), ("大さじ1 オリーブオイル", "大さじ1|オリーブオイル"),
    ("200g 鶏肉", "200g|鶏肉"), ("200グラム 牛肉", "200グラム|牛肉"), ("2컵 쌀", "2컵|쌀"), ("500克 牛肉", "500克|牛肉")
]
for (line, expected) in lines { Check.equal(split(line), expected, line) }

// MARK: - Table rows and columns

func columns(_ row: String) -> String {
    guard let entry = RecipeLineFormatParser.parseIngredientColumns(row) else { return "nothing" }
    return [entry.quantity ?? "", entry.name, entry.variant ?? ""].joined(separator: "|")
}
for (row, expected) in [
    ("1 lb | chicken | breast", "1 lb|chicken|breast"), ("| 1 lb | chicken | breast |", "1 lb|chicken|breast"), ("| 1 lb | chicken |", "1 lb|chicken|"),
    ("1 lb|chicken|", "1 lb|chicken|"), ("1 lb | chicken | none", "1 lb|chicken|"), ("1 lb | chicken | N/A", "1 lb|chicken|"), ("1 lb | chicken | -", "1 lb|chicken|"),
    ("1 lb | chicken | —", "1 lb|chicken|"), ("1 lb | chicken | null", "1 lb|chicken|"), ("1 lb | chicken | (none)", "1 lb|chicken|"),
    ("1 lb | chicken | optional", "1 lb|chicken|"), ("- | salt | -", "|salt|"), ("none | salt", "|salt|"), ("| salt", "|salt|"), ("to taste | salt", "to taste|salt|"),
    ("chicken | 1 lb | breast", "1 lb|chicken|breast"), ("rice | 2 cups", "2 cups|rice|"), ("salt | to taste", "to taste|salt|"),
    ("**1 lb** | **chicken** | _breast_", "1 lb|chicken|breast"), ("2 | cups | rice", "2 cups|rice|"), ("2 | cups | rice | cooked", "2 cups|rice|cooked"),
    ("3 | cloves | garlic", "3 cloves|garlic|"), ("1 | 2 cups | rice", "2 cups|rice|"), ("2 | eggs | large", "2|eggs|large"), ("1 lb | 1 lb chicken", "1 lb|chicken|"),
    ("1 lb | chicken | breast | diced", "1 lb|chicken|breast, diced"), ("450 g |", "nothing"), ("450 g | ", "nothing"), ("- | -", "nothing"), ("olive oil |", "|olive oil|"),
    ("rice: 2 cups", "2 cups|rice|"), ("rice - 2 cups", "2 cups|rice|"), ("eggs, 2", "2|eggs|"), ("garlic, 2 cloves", "2 cloves|garlic|"),
    ("onion, diced", "|onion, diced|"), ("1.5 cups | flour", "1.5 cups|flour|"), ("1 1/2 cups | flour | all-purpose", "1 1/2 cups|flour|all-purpose"),
    ("7 | Up", "7|Up|"), ("2 cups of | rice", "2 cups|rice|")
] { Check.equal(columns(row), expected, row) }

let table = """
T: Bowl
I:
| Quantity | Ingredient | Variant |
|----------|:----------:|--------:|
| 1 lb | chicken | breast |
| 2 cups | rice | none |
P:
1. Cook.
"""
Check.equal(RecipeResponseParser.recipe(from: table)?.ingredientEntries.map { [$0.quantity ?? "", $0.name, $0.variant ?? ""] }, [["1 lb", "chicken", "breast"], ["2 cups", "rice", ""]], "a table")
Check.equal(RecipeLineFormatParser.parse(table, isComplete: true).report.unplaced, [], "unplaced rows of a table")
Check.equal(RecipeResponseParser.recipe(from: "T: Bowl\nI:\n1.5 cups | flour\n0.5 tsp | salt\nP:\nMix.")?.ingredients, ["1.5 cups flour", "0.5 tsp salt"], "decimals with no list numbers")
Check.equal(RecipeResponseParser.recipe(from: "T: Bowl\nI:\n1. 1.5 cups | flour\nP:\nMix.")?.ingredients, ["1.5 cups flour"], "a decimal after a list number")
Check.equal(RecipeResponseParser.recipe(from: "T: Bowl\nI:\n1. 1 lb | rice\n2. 450 g |", isComplete: false)?.ingredients, ["1 lb rice"], "a row cut before its name")
Check.equal(RecipeResponseParser.recipe(from: "T: Bowl\nI:\n1. 1 lb | rice\n2. 450 g", isComplete: false)?.ingredients, ["1 lb rice"], "a row cut in its amount")
Check.equal(GeneratedIngredient(quantity: "to taste", name: "salt").displayLine, "salt, to taste", "an amount that follows its name")
for (amount, line) in [("1", "1 floret broccoli"), ("1/2", "1/2 floret broccoli"), ("2", "2 florets broccoli"), ("1 cup", "1 cup florets broccoli")] {
    Check.equal(GeneratedIngredient(quantity: amount, name: "broccoli", variant: "florets").displayLine, line, "florets that agree with their amount")
}
Check.equal(RecipeResponseParser.recipe(from: #"{"title":"A","ingredients":[{"quantity":"1","unit":"none","name":"lime","variant":"n/a"},{"quantity":null,"name":"2 cups rice"}],"steps":["Go."]}"#)?.ingredients,
            ["1 lime", "2 cups rice"], "placeholders in JSON")

// MARK: - The nutrition line

func numbers(_ text: String) -> String {
    guard let macros = RecipeLineFormatParser.parseMacrosLine(text) else { return "nothing" }
    return [macros.servings, macros.calories, macros.proteinGrams, macros.carbsGrams, macros.fatGrams].map { $0.map(String.init) ?? "-" }.joined(separator: "/")
}
for text in [
    "4 servings, 520 kcal, 38 P, 42 C, 22 F", "4 servings, 520 kcal, 38P, 42C, 22F", "4 servings, 520 kcal, 38g P, 42g C, 22g F",
    "Serves 4, 520 calories, 38g protein, 42g carbs, 22g fat", "38g protein 42g carbs 22g fat 520 kcal 4 servings", "Servings: 4, Calories: 520, Protein: 38g, Carbs: 42g, Fat: 22g",
    "Servings: 4; Calories: 520 kcal; Protein: 38 g; Carbohydrates: 42 g; Fat: 22 g", "4 servings | 520 kcal | 38 g protein | 42 g carbs | 22 g fat",
    "P: 38 C: 42 F: 22, 520 kcal, serves 4", "P38/C42/F22, 520 kcal, 4 servings", "Calories 520 Protein 38 Carbs 42 Fat 22 Servings 4", "4, 520, 38, 42, 22",
    "4, 520 kcal, 38 P, 42 C, 22 F", "Makes 4 servings. Per serving: 520 kcal, 38g protein, 42g carbs, 22g fat", "4 servings, ~520 kcal, ~38 P, ~42 C, ~22 F",
    "4-6 servings, 500-540 kcal, 36-40 P, 42 C, 22 F", "4 servings, 520.4 kcal, 37.8 P, 41.5 C, 22.0 F", "4 servings, 520 kcal (2176 kJ), 38 P, 42 C, 22 F",
    "Servings: 4\nCalories: 520 kcal (26% DV)\nFat: 22 g\nSaturated fat: 6 g\nSodium: 400 mg\nCarbs: 42 g\nFiber: 5 g\nSugar: 9 g\nProtein: 38 g",
    "| Servings | Calories | Protein | Carbs | Fat |\n| 4 | 520 kcal | 38 g | 42 g | 22 g |", "| Calories | 520 |\n| Protein | 38 g |\n| Carbs | 42 g |\n| Fat | 22 g |\n| Servings | 4 |",
    "4 porciones, 520 calorías, 38 g proteínas, 42 g carbohidratos, 22 g grasas", "4 Portionen, 520 kcal, 38 g Eiweiß, 42 g Kohlenhydrate, 22 g Fett",
    "4 portions, 520 kcal, 38 g protéines, 42 g glucides, 22 g lipides", "4人前、520 kcal、タンパク質 38g、炭水化物 42g、脂質 22g", "4인분, 520 kcal, 단백질 38g, 탄수화물 42g, 지방 22g",
    "4份，520 千卡，蛋白质 38克，碳水化合物 42克，脂肪 22克"
] { Check.equal(numbers(text), "4/520/38/42/22", text) }
for (text, expected) in [
    ("4 servings, 1,250 kcal, 38 P, 142 C, 22 F", "4/1250/38/142/22"), ("520 kcal, 38 P, 42 C, 22 F", "-/520/38/42/22"), ("520 kcal", "-/520/-/-/-"),
    ("4 servings", "4/-/-/-/-"), ("4", "4/-/-/-/-"), ("a light dinner", "nothing"), ("Protein: 35.5 g", "-/-/36/-/-")
] { Check.equal(numbers(text), expected, text) }
Check.equal(RecipeMacros.parseServings(fromLineFormat: "T: Bowl\nN: 520 kcal, 38 P"), nil, "servings from a calorie count")
Check.equal(RecipeMacros.parseServings(fromLineFormat: "T: Bowl\nN: 4"), 4, "servings on their own")
for (value, expected) in [("\"35.5\"", 36), ("35.5", 36), ("\"4-6\"", 5), ("\"1,234 kcal\"", 1234), ("\"~40 g\"", 40), ("{\"value\": 30, \"unit\": \"g\"}", 30)] {
    Check.equal(GeneratedRecipe.decodeJSON("{\"title\": \"A\", \"macros\": {\"calories\": \(value)}}")?.macros?.calories, expected, "calories as \(value)")
}
Check.equal(GeneratedRecipe.decodeJSON(#"{"title":"A","nutrition":{"serves":"4-6","protein":"20g"}}"#)?.macros, RecipeMacros(servings: 4, proteinGrams: 20), "servings as a range")
let fourFive = RecipeMacros(servings: 4, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22)
Check.equal(RecipeMacros.parse(markdownLines: fourFive.markdownLines), fourFive, "macros to markdown and back")
Check.equal(RecipeMacros.parse(markdownLines: RecipeMacros(calories: 520).markdownLines), RecipeMacros(calories: 520), "one macro to markdown and back")

// an edit to one number keeps the others
var dinner = GeneratedRecipe(title: "Bowl", summary: "", macros: fourFive, ingredients: ["2 cups rice"], steps: ["Cook."], tips: [])
let edited = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: "set N: 480 kcal", to: dinner), to: dinner)
Check.equal(edited.recipe.macros, RecipeMacros(servings: 4, calories: 480, proteinGrams: 38, carbsGrams: 42, fatGrams: 22), "one number edited")

// MARK: - Weights and volumes

func weight(_ text: String) -> String {
    switch RecipeMacroCalculator.parseQuantity(text)?.kind {
    case .grams(let value)?: "\(Int(value.rounded())) g"
    case .cups(let value)?: "\((value * 100).rounded() / 100) cups"
    case nil: "nothing"
    }
}
for (text, expected) in [
    ("200g", "200 g"), ("200 g", "200 g"), ("1.5 kg", "1500 g"), ("1,5 kg", "1500 g"), ("1,200 g", "1200 g"), ("1 lb", "454 g"), ("1-2 oz", "43 g"), ("1 1/2 lb", "680 g"),
    ("2 cups", "2.0 cups"), ("1½ cups", "1.5 cups"), ("1 ½ cups", "1.5 cups"), ("1-1/2 cups", "1.5 cups"), ("1 and 1/2 cups", "1.5 cups"), ("2-3 cups", "2.5 cups"),
    ("2 to 3 cups", "2.5 cups"), ("one cup", "1.0 cups"), ("half a cup", "0.5 cups"), ("a cup of", "1.0 cups"), ("about 2 cups", "2.0 cups"), ("2 cups of", "2.0 cups"),
    ("2 heaping tbsp.", "0.13 cups"), ("2 T", "0.13 cups"), ("8 fl oz", "1.0 cups"), ("1 quart", "4.0 cups"), ("2 x 400g cans", "800 g"), ("2 × 400 g cans", "800 g"),
    ("1 (14 oz) can", "397 g"), ("2 cans (14 oz)", "794 g"), ("1 14-oz can", "397 g"), ("2-14 oz cans", "794 g"), ("2 EL", "0.13 cups"), ("大さじ2", "0.13 cups"), ("500克", "500 g"),
    ("2", "nothing"), ("2 cloves", "nothing"), ("a pinch", "nothing"), ("to taste", "nothing"), ("2-inch", "nothing"), ("", "nothing")
] { Check.equal(weight(text), expected, "the weight of \(text)") }

func convert(_ line: String, _ system: CookingMeasurementSystem, _ expected: String) {
    Check.equal(RecipeUnitConverter.convertAmount(in: line, to: system), expected, "\(line) in \(system)")
}
convert("1-1/2 cups stock", .metric, "350 ml stock")
convert("1,200 g beef", .usCustomary, "2 3/4 lb beef")
convert("1,5 kg pork", .usCustomary, "3 1/4 lb pork")
convert("one cup milk", .metric, "240 ml milk")
convert("half a cup milk", .metric, "120 ml milk")
convert("about 2 cups rice", .metric, "about 475 ml rice")
convert("2 T butter", .metric, "30 ml butter")
convert("1 Tasse Milch", .metric, "240 ml Milch")
for line in ["1 pound cake", "2 cupcakes", "14-oz can tomatoes", "2-inch piece ginger", "2 1/2-inch pieces ginger", "2% milk", "half and half", "5 cm piece ginger"] {
    convert(line, .metric, line)
    convert(line, .usCustomary, line)
}

func scale(_ line: String, _ factor: Double, _ expected: String) {
    Check.equal(RecipeServingsScaler.scaleLine(line, by: factor), expected, "\(line) x\(factor)")
}
scale("1 pound cake", 2, "2 pound cake")
scale("one onion", 2, "2 onions")
scale("half a lemon", 2, "1 lemon")
scale("Two cups rice", 2, "4 cups rice")
scale("1 and 1/2 cups flour", 2, "3 cups flour")
scale("2 T butter", 1.5, "3 T butter")
scale("2 EL Öl", 2, "4 EL Öl")
scale("200グラム 牛肉", 2, "400グラム 牛肉")
scale("大さじ1 油", 2, "大さじ2 油")
scale("2 x 400g cans beans", 2, "4 x 400g cans beans")
for line in ["five spice powder", "half and half", "salt, to taste", "a pinch of salt"] { scale(line, 2, line) }

// every reader agrees on the amount, so a line converts and scales from the same number
for amount in ["2", "1.5", "1/2", "1 1/2", "1½", "1 ½", "1-1/2", "one", "half a", "about 2"] {
    let grams = RecipeMacroCalculator.parseQuantity("\(amount) lb").map(\.kind)
    guard case .grams(let value)? = grams else { Check.that(false, "\(amount) lb has no weight"); continue }
    Check.equal(split("\(amount) lb beef"), "\(amount) lb|beef", "\(amount) lb")
    let scaled = RecipeServingsScaler.scaleLine("\(amount) lb beef", by: 2)
    guard case .grams(let doubled)? = RecipeMacroCalculator.parseQuantity(IngredientLineParser.parse(scaled).amount ?? "")?.kind else {
        Check.that(false, "\(scaled) has no weight"); continue
    }
    Check.that(abs(doubled - value * 2) < 1, "\(amount) lb doubled to \(scaled)")
}

Check.finish("Amounts")
SWIFT
run_with_core "$out/main.swift"
