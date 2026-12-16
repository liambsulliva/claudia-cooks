//
//  RecipeLineFormatParser.swift
//  claudia-cooks
//

import Foundation

enum RecipeLineFormatParser {
    //* which rule took each line of a reply, and the lines none could place
    struct Report: Equatable {
        enum Rule: String {
            case label, item, continuation, paragraph, nutrition, extra, subheading, detail, fence, rule, chatter, duplicate
        }

        struct Entry: Equatable {
            var rule: Rule
            var line: String
        }

        var entries: [Entry] = []
        var unplaced: [String] = []

        mutating func note(_ rule: Rule, _ line: String) { entries.append(Entry(rule: rule, line: line)) }
    }

    //* parses line-delimited or plain markdown recipe text into a partial or complete GeneratedRecipe
    static func parseRecipe(_ text: String) -> GeneratedRecipe? {
        parse(text).recipe
    }

    //* expecting names the list the reply was asked for, for one that leaves its label out
    static func parse(_ text: String, expecting: RecipeField? = nil, isComplete: Bool = false) -> (recipe: GeneratedRecipe?, report: Report) {
        var reader = RecipeLineReader(expecting: expecting)
        var lines = ModelText.cleaned(text, keepsOpenThinking: isComplete).components(separatedBy: "\n")
        if !isComplete, let last = lines.last, RecipeLineReader.isUndecided(last) { lines.removeLast() }
        for line in lines {
            reader.read(line)
            if reader.isFinished { break }
        }
        return (reader.recipe(isComplete: isComplete), reader.report)
    }

    //* formats a GeneratedRecipe into compact numbered Arm D text for fresh-edit fallback
    static func formatRecipe(_ recipe: GeneratedRecipe) -> String {
        var lines: [String] = [
            "T: \(recipe.title)",
            "S: \(recipe.summary)",
            "I:"
        ]

        let entries = GeneratedIngredient.sanitized(recipe.ingredientEntries)
        if !entries.isEmpty {
            for (index, entry) in entries.enumerated() {
                let qty = entry.quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let variant = entry.variant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if variant.isEmpty {
                    lines.append("\(index + 1). \(qty) | \(name)")
                } else {
                    lines.append("\(index + 1). \(qty) | \(name) | \(variant)")
                }
            }
        } else {
            for (index, line) in recipe.ingredients.enumerated() {
                let entry = GeneratedIngredient.fromIngredientLine(line)
                let qty = entry.quantity ?? ""
                lines.append("\(index + 1). \(qty) | \(entry.name)")
            }
        }

        lines.append("P:")
        for (index, step) in recipe.steps.enumerated() {
            lines.append("\(index + 1). \(step)")
        }

        if !recipe.tips.isEmpty {
            lines.append("K:")
            for (index, tip) in recipe.tips.enumerated() {
                lines.append("\(index + 1). \(tip)")
            }
        }

        lines += recipe.extras.map { "X: \($0)" }

        if let macros = recipe.macros, macros.hasMinimumContent,
           let servings = macros.servings,
           let calories = macros.calories,
           let protein = macros.proteinGrams,
           let carbs = macros.carbsGrams,
           let fat = macros.fatGrams {
            lines.append("N: \(servings) servings, \(calories) kcal, \(protein) P, \(carbs) C, \(fat) F")
        }

        return lines.joined(separator: "\n")
    }

    //* parses Arm G4/G3 plain-text edit lines into RecipeEditToolCall operations
    static func parseEditLines(_ text: String) -> [RecipeEditToolCall] {
        ModelText.cleaned(text).components(separatedBy: "\n").flatMap { raw -> [RecipeEditToolCall] in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !ModelText.isFence(line) else { return [] }

            let extra = editExtra.replacing(in: line, with: "")
            if let layers = RecipeLayers.body(of: extra), !layers.isEmpty {
                return [RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: layers))]
            }
            return RecipeEditLineReader.calls(in: line)
        }
    }

    private static let editExtra = ModelPattern(#"^(?:set\s+)?(?:X\s*:\s*)?"#)

    static func parseIngredientColumns(_ raw: String) -> GeneratedIngredient? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let parts = trimmed.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        if parts.count >= 2 {
            let quantity = parts[0].isEmpty ? nil : parts[0]
            let name = parts[1]
            let variant = parts.count >= 3 && !parts[2].isEmpty ? parts[2] : nil

            if !name.isEmpty {
                return GeneratedIngredient(quantity: quantity, name: name, variant: variant)
            }
        }

        return GeneratedIngredient.fromIngredientLine(trimmed)
    }

    static func parseMacrosLine(_ raw: String) -> RecipeMacros? {
        let servings = firstInt(matching: #"(\d+)\s*(?:servings?|serves?|yield|porciones?|portions?|人前|인분|份)"#, in: raw)
            ?? firstInt(matching: #"^\s*(\d+)\b"#, in: raw)
        let calories = firstInt(matching: #"(\d+)\s*(?:kcal|cal(?:ories)?)"#, in: raw)
        let protein = firstInt(matching: #"(\d+)\s*(?:g\s*)?P\b"#, in: raw)
            ?? firstInt(matching: #"protein\s*[:=]?\s*(\d+)"#, in: raw)
        let carbs = firstInt(matching: #"(\d+)\s*(?:g\s*)?C\b"#, in: raw)
            ?? firstInt(matching: #"carbs?\s*[:=]?\s*(\d+)"#, in: raw)
        let fat = firstInt(matching: #"(\d+)\s*(?:g\s*)?F\b"#, in: raw)
            ?? firstInt(matching: #"fat\s*[:=]?\s*(\d+)"#, in: raw)

        let macros = RecipeMacros(
            servings: servings,
            calories: calories,
            proteinGrams: protein,
            carbsGrams: carbs,
            fatGrams: fat
        )

        return macros.hasMinimumContent ? macros : nil
    }

    static func formatMacrosSummary(_ macros: RecipeMacros) -> String {
        macros.markdownLines.joined(separator: ", ")
    }

    private static func firstInt(matching pattern: String, in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }
}
