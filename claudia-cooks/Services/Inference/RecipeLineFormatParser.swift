//
//  RecipeLineFormatParser.swift
//  claudia-cooks
//

import Foundation

enum RecipeLineFormatParser {
    private enum Section {
        case ingredients
        case steps
        case tips
    }

    //* parses Arm D line-delimited recipe text into a partial or complete GeneratedRecipe
    static func parseRecipe(_ text: String) -> GeneratedRecipe? {
        let normalized = stripFences(text)
        let lines = normalized
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            return nil
        }

        var title: String?
        var summary = ""
        var ingredientEntries: [GeneratedIngredient] = []
        var steps: [String] = []
        var tips: [String] = []
        var extras: [String] = []
        var macros: RecipeMacros?
        var section: Section?

        for line in lines {
            if let value = markerValue(prefix: "T:", in: line) {
                title = value
                section = nil
                continue
            }

            if let value = markerValue(prefix: "S:", in: line) {
                summary = value
                section = nil
                continue
            }

            if isSectionHeader("I", line: line) {
                section = .ingredients
                continue
            }

            if isSectionHeader("P", line: line) {
                section = .steps
                continue
            }

            if isSectionHeader("K", line: line) {
                section = .tips
                continue
            }

            if let value = markerValue(prefix: "X:", in: line) {
                extras.append(value)
                section = nil
                continue
            }

            if let value = markerValue(prefix: "N:", in: line) {
                if let parsedMacros = parseMacrosLine(value) {
                    macros = parsedMacros
                }
                section = nil
                continue
            }

            guard let activeSection = section else {
                continue
            }

            let isNewItem = hasListPrefix(line)
            let content = stripListPrefix(line)
            guard !content.isEmpty else {
                continue
            }

            switch activeSection {
            case .ingredients:
                if let entry = parseIngredientColumns(content) {
                    ingredientEntries.append(entry)
                }
            case .steps:
                if !isNewItem, !steps.isEmpty {
                    steps[steps.count - 1] += " \(content)"
                } else {
                    steps.append(content)
                }
            case .tips:
                if !isNewItem, !tips.isEmpty {
                    tips[tips.count - 1] += " \(content)"
                } else {
                    tips.append(content)
                }
            }
        }

        let sanitizedEntries = GeneratedIngredient.sanitized(ingredientEntries)
        let displayLines = sanitizedEntries.map(\.displayLine).filter { !$0.isEmpty }

        guard title != nil || !summary.isEmpty || !displayLines.isEmpty || !steps.isEmpty || !tips.isEmpty || macros != nil else {
            return nil
        }

        return GeneratedRecipe(
            title: title ?? "Generating recipe…",
            summary: summary,
            macros: macros,
            ingredients: displayLines,
            ingredientEntries: sanitizedEntries,
            steps: steps,
            tips: tips,
            extras: RecipeFigure.generated(extras)
        )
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
        let normalized = stripFences(text)
        let lines = normalized
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var calls: [RecipeEditToolCall] = []

        for line in lines {
            if let value = prefixValue("set T:", in: line) ?? prefixValue("T:", in: line) {
                calls.append(RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: value)))
                continue
            }

            if let value = prefixValue("set S:", in: line) ?? prefixValue("S:", in: line) {
                calls.append(RecipeEditToolCall(name: "set_summary", arguments: RecipeEditToolArguments(to: value)))
                continue
            }

            if let value = prefixValue("set N:", in: line) ?? prefixValue("N:", in: line),
               let macros = parseMacrosLine(value) {
                calls.append(
                    RecipeEditToolCall(
                        name: "set_macros",
                        arguments: RecipeEditToolArguments(to: formatMacrosSummary(macros), macros: macros)
                    )
                )
                continue
            }

            let extra = prefixValue("set X:", in: line) ?? prefixValue("X:", in: line) ?? prefixValue("set ", in: line) ?? line
            if let layers = RecipeLayers.body(of: extra), !layers.isEmpty {
                calls.append(RecipeEditToolCall(name: "set_layers", arguments: RecipeEditToolArguments(to: layers)))
                continue
            }

            if let call = parseListEditLine(line) {
                calls.append(call)
            }
        }

        return calls
    }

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

    private static func parseListEditLine(_ line: String) -> RecipeEditToolCall? {
        let tokens = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else {
            return nil
        }

        let verb = tokens[0].lowercased()
        let rest = tokens.count > 1 ? String(tokens[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""

        if verb == "remove" || verb == "delete" {
            guard let target = parseTargetToken(rest) else {
                return nil
            }
            return RecipeEditToolCall(
                name: "remove_\(target.sectionName)",
                arguments: RecipeEditToolArguments(index: target.index)
            )
        }

        if verb == "replace" || verb == "update" || verb == "add" || verb == "insert" {
            guard let colon = rest.firstIndex(of: ":") else {
                return nil
            }
            let targetPart = String(rest[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = String(rest[rest.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payload.isEmpty, let target = parseTargetToken(targetPart) else {
                return nil
            }
            let opName = (verb == "add" || verb == "insert") ? "add_\(target.sectionName)" : "replace_\(target.sectionName)"
            let ingredient = target.section == .ingredients ? parseIngredientColumns(payload) : nil
            let displayText = ingredient?.displayLine ?? payload
            return RecipeEditToolCall(
                name: opName,
                arguments: RecipeEditToolArguments(
                    index: target.index,
                    to: displayText,
                    ingredientEntry: ingredient
                )
            )
        }

        //! handle shorthand "<I|P|K><index>: <text>" as implicit replace
        if let colon = line.firstIndex(of: ":") {
            let targetPart = String(line[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !payload.isEmpty, let target = parseTargetToken(targetPart), target.index > 0 {
                let ingredient = target.section == .ingredients ? parseIngredientColumns(payload) : nil
                let displayText = ingredient?.displayLine ?? payload
                return RecipeEditToolCall(
                    name: "replace_\(target.sectionName)",
                    arguments: RecipeEditToolArguments(
                        index: target.index,
                        to: displayText,
                        ingredientEntry: ingredient
                    )
                )
            }
        }

        return nil
    }

    private struct TargetSpec {
        let section: RecipeEditSection
        let sectionName: String
        let index: Int
    }

    private static func parseTargetToken(_ raw: String) -> TargetSpec? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ":."))
        guard let first = cleaned.first else {
            return nil
        }

        let section: RecipeEditSection
        let sectionName: String
        switch first.uppercased() {
        case "I":
            section = .ingredients
            sectionName = "ingredient"
        case "P":
            section = .steps
            sectionName = "step"
        case "K":
            section = .tips
            sectionName = "tip"
        default:
            return nil
        }

        let indexPart = cleaned.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = Int(indexPart), index >= 0 else {
            return nil
        }

        return TargetSpec(section: section, sectionName: sectionName, index: index)
    }

    private static func stripFences(_ text: String) -> String {
        var working = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if working.hasPrefix("```") {
            if let newline = working.firstIndex(of: "\n") {
                working = String(working[working.index(after: newline)...])
            }
            if let endFence = working.range(of: "```", options: .backwards) {
                working = String(working[..<endFence.lowerBound])
            }
        }
        return working.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func markerValue(prefix: String, in line: String) -> String? {
        guard line.count >= prefix.count,
              line.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame else {
            return nil
        }
        let rest = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? nil : rest
    }

    private static func prefixValue(_ prefix: String, in line: String) -> String? {
        markerValue(prefix: prefix, in: line)
    }

    private static func isSectionHeader(_ letter: String, line: String) -> Bool {
        let upper = line.uppercased()
        return upper == "\(letter):" || upper == letter
    }

    private static func hasListPrefix(_ line: String) -> Bool {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return true
        }
        var index = line.startIndex
        var sawDigit = false
        while index < line.endIndex, line[index].isNumber {
            sawDigit = true
            index = line.index(after: index)
        }
        return sawDigit && index < line.endIndex && (line[index] == "." || line[index] == ")")
    }

    private static func stripListPrefix(_ line: String) -> String {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return String(line.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var index = line.startIndex
        var sawDigit = false
        while index < line.endIndex, line[index].isNumber {
            sawDigit = true
            index = line.index(after: index)
        }
        if sawDigit, index < line.endIndex, (line[index] == "." || line[index] == ")") {
            return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return line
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
