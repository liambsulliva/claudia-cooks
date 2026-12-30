#!/bin/sh
# checks that a translated recipe keeps no English units or sections and links each amount to its food
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

typealias Language = RecipeGenerationLanguage
func line(_ quantity: String?, _ name: String, _ variant: String? = nil, _ language: Language) -> String {
    GeneratedIngredient(quantity: quantity, name: name, variant: variant).written(in: language).displayLine
}

// MARK: - One line

let lines: [(Language, String?, String, String?, String)] = [
    (.spanish, "3 cloves", "ajo", "picado", "3 dientes de ajo, picado"),
    (.spanish, "1 clove", "ajo", nil, "1 diente de ajo"),
    (.spanish, "4", "dientes de ajo", "picados", "4 dientes de ajo, picados"),
    (.spanish, "4 cups", "caldo de pollo", nil, "4 tazas de caldo de pollo"),
    (.spanish, "1/2 cup", "agua", nil, "1/2 taza de agua"),
    (.spanish, "1 1/2 cups", "agua", nil, "1 1/2 tazas de agua"),
    (.spanish, "1 tsp", "tomillo", nil, "1 cdta de tomillo"),
    (.spanish, "2 cucharadas", "aceite", nil, "2 cucharadas de aceite"),
    (.spanish, "2 cucharadas de", "aceite", nil, "2 cucharadas de aceite"),
    (.spanish, "2 cucharadas", "de aceite", nil, "2 cucharadas de aceite"),
    (.spanish, "2 lbs", "patatas", nil, "2 lb de patatas"),
    (.spanish, "450 g", "pollo", "pechuga", "450 g de pollo, pechuga"),
    (.spanish, "2 grandes", "cebollas", "picadas", "2 grandes cebollas, picadas"),
    (.spanish, "2", "zanahorias", nil, "2 zanahorias"),
    (.spanish, "1 lata (400 g)", "tomates", nil, "1 lata (400 g) de tomates"),
    (.spanish, "una pizca", "sal", nil, "una pizca de sal"),
    (.spanish, "al gusto", "sal", nil, "sal, al gusto"),
    (.spanish, nil, "sal", nil, "sal"),
    (.french, "3 cloves", "ail", "haché", "3 gousses d'ail, haché"),
    (.french, "3", "gousses d'ail", "hachées", "3 gousses d'ail, hachées"),
    (.french, "2 tbsp", "huile d'olive", nil, "2 c. à soupe d'huile d'olive"),
    (.french, "1 1/2 cups", "eau tiède", nil, "1 1/2 tasse d'eau tiède"),
    (.french, "200 g", "haricots verts", nil, "200 g de haricots verts"),
    (.french, "2 cups", "œufs", nil, "2 tasses d'œufs"),
    (.french, "1 tsp", "thym", nil, "1 c. à café de thym"),
    (.french, "1 L", "eau", nil, "1 L d'eau"),
    (.italian, "2 cloves", "aglio", "tritato", "2 spicchi d'aglio, tritato"),
    (.italian, "1 cup", "riso", nil, "1 tazza di riso"),
    (.italian, "200 g", "asparagi", nil, "200 g di asparagi"),
    (.portuguese, "2 cloves", "alho", "picado", "2 dentes de alho, picado"),
    (.portuguese, "2 cups", "arroz", nil, "2 xícaras de arroz"),
    // languages that put nothing between the two
    (.german, "2 cups", "Mehl", nil, "2 Tassen Mehl"),
    (.german, "2 cloves", "Knoblauch", nil, "2 Zehen Knoblauch"),
    (.japanese, "2 tbsp", "醤油", nil, "大さじ2 醤油"),
    (.polish, "3 cloves", "czosnek", nil, "3 ząbki czosnek"),
    (.dutch, "2 cloves", "knoflook", nil, "2 teentjes knoflook"),
    (.english, "2 cloves", "garlic", "minced", GeneratedIngredient(quantity: "2 cloves", name: "garlic", variant: "minced").displayLine)
]
for (language, quantity, name, variant, wanted) in lines {
    Check.equal(line(quantity, name, variant, language), wanted, "\(language) \(quantity ?? "") | \(name)")
    // writing a line twice changes nothing
    let once = GeneratedIngredient(quantity: quantity, name: name, variant: variant).written(in: language)
    Check.equal(once.written(in: language).displayLine, once.displayLine, "\(name) written twice")
}

// a typed line keeps its text and gets no second "de"
for (text, language) in [("2 dientes de ajo", Language.spanish), ("2 gousses d'ail", .french), ("200 g de arroz", .portuguese), ("1 tazza di riso", .italian)] {
    let entry = GeneratedIngredient.fromIngredientLine(text)
    Check.equal(entry.displayLine, text, "the text of a typed line")
    Check.equal(entry.written(in: language).displayLine, text, "a typed line in its language")
}

// scaled and converted lines stay in the language
let cups = GeneratedIngredient(quantity: "1 cup", name: "arroz").written(in: .spanish)
Check.equal(RecipeServingsScaler.scale(cups, by: 2).displayLine.contains("de arroz"), true, "a scaled line")
var metric = GeneratedRecipe(title: "Arroz", summary: "", ingredients: [], steps: ["Cocer."], tips: [], language: .spanish)
metric.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "480 ml", name: "caldo").written(in: .spanish)])
Check.equal(RecipeUnitConverter.convert(metric, to: .usCustomary).ingredients, ["2 tazas de caldo"], "a converted line")

// a saved recipe loads with its lines as they were, and one saved before this still loads
let data = try JSONEncoder().encode(metric)
Check.equal(try JSONDecoder().decode(GeneratedRecipe.self, from: data).ingredients, metric.ingredients, "a saved line")
let old = #"{"quantity":"2 dientes","name":"ajo"}"#
Check.equal(try JSONDecoder().decode(GeneratedIngredient.self, from: Data(old.utf8)).displayLine, "2 dientes ajo", "an older line")

// MARK: - Sentences

for (language, text, wanted) in [
    (Language.french, "Incorporer 1/2 cup d'olives et 2 tbsp d'huile.", "Incorporer 1/2 tasse d'olives et 2 c. à soupe d'huile."),
    (.spanish, "Agregar 1 tsp.", "Agregar 1 cdta."),
    (.spanish, "Cocinar 20 minutos a 375F en una fuente de 9x13.", "Cocinar 20 minutos a 375F en una fuente de 9x13."),
    (.spanish, "Añadir 2 tazas de agua y 200 g de arroz.", "Añadir 2 tazas de agua y 200 g de arroz."),
    (.english, "Add 1 cup water.", "Add 1 cup water.")
] {
    Check.equal(RecipeLanguageLines.text(text, in: language), wanted, "\(language) sentence")
}

// MARK: - A whole translation

func recipe(_ text: String) -> GeneratedRecipe { RecipeLineFormatParser.parse(text, isComplete: true).recipe! }
func edited(_ recipe: GeneratedRecipe, _ reply: String, asks: Bool = true, isComplete: Bool = true, in language: Language = .spanish) -> GeneratedRecipe {
    RecipeEditToolCallApplier.apply(
        RecipeResponseParser.edits(from: reply, to: recipe), to: recipe, in: language, asksForLanguage: asks, isComplete: isComplete
    ).recipe
}
let soup = recipe("""
T: Tomato Soup
S: A smooth soup.
I:
1. 3 cloves | garlic | minced
2. 1 cup | quinoa
P:
1. Cook the garlic.
2. Add the quinoa and simmer.
X: Storage: Chill for 4 days.
X: Reheating: Warm gently.
N: 4 servings
""")
let reply = """
set T: Sopa de tomate
set S: Una sopa suave.
replace I1: 3 cloves | ajo | picado
replace P1: Cocinar el ajo.
replace P2: Añadir la quinoa y cocer.
"""
let both = reply + "\nreplace X: Almacenamiento: Enfriar 4 días.\nreplace X: Recalentamiento: Calentar suavemente."
Check.equal(edited(soup, both).extras, ["Almacenamiento: Enfriar 4 días.", "Recalentamiento: Calentar suavemente."], "sections in the new language only")
// the model left the quinoa line alone, since only its unit differs
Check.equal(edited(soup, both).ingredients, ["3 dientes de ajo, picado", "1 taza de quinoa"], "every ingredient line")
// one of two sections came back, and either could be the missing one, so nothing is lost
Check.equal(edited(soup, reply + "\nreplace X: Recalentamiento: Calentar.").extras.count, 3, "an unclear section")
// while it streams, the first new section shows in the first one's place
Check.equal(edited(soup, reply + "\nreplace X: Almacenamiento: Enfriar.", isComplete: false).extras, ["Almacenamiento: Enfriar.", "Reheating: Warm gently."], "a streaming section")
// a request that names a language without translating adds its line and leaves the rest
let note = edited(soup, "add X: Vino: Un blanco seco.\nadd X: Servicio: Con pan.")
Check.equal(note.extras.count, 4, "added sections")
Check.equal(note.ingredients, soup.ingredients, "untouched ingredients")
// an edit of an English recipe reads as before
Check.equal(edited(soup, "replace I1: 2 cloves | garlic | minced", asks: false, in: .english).ingredients[0], GeneratedIngredient(quantity: "2 cloves", name: "garlic", variant: "minced").displayLine, "an English edit")
// and back to English
Check.equal(edited(edited(soup, both), """
set T: Tomato Soup
replace I1: 3 cloves | garlic | minced
replace I2: 1 cup | quinoa
replace P1: Cook the garlic.
replace P2: Add the quinoa and simmer.
replace X: Storage: Chill for 4 days.
replace X: Reheating: Warm gently.
""", in: .english).extras, soup.extras, "sections back in English")
Check.finish("translated lines")
SWIFT
run_with_core "$out/main.swift"
