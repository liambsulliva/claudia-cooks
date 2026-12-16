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
    private var waiting: [UUID: String] = [:]
    private var attempts: [UUID: (page: String, count: Int)] = [:]

    init(libraryStore: RecipeLibraryStore, queue: IngredientContextStore, save: @escaping Save) {
        self.libraryStore = libraryStore
        self.queue = queue
        self.save = save
    }

    //* the open recipe is asked about right away, and the others once the model has been idle for a while
    func fill(openRecipeID: UUID, isBusy: (UUID) -> Bool) async {
        let recipes = libraryStore.recipes.filter { $0.id == openRecipeID } + libraryStore.recipes.filter { $0.id != openRecipeID }
        for recipe in recipes where !recipe.isBlank {
            await Task.yield()
            guard !Task.isCancelled else { return }
            guard !isBusy(recipe.id), let page = libraryStore.recipeMarkdown(for: recipe),
                  settledPages[recipe.id] != page, waiting[recipe.id] != page else {
                continue
            }
            fill(recipe, page: page, isOpen: recipe.id == openRecipeID)
        }
    }

    private func fill(_ saved: SavedRecipe, page: String, isOpen: Bool) {
        waiting[saved.id] = nil
        if attempts[saved.id]?.page != page { attempts[saved.id] = nil }
        guard let recipe = Self.recipeLackingNutrition(saved, page: page) else {
            settledPages[saved.id] = page
            return
        }
        if let macros = RecipeMacroCalculator.calculate(for: recipe, servings: recipe.servingCount) {
            _ = add(macros, to: page, recipeID: saved.id)
            return
        }
        guard (attempts[saved.id]?.count ?? 0) < Self.maxAttempts else { return }

        let request = RecipeNutritionRequest(recipe: recipe)
        let recipeID = saved.id
        waiting[recipeID] = page
        queue.enqueue(
            IdleModelWork(
                id: "nutrition:\(UUID().uuidString)",
                isBackground: !isOpen,
                run: { [weak self] write in
                    guard self?.waiting[recipeID] == page else { return }
                    guard MacroCalculationsPreferenceStore.isEnabled else {
                        self?.waiting[recipeID] = nil
                        return
                    }
                    let reply = try await write(request.modelRequest) { _ in }
                    guard let self, self.waiting[recipeID] == page else { return }
                    self.waiting[recipeID] = nil
                    self.attempts[recipeID, default: (page, 0)].count += 1
                    if let macros = request.macros(from: reply), self.add(macros, to: page, recipeID: recipeID) {
                        self.attempts[recipeID] = nil
                    }
                },
                didDrop: { [weak self] in
                    if self?.waiting[recipeID] == page { self?.waiting[recipeID] = nil }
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
