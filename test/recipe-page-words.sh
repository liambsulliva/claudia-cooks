#!/bin/sh
# checks the page's own words in every language, and that a saved page still says which language it is in
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

func list(_ words: RecipePageWords) -> [String] { Mirror(reflecting: words).children.compactMap { $0.value as? String } }

for language in RecipeGenerationLanguage.allCases {
    let words = language.pageWords
    Check.that(list(words).count == 13 && !list(words).contains(""), "\(language) misses a word")
    for (heading, field) in [(words.ingredients, RecipeField.ingredients), (words.steps, .steps), (words.tips, .tips), (words.nutrition, .nutrition)] {
        Check.equal(RecipeFieldLabel.section(named: heading), field, "\(language) \(heading)")
    }
    Check.equal(RecipePageWords.language(ofHeadings: [words.ingredients, words.steps]), language, "\(language) by its first two headings")

    var recipe = GeneratedRecipe(
        title: "Rice", summary: "Quick.", macros: RecipeMacros(servings: 4, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22),
        ingredients: ["2 cups rice"], steps: ["Cook."], tips: ["Rest it."], language: language
    )
    for macros in [recipe.macros, RecipeMacros(servings: 6), nil] {
        recipe.macros = macros
        let page = RecipeMarkdownRenderer.render(recipe: recipe, framework: .bowls)
        for heading in [words.ingredients, words.steps, words.tips] { Check.that(page.contains("## \(heading)\n"), "\(language) misses \(heading)") }
        Check.equal(RecipeMarkdownRecipeParser.parse(page, framework: .bowls), recipe, "\(language) read back")
        Check.equal(RecipeMarkdownIngredientsParser.ingredients(from: page), ["2 cups rice"], "\(language) ingredients")
        let body = RecipeMarkdownDocument.bodyHTML(markdown: page, framework: .bowls)
        Check.equal(body.contains("macro-chart"), macros != nil, "\(language) chart")
        Check.that(!body.contains("<h2>\(MarkdownToHTML.escapeHTML(words.nutrition))"), "\(language) keeps the nutrition list")
        if macros?.hasNutrition == true {
            for word in [words.protein, words.carbs, words.fat, words.perServing, words.estimated] { Check.that(body.contains(">\(word)<"), "\(language) chart misses \(word)") }
        }
    }

    // the notes of a page that is still being written are no ingredient and no step
    let empty = RecipeMarkdownRenderer.render(recipe: GeneratedRecipe(title: "Rice", summary: "Quick.", ingredients: [], steps: [], tips: [], language: language), framework: .bowls)
    Check.that(empty.contains(words.noIngredients) && empty.contains(words.noSteps), "\(language) notes:\n\(empty)")
    let read = RecipeMarkdownRecipeParser.parse(empty + "\n1. Cook.", framework: .bowls)
    Check.that((read?.ingredients ?? []).isEmpty && (read?.steps ?? ["Cook."]) == ["Cook."], "\(language) reads its notes as \(outline(read))")
    Check.equal(RecipeMarkdownIngredientsParser.ingredients(from: empty), [], "\(language) reads its note as an ingredient")

    let diff = RecipeMarkdownDiffRenderer.body(pendingDiff: RecipeEditPendingDiff(recipe: recipe), framework: .bowls, isReviewEnabled: true)
    Check.that(diff.contains("<h2>\(MarkdownToHTML.escapeHTML(words.steps))</h2>"), "\(language) review")

    let data = try! JSONEncoder().encode(recipe)
    Check.equal(try! JSONDecoder().decode(GeneratedRecipe.self, from: data).language, language, "\(language) decoded")
}

// headings typed by hand, where most of them decide
for (headings, language) in [
    (["Zutaten", "Schritte"], RecipeGenerationLanguage.german), (["Zutaten", "Schritte", "Nutrition"], .german), (["Ingredients", "Method"], .english),
    (["Storage"], .english), ([], .english), (["INGREDIENTES", "Pasos"], .spanish), (["ingredientes", "modo de preparo"], .portuguese)
] { Check.equal(RecipePageWords.language(ofHeadings: headings), language, "\(headings)") }

Check.finish("Page words")
SWIFT
. test/lib/build-core.sh
run_with_core "$out/main.swift"
