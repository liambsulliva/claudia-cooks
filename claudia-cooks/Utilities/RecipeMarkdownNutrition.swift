//
//  RecipeMarkdownNutrition.swift
//  claudia-cooks
//

import Foundation

//* puts nutrition on a page that has none, and leaves every other line as it was written
enum RecipeMarkdownNutrition {
    static func adding(_ macros: RecipeMacros, to markdown: String) -> String {
        var lines = markdown.components(separatedBy: "\n")
        let numbers = RecipeMacros(
            calories: macros.calories, proteinGrams: macros.proteinGrams, carbsGrams: macros.carbsGrams, fatGrams: macros.fatGrams
        )

        if let section = RecipeMarkdownMacroChart.nutritionSection(in: lines) {
            let hasItems = section.count > 1
            lines.insert(contentsOf: (hasItems ? [] : [""]) + bullets(numbers), at: section.upperBound)
            return lines.joined(separator: "\n")
        }

        let words = RecipeMarkdownMacroChart.words(of: lines)
        while lines.last?.allSatisfy(\.isWhitespace) == true { lines.removeLast() }
        return (lines + ["", "## \(words.nutrition)", ""] + bullets(macros)).joined(separator: "\n")
    }

    private static func bullets(_ macros: RecipeMacros) -> [String] {
        macros.markdownLines.map { "- \($0)" }
    }
}
