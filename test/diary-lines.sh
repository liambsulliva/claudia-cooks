#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

let foods = FoodNutritionTable(url: URL(fileURLWithPath: "../food-data/FoodNutrition.json"))
let library = IngredientFactsLibrary(sources: [IngredientFactsFile(url: URL(fileURLWithPath: "Resources/IngredientFacts.json"))])

func lines(_ ingredients: [String], servings: Int = 4) -> [DiaryLine] {
    let recipe = GeneratedRecipe(title: "Test", summary: "", macros: RecipeMacros(servings: servings), ingredients: ingredients, steps: [], tips: [])
    return DiaryLine.lines(for: recipe, library: library, foods: foods)
}

// MARK: - A weight and a plain food

let texts: [(String, String)] = [
    ("1 lb breast or thigh chicken", "454 g chicken breast, raw"), ("1.5 cups cold cooked rice", "237 g cooked rice"),
    ("1 sliced bell pepper", "119 g bell pepper, raw"), ("1 florets broccoli", "15 g broccoli, raw"),
    ("4 oz sliced mushrooms", "113 g mushrooms, raw"), ("2 tbsp sesame oil", "27 g sesame oil"),
    ("1 tbsp vegetable or canola oil", "14 g vegetable oil"), ("½ cup (113 g) cottage cheese", "113 g cottage cheese"),
    ("2 cups all-purpose flour", "250 g all-purpose flour"), ("2 cloves garlic, minced", "6 g garlic"),
    ("**200 g** salmon", "200 g salmon, raw"), ("1 lb ground beef", "454 g ground beef, raw"), ("200 g smoked salmon", "200 g smoked salmon"),
    ("1 1/2 cups chopped fresh spinach", "45 g spinach, raw"), ("3 large eggs", "150 g large eggs"),
    ("2 (15 oz) cans black beans, drained and rinsed", "850 g canned black beans"), ("1 can coconut milk", "400 g canned coconut milk"),
    ("2 boneless, skinless chicken thighs", "260 g skinless chicken thighs, raw"), ("1 tbsp fresh lemon juice", "15 g lemon juice"), ("400 g Mehl", "400 g Mehl"), ("1 packet mystery mix", "1 packet mystery mix"), ("1 (14 oz) can chickpeas, drained", "397 g canned chickpeas")
]
for (written, expected) in texts {
    let line = lines([written])[0]
    Check.equal(line.text, expected, written)
    Check.that(line.isIncluded, "\(written) is sent")
}

// MARK: - What starts unticked

for written in ["2 tbsp water", "salt, to taste", "black pepper", "fresh parsley, for garnish", "1/4 cup hot water"] {
    Check.that(!lines([written])[0].isIncluded, "\(written) isn't sent")
}

// MARK: - Amounts in doubt

Check.equal(lines(["1 florets broccoli"])[0].doubt, .tooSmall, "one floret for four")
Check.equal(lines(["1 head broccoli"])[0].doubt, nil, "a head for four")
Check.equal(lines(["10 kg potatoes"])[0].doubt, .tooLarge, "ten kilos for four")
Check.equal(lines(["2 cups vegetable oil, for frying"])[0].doubt, .fryingOil, "oil the food doesn't take up")
Check.equal(lines(["2 cloves garlic"])[0].doubt, nil, "garlic is always light")
Check.equal(lines(["1 lb chicken breast", "2 tbsp olive oil"]).map(\.doubt), [nil, nil], "ordinary amounts")

// MARK: - The clipboard

var list = lines(["1 lb chicken breast", "2 tbsp water", "2 tbsp sesame oil"])
Check.equal(DiaryLine.clipboardText(list), "454 g chicken breast, raw\n27 g sesame oil", "one line each, without the water")
list[0].text = "  "
Check.equal(DiaryLine.clipboardText(list), "27 g sesame oil", "no empty lines")
Check.equal(list.map(\.original), ["1 lb chicken breast", "2 tbsp water", "2 tbsp sesame oil"], "the written lines stay")
Check.finish("diary lines")
SWIFT
run_with_core "$out/main.swift"
