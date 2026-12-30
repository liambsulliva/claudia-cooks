//
//  FirstUse.swift
//  claudia-cooks
//

import Foundation

//* does the slow work of the first recipe and the first sheet once the list is on screen, in short pieces
enum FirstUse {
    private(set) static var isPrepared = false

    static func prepare(for library: RecipeLibraryStore) async {
        guard !isPrepared, await pause(250) else { return }
        isPrepared = true
        PaperPages.shared.prepare()

        let pieces: [() -> Void] = [
            { _ = IngredientFactsLibrary.shared },
            { _ = BareTemperature.scale(in: "Bake at 350°F") },
            { _ = ChipDuration("10 minutes") },
            { _ = RecipeUnitConverter.convertAmount(in: "1 cup rice", to: .metric) },
            { _ = RecipeServingsScaler.scaleText("Stir in 1 to 2 cups of water.", by: 2) },
            { _ = RecipeServingsScaler.scaleLine("2 cloves garlic, minced", by: 2) },
            { renderNewestRecipe(of: library) }
        ]
        for piece in pieces {
            guard await pause(20) else { return }
            piece()
        }

        await IngredientGraphMarkdown.warm(library.recipes)
        guard await pause(20) else { return }
        _ = IngredientGraphBuilder.build(recipes: library.recipes, language: RecipeGenerationLanguagePreferenceStore.preferredLanguage)
    }

    //* compiles the page's patterns and draws the icons of the recipe most likely to be opened
    private static func renderNewestRecipe(of library: RecipeLibraryStore) {
        guard let recipe = library.recipes.first(where: { !$0.isBlank }), let markdown = library.recipeMarkdown(for: recipe) else { return }
        _ = RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: recipe.framework, scene: .off)
    }

    private static func pause(_ milliseconds: Int) async -> Bool {
        (try? await Task.sleep(for: .milliseconds(milliseconds))) != nil
    }
}
