//
//  RecipeImporter.swift
//  claudia-cooks
//

import Foundation

struct RecipeImportResult {
    var recipe: GeneratedRecipe
    var framework: RecipeFramework?
    //* nil when the file backs up every line
    var review: RecipeEditPendingDiff?
}

//* has the model copy a file into a recipe, then checks the copy against the file
@MainActor
struct RecipeImporter {
    let model: any RecipeTextProviding

    func read(
        _ text: RecipeImportText,
        includeMacros: Bool,
        onStart: () -> Void,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> RecipeImportResult {
        guard !text.isEmpty else { throw RecipeImportError.unreadable }
        let request = try RecipeImportPrompt.request(for: text, contextLength: model.contextLength)
        let (reply, checked) = try await copy(of: text, asking: request, onStart: onStart, onPartial: onPartial)
        var recipe = checked.recipe
        var changes = checked.changes

        let hasFewAmounts = recipe.ingredientEntries.count { $0.quantity == nil } * 2 > recipe.ingredientEntries.count
        let unlisted = RecipeImportCheck.unlisted(in: recipe)
        if reply.leavesSomethingOut || hasFewAmounts || !unlisted.isEmpty || RecipeImportCheck.stopsEarly(recipe) {
            do {
                let filled = try await model.writeText(RecipeImportPrompt.fillRequest(for: recipe, unlisted: unlisted), onStart: {}, onPartialText: { _ in })
                changes += RecipeImportCheck.fills(in: filled, for: recipe).filter { fill in !changes.contains { $0.after == fill.after } }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // the copy is whole without its gaps filled
            }
        }

        let language = recipe.writtenLanguage()
        recipe.language = language ?? .english
        recipe.title = RecipeTitleCase.title(recipe.title, in: language)
        let servings = recipe.servingCount
        if recipe.macros?.hasNutrition == true {
            recipe.macros?.servings = servings
        } else {
            recipe.macros = RecipeMacroCalculator.finalMacros(for: recipe, includeMacros: includeMacros, servings: servings)
        }
        var review = RecipeEditPendingDiff(recipe: recipe)
        review.merge(changes)
        return RecipeImportResult(recipe: recipe, framework: reply.framework, review: review.hasChanges ? review : nil)
    }

    private typealias Checked = (recipe: GeneratedRecipe, changes: [RecipeEditAppliedChange])

    //* asks a second time when the first copy has no recipe that stands on lines from the file
    private func copy(
        of text: RecipeImportText,
        asking request: IdleModelRequest,
        onStart: () -> Void,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> (RecipeImportReply, Checked) {
        let check = RecipeImportCheck(text)
        var error = RecipeImportError.noRecipe
        for request in [request, RecipeImportPrompt.retry(request)] {
            let written = try await model.writeText(request, onStart: onStart, onPartialText: onPartial)
            let reply = RecipeImportReply(written, isComplete: true)
            // the last line is missing from a reply that ran into its cap
            if reply.missing == nil, RecipeImportPrompt.tokens(in: written) * 10 >= request.maxCompletionTokens * 9 { throw RecipeImportError.tooLong }
            guard let copy = reply.recipe else { continue }
            let checked = check.review(copy)
            if checked.recipe.hasMinimumRecipeContent { return (reply, checked) }
            switch (checked.recipe.ingredientEntries.count, checked.recipe.steps.count) {
            case (2..., 0): error = .noSteps
            case (0, 2...): error = .noIngredients
            default: break
            }
        }
        throw error
    }
}
