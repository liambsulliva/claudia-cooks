//
//  StartScreen.swift
//  claudia-cooks-ios
//

#if DEBUG
import Foundation

//* launched with "-startScreen recipe", opens that screen with the first recipe, for pictures from the simulator
enum StartScreen: String {
    case new, recipe, ingredients, review

    static var chosen: StartScreen? {
        UserDefaults.standard.string(forKey: "startScreen").flatMap(StartScreen.init)
    }

    @MainActor
    func open(in session: RecipeSessionController, library: RecipeLibraryStore) -> [AppScreen] {
        guard self != .new else { return [.newRecipe] }
        guard let recipe = library.recipes.first else { return [] }
        session.open(recipe.id)
        if self == .review, let markdown = library.recipeMarkdown(for: recipe),
           let page = RecipeMarkdownRecipeParser.parse(markdown, framework: recipe.framework) {
            var edit = RecipeEditPendingDiff(recipe: page)
            edit.merge([
                RecipeEditAppliedChange(section: .ingredients, index: 1, before: page.ingredients[1], after: "1 lb extra-firm tofu, crumbled"),
                RecipeEditAppliedChange(section: .ingredients, index: 4, before: page.ingredients[4], after: "1/2 cup vegetable broth"),
            ])
            session.activeBuilder.pendingRecipeEdit = edit
        }
        return [.recipe]
    }
}
#endif
