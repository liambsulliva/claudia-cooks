#!/bin/sh
# checks that the cost shows on the page with or without a chart, and never reaches the saved recipe
set -eu
. "$(dirname "$0")/lib/webkit/run-page.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
@testable import ClaudiaCore

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 120) { fatalError("the page took too long") }

let page = PaperPage()
await page.load()
let cost = "<div class=\"cost\"><div class=\"cost-row\"><span>Used</span><b>$6.48</b></div></div>"
func setCost(_ html: String) async { await page.run(RecipeMarkdownDocument.costJavaScript(html)) }
func count(_ selector: String, _ expected: Int, _ what: String) async {
    let found = await page.text("document.querySelectorAll('\(selector)').length")
    Check.equal(found, "\(expected)", what)
}

let full = RecipeMacros(servings: 4, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22)
for (what, macros) in [("no nutrition", nil), ("servings alone", RecipeMacros(servings: 4)), ("a chart", full)] as [(String, RecipeMacros?)] {
    let recipe = GeneratedRecipe(title: "Rice", summary: "Quick.", macros: macros, ingredients: ["2 cups rice", "1 lb chicken"], steps: ["Cook."], tips: ["Rest it."])
    await setCost("")
    await page.open(RecipeMarkdownRenderer.render(recipe: recipe, framework: .bowls))
    let saved = await page.resave()
    await count(".cost", 0, "\(what), a cost with prices off")

    await setCost(cost)
    await count(".macro-chart:not([hidden]) > .cost", 1, "\(what), the cost")
    let isAbove = await page.isTrue("document.querySelector('.macro-chart').nextElementSibling.tagName === 'H2'")
    Check.that(isAbove, "\(what), the cost is not above the ingredients")
    let withCost = await page.resave()
    Check.equal(withCost, saved, "\(what), saved with the cost")

    await page.redraw()
    await count(".macro-chart > .cost", 1, "\(what), the cost after a new body")
    await page.select(Spot("ul li", -1))
    let typed = await page.type(" and beans")
    Check.that(typed.contains("and beans") && !typed.contains("6.48") && !typed.contains("macro-chart"), "\(what), typing saved\n\(typed)")
    await setCost(cost.replacingOccurrences(of: "6.48", with: "7.10"))
    let shown = await page.text("document.querySelector('.cost b').textContent")
    Check.equal(shown, "$7.10", "\(what), a new cost")

    await setCost("")
    await count(".cost, .macro-chart[data-cost-only]", 0, "\(what), the cost after prices are turned off")
    await count(".macro-chart[hidden]", what == "servings alone" ? 1 : 0, "\(what), the hidden servings")
    let after = await page.resave()
    Check.equal(after, typed, "\(what), saved with prices off again")
    let errors = await page.errors()
    Check.equal(errors, [], "\(what), script errors")
}

// a review draws the old and new page together, with no cost
await setCost(cost)
await page.run("window.claudiaUpdateBody('<h2>Ingredients</h2><ul class=\"diff-list\"><li data-change-id=\"1\">rice</li></ul>', false, '', false);")
await count(".cost", 0, "a cost in a review")

Check.finish("Cost on the paper")
SWIFT
run_with_page "$out/main.swift"
