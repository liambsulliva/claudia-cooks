//
//  RecipeGenerationLanguagePreferenceStore.swift
//  claudia-cooks
//

import Foundation
import NaturalLanguage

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

    //* the language for an edit, which is the recipe's own unless the request names another
    static func language(forEditing recipe: GeneratedRecipe, request: String) -> RecipeGenerationLanguage {
        let preferred = preferredLanguage
        let own = writtenLanguage(of: recipe, preferred: preferred) ?? preferred
        return own.requested(in: request) ?? own
    }

    //* the language the recipe's sentences are in, or nil when they are too few or too close to call
    private static func writtenLanguage(of recipe: GeneratedRecipe, preferred: RecipeGenerationLanguage) -> RecipeGenerationLanguage? {
        let text = ([recipe.title, recipe.summary] + recipe.steps).joined(separator: "\n")
        guard !isEnglish(text) else { return .english }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = RecipeGenerationLanguage.allCases.map(\.recognizerLanguage)
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.8,
              let language = RecipeGenerationLanguage.allCases.first(where: { $0.recognizerLanguage == best.key }) else { return nil }
        guard [.simplifiedChinese, .traditionalChinese].contains(language) else { return language }
        return chineseScript(of: text) ?? ([.simplifiedChinese, .traditionalChinese].contains(preferred) ? preferred : language)
    }

    //* the recognizer takes an English recipe for Spanish when enough of its foods are, and these words are in no other language here
    private static func isEnglish(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }
        let count = words.count { ["the", "with", "until", "then", "into"].contains($0) }
        return count >= 2 && count * 12 >= words.count
    }

    //* the script whose own characters the text holds more of, or nil when every character belongs to both
    private static func chineseScript(of text: String) -> RecipeGenerationLanguage? {
        func changes(_ transform: String) -> Int {
            zip(text, text.applyingTransform(StringTransform(transform), reverse: false) ?? text).count { $0 != $1 }
        }
        let traditional = changes("Hant-Hans")
        let simplified = changes("Hans-Hant")
        return traditional == simplified ? nil : traditional > simplified ? .traditionalChinese : .simplifiedChinese
    }
}
