//
//  RecipeGenerationLanguagePreferenceStore.swift
//  claudia-cooks
//

import Foundation

enum RecipeGenerationLanguagePreferenceStore: Sendable {
    static let userDefaultsKey = "preferredRecipeGenerationLanguage"
    static let defaultChoice = RecipeLanguageChoice.language(.default)

    static var choice: RecipeLanguageChoice {
        UserDefaults.standard.string(forKey: userDefaultsKey).flatMap(RecipeLanguageChoice.init(rawValue:)) ?? defaultChoice
    }

    static var preferredLanguage: RecipeGenerationLanguage { choice.language }

    //* the language for one new recipe, which its typed request can change
    static func language(for selections: RecipeSelections?) -> RecipeGenerationLanguage {
        let preferred = preferredLanguage
        return selections.flatMap { preferred.requested(in: $0.normalizedCustomPrompt) } ?? preferred
    }
}
