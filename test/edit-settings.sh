#!/bin/sh
# edits that name a serving count or a unit system, and edits that name one line twice
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

let written = """
T: Baked Chicken
S: A simple tray.
I:
1. 2 lb | chicken thighs
2. 1 cup | rice
3. 1 tbsp | olive oil
4. | salt
P:
1. Heat the oven to 400°F.
2. Cook the rice.
3. Bake for 30 minutes.
K:
1. Rest it at 70°F.
2. Serve warm.
N: 4 servings, 500 kcal, 40 P, 30 C, 20 F
X: Storage: Chill overnight.
"""
let base = RecipeResponseParser.recipe(from: written)!
var uncounted = base
uncounted.macros = nil
func edits(_ text: String, of recipe: GeneratedRecipe = base) -> [RecipeEditToolCall] { RecipeResponseParser.edits(from: text, to: recipe) }
func result(_ text: String, of recipe: GeneratedRecipe = base) -> GeneratedRecipe { RecipeEditToolCallApplier.apply(edits(text, of: recipe), to: recipe).recipe }

// MARK: - One line edited twice

for (text, steps) in [
    ("remove P2\nreplace P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Toast the rice.\nremove P2", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Toast the rice.\nreplace P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("remove P2\nremove P2", ["Heat the oven to 400°F.", "Bake for 30 minutes."]),
    ("remove P2\nreplace P2: Cook the rice.", ["Heat the oven to 400°F.", "Bake for 30 minutes."]),
    ("replace P2: Cook the rice.\nremove P2", ["Heat the oven to 400°F.", "Bake for 30 minutes."]),
    ("replace P2: Skip the rice.\nreplace P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Skip the rice.\nreplace P2: Toast the rice.\nremove P2", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Skip the rice.\nremove P2\nreplace P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Toast the rice.\nreplace P2: Cook the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("replace P2: Cook the rice.\nreplace P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."]),
    ("remove P2\nadd P2: Toast the rice.", ["Heat the oven to 400°F.", "Toast the rice.", "Bake for 30 minutes."])
] as [(String, [String])] { Check.equal(result(text).steps, steps, text) }
for text in [
    "remove I2\nreplace I2: 2 cups | farro", "replace I2: 2 cups | farro\nremove I2", "replace I2: 1 cup | barley\nreplace I2: 2 cups | farro", "replace I2: 2 cups | farro\nreplace I2: 1 cup | rice"
] {
    Check.equal(result(text).ingredients, ["2 lb chicken thighs", "2 cups farro", "1 tbsp olive oil", "salt"], text)
}
for text in [
    "remove K2\nreplace K2: Serve cold.", "replace K2: Serve cold.\nremove K2", "replace K2: Serve hot.\nreplace K2: Serve cold.", "replace K2: Serve cold.\nreplace K2: Serve warm."
] { Check.equal(result(text).tips, [base.tips[0], "Serve cold."], text) }
for text in ["remove X: Storage\nreplace X: Storage: Freeze it.", "replace X: Storage: Freeze it.\nremove X: Storage", "set X: Storage: Freeze it.\nremove X1",
             "set X: Storage: Eat at once.\nset X: Storage: Freeze it.", "set X: Storage: Freeze it.\nset X: Storage: Chill overnight.", "add X: Storage: Freeze it.\nadd X: Storage: Chill overnight."] {
    Check.equal(result(text).figureLines, ["Storage: Freeze it."], text)
}
Check.equal(result("set X: Storage: Chill overnight.\nremove X: Storage").figureLines, [], "a section written as it is, then removed")
Check.equal(result("remove X: Storage\nset X: Storage: Chill overnight.").figureLines, [], "a section removed, then written as it is")
Check.equal(result("remove X: Storage\nadd X: Storage: Chill overnight.").figureLines, base.figureLines, "a section removed, then added back")
Check.equal(result("set servings: 8\nreplace I2: 1 cup | barley\nreplace I2: 3 cups | farro").ingredients[1], "3 cups farro", "two replaces beside a serving count")

// MARK: - List numbers

for line in ["1. Uncover it.", "3. Uncover it.", "1) Uncover it.", "(3) Uncover it.", "3: Uncover it.", "3 - Uncover it.", "Step 3: Uncover it.", "Bake for 30 minutes. -> 3. Uncover it."] {
    Check.equal(result("replace P3: \(line)").steps.last, "Uncover it.", line)
}
Check.equal(result("add P3: 4. Uncover it.").steps.last, "Uncover it.", "a numbered new step")
Check.equal(result("replace K2: 2. Serve cold.").tips.last, "Serve cold.", "a numbered tip")
Check.equal(result("set X: 1. Storage: Freeze it.").figureLines, ["Storage: Freeze it."], "a numbered section")
Check.equal(result("set X: Storage: 1. Cool. 2. Freeze.").figureLines, ["Storage: 1. Cool. 2. Freeze."], "a list inside a section")
Check.equal(result(#"{"name":"replace_step","arguments":{"index":3,"to":"3. Uncover it."}}"#).steps.last, "Uncover it.", "a numbered step in a tool call")
Check.equal(result(#"{"name":"add_ingredient","arguments":{"to":"5. 1.5 cups | stock"}}"#).ingredients.last, "1.5 cups stock", "a numbered ingredient in a tool call")
for (line, text) in [
    ("1.5 cups | farro", "1.5 cups farro"), ("1.5 cups farro", "1.5 cups farro"), ("2. 1.5 cups | farro", "1.5 cups farro"), ("2. 1 cup farro", "1 cup farro"),
    ("2) 1/2 cup farro", "1/2 cup farro"), ("2 cups | farro", "2 cups farro"), ("1 1/2 cups | farro", "1 1/2 cups farro"), ("12 | eggs", "12 eggs")
] { Check.equal(result("replace I2: \(line)").ingredients[1], text, line) }
for step in ["1.5 cups of stock go in.", "2 cups of stock go in.", "30 minutes is enough.", "1/2 of it goes in."] { Check.equal(result("replace P3: \(step)").steps.last, step, step) }

// MARK: - The serving count on its own

for recipe in [uncounted, base] {
    let edited = result("set N: 8 servings", of: recipe)
    Check.equal(edited.macros?.servings, 8, "a count in N")
    Check.equal(edited.ingredients, recipe.ingredients, "N scales nothing")
    Check.equal(edited.macros?.calories, recipe.macros?.calories, "the calories beside a count in N")
}
let counted = result("set N: 8 servings", of: uncounted)
Check.equal(RecipeMarkdownRecipeParser.parse(RecipeMarkdownRenderer.render(recipe: counted, framework: .bakes), framework: .bakes)?.macros, counted.macros, "a page with only a count")
Check.equal(edits(written, of: uncounted).map(\.name), ["set_macros"], "a rewrite with nutrition")
Check.equal(result(written.replacingOccurrences(of: ", 500 kcal, 40 P, 30 C, 20 F", with: ""), of: uncounted).macros, RecipeMacros(servings: 4), "a rewrite with only a count")

// MARK: - Scaling

let doubled = ["4 lb chicken thighs", "2 cups rice", "2 tbsp olive oil", "salt"]
for text in [
    "set servings: 8", "Set Servings: 8 servings", "- set servings: 8", "**set servings:** 8", "set servings to 8", "set servings 8", "set servings = 8", "change servings: 4 -> 8",
    "change the servings from 4 to 8", "update servings: 8 people", "replace servings: 4 servings -> 8 servings", "set serving count: 8", "set yield: 8", "set portions: 8",
    "set servings: 8.", "set servings: 8 (from 4)", "scale servings: 8", "scale to 8 servings", "scale the recipe from 4 to 8 servings", "scale recipe to 8 servings", "scale the recipe: 8", "Scale up to 8", "set servings: 8-10",
    "set servings： 8", "set number of servings: 8", "set servings: 6\nset servings: 8",
    #"{"name":"scale_servings","arguments":{"servings":8}}"#, #"{"name":"scale_servings","arguments":{"servings":"8 servings"}}"#, #"{"name":"scaleServings","arguments":{"to":8}}"#,
    #"{"name":"set_servings","arguments":{"value":"8"}}"#, #"{"name":"scale_recipe","arguments":{"servings":8}}"#, #"{"scale_servings":{"servings":8}}"#, #"{"set_servings":8}"#,
    #"{"name":"scale_servings","servings":8}"#, #"{"action":"set","target":"servings","value":8}"#, #"[{"name":"scale_servings","arguments":"{\"servings\": 8}"}]"#,
    #"{"function":{"name":"scale_servings","arguments":{"from":4,"servings":8}}}"#
] {
    let edited = result(text)
    Check.equal(edited.ingredients, doubled, text)
    Check.equal(edited.macros, RecipeMacros(servings: 8, calories: 500, proteinGrams: 40, carbsGrams: 30, fatGrams: 20), text)
    Check.equal(edited.steps, base.steps, text)
}
for text in [
    "set servings: 4", "set servings: 0", "set servings:", "set servings: many", "set yield: 2 cups", "set serving size: 200 g", "set servings: 500 kcal", "Set servings aside.", "scale by 2",
    "Scale the fish.", "remove servings", "servings: 8", "Scale to 8 servings by doubling the rice.", #"{"name":"scale_servings","arguments":{}}"#, #"{"name":"scale_servings","arguments":{"servings":0}}"#
] { Check.equal(result(text), base, text) }

// a recipe with no count scales from the usual four, as the servings menu does
func patch(_ text: String, of recipe: GeneratedRecipe) -> RecipeEditPatchResult { RecipeEditToolCallApplier.apply(edits(text, of: recipe), to: recipe) }
for text in ["set servings: 8", #"{"name":"scale_servings","arguments":{"servings":8}}"#] {
    let scaled = patch(text, of: uncounted).recipe
    Check.equal(scaled.ingredients, doubled, "no count: \(text)")
    Check.equal(scaled.macros, RecipeMacros(servings: 8), "no count: \(text)")
}
let partly = patch("set servings: 8\nset T: Big Chicken", of: uncounted).recipe
Check.that(partly.title == "Big Chicken" && partly.ingredients == doubled, "the title beside a new count")

// MARK: - A count with no calories

var counted4 = uncounted
counted4.macros = RecipeMacros(servings: 4)
Check.equal(RecipeMacroCalculator.resolvedMacros(for: counted4), RecipeMacros(servings: 4), "a count with no calories")
Check.equal(RecipeMacroCalculator.resolvedMacros(for: uncounted), nil, "no count and no calories")

// a new recipe always gets a count, and nutrition only when it's on
for (recipe, servings, expected) in [(uncounted, nil, 4), (uncounted, 6, 6), (uncounted, 0, 4), (counted, nil, 8), (base, nil, 4)] as [(GeneratedRecipe, Int?, Int)] {
    Check.equal(RecipeMacroCalculator.finalMacros(for: recipe, includeMacros: false, servings: servings), RecipeMacros(servings: expected), "nutrition off")
    Check.equal(RecipeMacroCalculator.finalMacros(for: recipe, includeMacros: true, servings: servings).servings, expected, "nutrition on")
}

// a review of a new count shows only the numbers, and a count that stays is hidden
var countOnly = RecipeEditPendingDiff(recipe: counted)
let keptBody = RecipeMarkdownDiffRenderer.body(pendingDiff: countOnly, framework: .bakes, isReviewEnabled: true)
Check.that(keptBody.contains("<figure class=\"macro-chart\" hidden ") && !keptBody.contains("macro-note") && !keptBody.contains("<h2>Nutrition"), "a review lists a count that stays")
countOnly.merge(patch("set servings: 4", of: counted).changes)
let countBody = RecipeMarkdownDiffRenderer.body(pendingDiff: countOnly, framework: .bakes, isReviewEnabled: true)
Check.that(countBody.contains("Servings <del>8</del><ins>4</ins>") && !countBody.contains("macro-chart\" hidden"), countBody)
Check.that(!countBody.contains("macro-row") && !countBody.contains("macro-energy") && !countBody.contains("<h2>Nutrition"), "a review of a count shows nutrition")
Check.equal(RecipeResponseParser.recipe(from: written.replacingOccurrences(of: ", 500 kcal, 40 P, 30 C, 20 F", with: ""))?.macros, RecipeMacros(servings: 4), "a reply with only a count")
Check.that(RecipeLineFormatParser.formatRecipe(counted4).hasSuffix("\nN: 4 servings"), RecipeLineFormatParser.formatRecipe(counted4))
Check.that(RecipeLineFormatParser.formatRecipe(base).hasSuffix("\nN: 4 servings, 500 kcal, 40 P, 30 C, 20 F"), RecipeLineFormatParser.formatRecipe(base))
Check.that(!RecipeLineFormatParser.formatRecipe(uncounted).contains("N:"), "no N line without a count")
Check.equal(result("set servings: 8", of: counted4).ingredients, ["4 lb chicken thighs", "2 cups rice", "2 tbsp olive oil", "salt"], "scaling from a count with no calories")
Check.equal(result("set servings: 8", of: counted4).macros, RecipeMacros(servings: 8), "a scaled count with no calories")

// MARK: - A label with no command past the end

for (text, steps) in [
    ("P4: Serve warm.", base.steps + ["Serve warm."]), ("Step 4: Serve warm.", base.steps + ["Serve warm."]), ("P4: 4. Serve warm.", base.steps + ["Serve warm."]),
    ("P5: Serve warm.", base.steps), ("replace P4: Serve warm.", base.steps), ("P4: Rest it.\nP5: Serve warm.", base.steps + ["Rest it.", "Serve warm."]),
    ("P4: Rest it.\nP4: Serve warm.", base.steps + ["Serve warm."]), ("P3: Bake for an hour.", Array(base.steps.prefix(2)) + ["Bake for an hour."]),
    ("add P3: Slice it.\nP4: Serve warm.", base.steps + ["Slice it.", "Serve warm."])
] as [(String, [String])] { Check.equal(result(text).steps, steps, text) }
Check.equal(result("I5: 1 cup | peas").ingredients, base.ingredients + ["1 cup peas"], "the next ingredient")
Check.equal(result("I6: 1 cup | peas").ingredients, base.ingredients, "an ingredient too far past the end")
Check.equal(result("K3: Slice it thin.").tips, base.tips + ["Slice it thin."], "the next tip")
Check.equal(result("K4: Slice it thin.").tips, base.tips, "a tip too far past the end")
var tipless = base
tipless.tips = []
Check.equal(result("K1: Slice it thin.", of: tipless).tips, ["Slice it thin."], "the first tip")
Check.equal(result("set servings: 8\nI5: 1 cup | peas").ingredients, doubled + ["1 cup peas"], "a next ingredient beside a count")

// the reply's own lines keep its text, in either order
for text in [
    "set servings: 8\nreplace I2: 3 cups | farro\nremove I3\nadd I4: 1 cup | peas\nreplace P2: Cook the farro.",
    "replace I2: 3 cups | farro\nremove I3\nadd I4: 1 cup | peas\nreplace P2: Cook the farro.\nset servings: 8",
    "set servings: 8\nremove I2\nreplace I2: 3 cups | farro\nremove I3\nadd I4: 1 cup | peas\nreplace P2: Cook the farro."
] {
    let edited = result(text)
    Check.equal(edited.ingredients, ["4 lb chicken thighs", "3 cups farro", "salt", "1 cup peas"], text)
    Check.equal(edited.steps[1], "Cook the farro.", text)
    Check.equal(edited.macros?.servings, 8, text)
}
Check.equal(result("set servings: 8\nreplace I2: 1 cup | rice").ingredients[1], "1 cup rice", "a line the reply keeps as it is")
Check.equal(result("set servings: 8\nset N: 450 kcal").macros, RecipeMacros(servings: 8, calories: 450, proteinGrams: 40, carbsGrams: 30, fatGrams: 20), "a count beside nutrition")
Check.equal(result("set N: 6 servings\nset servings: 8").ingredients, doubled, "two counts scale from the recipe's own")

// a whole recipe written beside the setting keeps its lines, and the app scales the ones it left alone
let rewritten = written.replacingOccurrences(of: "1 cup | rice", with: "3 cups | farro")
for text in [rewritten + "\n\nset servings: 8", "set servings: 8\n" + rewritten] {
    Check.equal(result(text).ingredients, ["4 lb chicken thighs", "3 cups farro", "2 tbsp olive oil", "salt"], "a rewrite beside a count")
    Check.equal(result(text).macros?.servings, 8, "the count beside a rewrite")
}

// MARK: - Units

let metric = RecipeUnitConverter.convert(base, to: .metric)
Check.that(metric.ingredients != base.ingredients && metric.steps != base.steps && metric.tips != base.tips, "the base has units to convert")
for text in [
    "set units: metric", "Set Units: Metric", "set units to metric", "set units metric", "change units: US -> metric", "change units from US to metric", "change units: US to metric", "set units: g and ml",
    "set units: metric (grams)", "convert to metric", "convert units to metric", "convert the recipe to metric units", "switch to metric", "use metric units", "set measurements: metric", "set unit system: metric",
    "**set units:** metric", "set unit: grams", "set units: Celsius", "set units: métrico",
    #"{"name":"set_units","arguments":{"system":"metric"}}"#, #"{"name":"set_units","arguments":{"system":"Metric units"}}"#, #"{"name":"convert_units","arguments":{"to":"metric"}}"#,
    #"{"name":"setUnits","arguments":{"units":"metric"}}"#, #"{"name":"set_unit_system","arguments":{"value":"metric"}}"#, #"{"set_units":"metric"}"#, #"{"name":"set_units","arguments":"metric"}"#,
    #"{"action":"set","target":"units","value":"metric"}"#
] { Check.equal(outline(result(text)), outline(metric), text) }
let customary = RecipeUnitConverter.convert(metric, to: .usCustomary)
for text in [
    "set units: US", "set units: U.S.", "set units: us customary", "set units: imperial", "set units: American", "set units: usCustomary", "convert to US units", "set units: cups and ounces", "switch units to US",
    #"{"name":"set_units","arguments":{"system":"US"}}"#, #"{"name":"set_units","arguments":{"system":"us_customary"}}"#, #"{"name":"set_units","arguments":{"system":"imperial"}}"#
] { Check.equal(outline(result(text, of: metric)), outline(customary), text) }
for text in ["set units: US", "set units:", "set units: both", "set units: metric and US", "Use grams.", "Convert 2 cups to metric", "Use a metric scale.", "units: metric", #"{"name":"set_units","arguments":{}}"#] {
    Check.equal(result(text), base, text)
}
let both = result("set units: metric\nset servings: 8\nreplace I2: 3 cups | farro\nreplace P1: Heat the oven to 425°F.")
Check.equal(both.ingredients[1], "3 cups farro", "the reply's ingredient beside both settings")
Check.equal(both.steps[0], "Heat the oven to 425°F.", "the reply's step beside both settings")
Check.equal(both.ingredients[0], RecipeUnitConverter.convertAmount(in: "4 lb", to: .metric) + " chicken thighs", "a line scaled and converted")
Check.equal(both.tips, metric.tips, "the tips beside both settings")
Check.equal(both.macros?.servings, 8, "the count beside both settings")

// MARK: - The review

func edit(_ review: inout RecipeEditPendingDiff, _ text: String) {
    let patch = RecipeEditToolCallApplier.apply(edits(text, of: review.proposedRecipe), to: review.proposedRecipe)
    review.merge(patch.changes)
    Check.equal(review.proposedRecipe, patch.recipe, "the review after \(text)")
}
func id(_ review: RecipeEditPendingDiff, _ after: String) -> UUID { review.changes.first { $0.after?.contains(after) == true }!.id }
let start = RecipeEditPendingDiff(recipe: base)
var review = start
edit(&review, "set servings: 8")
Check.equal(review.changes.map(\.section), [.ingredients, .ingredients, .ingredients, .macros], "one change for each scaled line")
let body = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bakes, isReviewEnabled: true)
for change in review.changes { Check.that(body.contains("data-change-id=\"\(change.id.uuidString)\""), "no buttons for \(change)") }

// the first scaled line accepted brings the count, and the rest can still go either way
var one = review
one.accept(id(one, "4 lb"))
Check.equal(one.acceptedRecipe.macros?.servings, 8, "the count after one scaled line")
Check.equal(one.acceptedRecipe.ingredients, ["4 lb chicken thighs", "1 cup rice", "1 tbsp olive oil", "salt"], "the lines after one")
Check.equal(one.changes.count, 2, "the lines left to review")
for change in one.changes { one.reject(change.id) }
Check.that(!one.hasChanges && one.acceptedRecipe.macros?.servings == 8, "the count after the others are rejected")

// rejecting every scaled line takes the count back
var none = review
for text in ["4 lb", "2 cups", "2 tbsp"] {
    Check.equal(none.proposedRecipe.macros?.servings, 8, "the count before \(text) is rejected")
    none.reject(id(none, text))
}
Check.that(!none.hasChanges && none.proposedRecipe == base, "every scaled line rejected")

// the count takes the lines it was scaled with, and a later edit of the food stays in review
var count = review
edit(&count, "add P3: Serve it.")
var refused = count
count.accept(id(count, "Servings: 8"))
Check.equal(count.acceptedRecipe.ingredients, doubled, "the lines after the count")
Check.equal(count.changes.map(\.section), [.steps], "what the count leaves")
refused.reject(id(refused, "Servings: 8"))
Check.equal(refused.proposedRecipe.ingredients, base.ingredients, "the lines after a rejected count")
Check.equal(refused.proposedRecipe.macros, base.macros, "the rejected count")
Check.equal(refused.changes.map(\.section), [.steps], "what a rejected count leaves")

// nutrition beside the count stays in review when a line brings only the count
var fed = start
edit(&fed, "set servings: 8\nset N: 450 kcal")
fed.accept(id(fed, "4 lb"))
Check.equal(fed.acceptedRecipe.macros, RecipeMacros(servings: 8, calories: 500, proteinGrams: 40, carbsGrams: 30, fatGrams: 20), "only the count comes along")
Check.equal(fed.changes.filter { $0.section == .macros }.count, 1, "the calories in review")

// a count set by N stands alone, and so does a converted line
var plain = start
edit(&plain, "set N: 8 servings\nreplace I2: 3 cups | farro")
plain.accept(id(plain, "farro"))
Check.equal(plain.acceptedRecipe.macros?.servings, 4, "a line of the reply brings no count")
var units = start
edit(&units, "set units: metric")
Check.equal(units.changes.map(\.section), [.ingredients, .ingredients, .ingredients, .steps, .tips].filter { section in units.changes.contains { $0.section == section } }, "one change for each converted line")
units.accept(units.changes[0].id)
Check.equal(units.acceptedRecipe.macros, base.macros, "a converted line brings no count")

// a queued edit works on the scaled recipe, and scaling back leaves nothing to review
var queued = review
edit(&queued, "replace I2: 3 cups | farro")
Check.equal(queued.changes.first { $0.after == "3 cups farro" }?.before, "1 cup rice", "a queued edit of a scaled line")
var back = review
edit(&back, "set servings: 4")
Check.that(!back.hasChanges, "scaled there and back")
var more = review
edit(&more, "set units: metric")
Check.equal(more.proposedRecipe.macros?.servings, 8, "units after a count")
for change in more.changes { more.accept(change.id) }
Check.that(!more.hasChanges && more.acceptedRecipe == more.proposedRecipe, "every change accepted")

Check.finish("Edit settings")
SWIFT
run_with_core "$out/main.swift"
