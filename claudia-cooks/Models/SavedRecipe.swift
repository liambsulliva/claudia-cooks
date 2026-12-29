//
//  SavedRecipe.swift
//  claudia-cooks
//

import Foundation

struct SavedRecipe: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var framework: RecipeFramework
    var createdAt: Date
    var updatedAt: Date
    var fileName: String
    var isBlank: Bool = false
    var selections: StoredRecipeSelections = StoredRecipeSelections()
    var ingredientEntries: [GeneratedIngredient] = []
    var original: RecipeOriginal?
    //* the files an imported recipe came from
    var source: RecipeSource?
    //* changes from an import that nobody has accepted or rejected yet
    var review: RecipeEditPendingDiff?

    //* true from the drop until the model has read the file
    var isImporting: Bool { source?.isRead == false }

    func withNewID() -> SavedRecipe {
        SavedRecipe(
            id: UUID(), title: title, framework: framework, createdAt: createdAt, updatedAt: updatedAt, fileName: fileName,
            isBlank: isBlank, selections: selections, ingredientEntries: ingredientEntries, original: original
        )
    }
}

//* the text a recipe was written with before its servings or units changed, so going back gives it word for word
struct RecipeOriginal: Codable, Hashable {
    var markdown: String
    //* the units the written text counts as, and the ones the page was switched to
    var system: CookingMeasurementSystem?
    var shownSystem: CookingMeasurementSystem?
}
