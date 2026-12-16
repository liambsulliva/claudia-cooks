//
//  RecipeNutritionFiller.swift
//  claudia-cooks
//

import Foundation

//* gives saved recipes the nutrition they lack, from the USDA data where it covers them and from the model while it is idle
@MainActor
final class RecipeNutritionFiller {
    static let maxAttempts = 2

    //* saves a page in place of the text it was made from, and returns false when that text has changed or is in use
    typealias Save = (_ page: String, _ original: String, _ recipeID: UUID) -> Bool

    private let libraryStore: RecipeLibraryStore
    private let queue: IngredientContextStore
    private let save: Save
    //* the pages already looked at, so only a changed one is read again
    private var settledPages: [UUID: String] = [:]
    private var waiting: Set<UUID> = []
    private var attempts: [UUID: Int] = [:]

    init(libraryStore: RecipeLibraryStore, queue: IngredientContextStore, save: @escaping Save) {
        self.libraryStore = libraryStore
        self.queue = queue
        self.save = save
    }

    //* the open recipe is asked about right away, and the others once the model has been idle for a while
    func fill(openRecipeID: UUID, isBusy: (UUID) -> Bool) async {
        let recipes = libraryStore.recipes.filter { $0.id == openRecipeID } + libraryStore.recipes.filter { $0.id != openRecipeID }
        for recipe in recipes where !recipe.isBlank && !waiting.contains(recipe.id) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            guard !isBusy(recipe.id), let page = libraryStore.recipeMarkdown(for: recipe), settledPages[recipe.id] != page else {
                continue
            }
            fill(recipe, page: page, isOpen: recipe.id == openRecipeID)
        }
    }

    private func fill(_ saved: SavedRecipe, page: String, isOpen: Bool) {
        guard let recipe = Self.recipeLackingNutrition(saved, page: page) else {
            settledPages[saved.id] = page
            return
        }
        if let macros = RecipeMacroCalculator.calculate(for: recipe, servings: recipe.servingCount) {
            _ = add(macros, to: page, recipeID: saved.id)
            return
        }
        guard attempts[saved.id, default: 0] < Self.maxAttempts else { return }

        let request = RecipeNutritionRequest(recipe: recipe)
        let recipeID = saved.id
        waiting.insert(recipeID)
        queue.enqueue(
            IdleModelWork(
                id: "nutrition:\(recipeID.uuidString)",
                isBackground: !isOpen,
                run: { [weak self] write in
                    let reply = try await write(request.modelRequest) { _ in }
                    guard let self else { return }
                    self.waiting.remove(recipeID)
                    self.attempts[recipeID, default: 0] += 1
                    if let macros = request.macros(from: reply), self.add(macros, to: page, recipeID: recipeID) {
                        self.attempts[recipeID] = nil
                    }
                },
                didDrop: { [weak self] in
                    self?.waiting.remove(recipeID)
                }
            )
        )
    }

    private func add(_ macros: RecipeMacros, to page: String, recipeID: UUID) -> Bool {
        let filled = RecipeMarkdownNutrition.adding(macros, to: page)
        guard save(filled, page, recipeID) else { return false }
        settledPages[recipeID] = filled
        return true
    }

    private static func recipeLackingNutrition(_ saved: SavedRecipe, page: String) -> GeneratedRecipe? {
        guard var recipe = RecipeMarkdownRecipeParser.parse(page, framework: saved.framework),
              recipe.hasMinimumRecipeContent, recipe.macros?.hasNutrition != true else {
            return nil
        }
        // the stored entries keep the amount apart from the name, and count only for lines nobody has typed over
        recipe.ingredientEntries = recipe.ingredients.map { line in
            saved.ingredientEntries.first { $0.displayLine == line } ?? .fromIngredientLine(line)
        }
        return recipe
    }
}
