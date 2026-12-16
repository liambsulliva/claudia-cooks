//
//  TypedIngredientFacts.swift
//  claudia-cooks
//

import Foundation

//* one model request, for a typed ingredient that is absent from the bundled facts table
nonisolated struct TypedIngredientFactsRequest: Equatable, Sendable {
    static let maxCompletionTokens = 128
    static let temperature = 0.2

    let ingredient: String
    let languageName: String?

    init(ingredient: String, languageName: String? = nil) {
        self.ingredient = ingredient
        self.languageName = languageName
    }

    var systemPrompt: String {
        var lines = [
            "You write three short cooking reference lines for one ingredient.",
            "Reply with exactly three lines in plain text and no markdown:",
            "Flavour: <one short sentence on how it tastes and what it pairs with>",
            "Storage: <one short sentence on how to store it, with no day counts or numbers>",
            "Prep: <one short sentence on how to prepare it before cooking>",
            "Do not include calories, nutrition, weights, temperatures, or day counts."
        ]
        if let languageName {
            lines.append("Write the sentences in \(languageName), and keep the labels Flavour:, Storage:, and Prep: in English.")
        }
        return lines.joined(separator: "\n")
    }

    var userPrompt: String {
        "Ingredient: \(ingredient)"
    }

    var modelRequest: IdleModelRequest {
        IdleModelRequest(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            maxCompletionTokens: Self.maxCompletionTokens,
            temperature: Self.temperature
        )
    }
}

enum TypedIngredientFactsText {
    static let maxLineLength = 240

    private enum Field {
        case flavour
        case storage
        case prep
    }

    //* parses Flavour, Storage and Prep lines into a record with all numeric fields left nil
    static func parse(_ raw: String, name: String) -> IngredientFacts? {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !displayName.isEmpty else {
            return nil
        }

        var values: [Field: [String]] = [:]
        var current: Field?

        let cleaned = ModelText.cleaned(raw)
        if let object = ModelValue.values(in: cleaned).first(where: { $0.members != nil }) {
            for member in object.members ?? [] {
                if let field = labelledField(in: "\(member.key):")?.field, let text = member.value.text { values[field, default: []].append(text) }
            }
        }
        // all three can come on one line
        let lines = values.isEmpty ? inlineLabel.replacing(in: cleaned, with: "\n$1") : ""

        for rawLine in lines.split(whereSeparator: \.isNewline) {
            let line = cleanLine(String(rawLine))
            guard !line.isEmpty else {
                continue
            }

            if let match = labelledField(in: line) {
                current = match.field
                if !match.value.isEmpty {
                    values[match.field, default: []].append(match.value)
                }
            } else if let current {
                values[current, default: []].append(line)
            }
        }

        guard let flavour = joined(values[.flavour]),
              let storage = joined(values[.storage]),
              let prep = joined(values[.prep]) else {
            return nil
        }

        return IngredientFacts(
            name: displayName,
            flavour: flavour,
            storage: storage,
            prep: prep,
            per100g: nil,
            gramsPerCup: nil,
            fridgeDays: nil,
            sources: nil
        )
    }

    private static func cleanLine(_ raw: String) -> String {
        var line = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        while let first = line.first, "-*#>•".contains(first) {
            line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        if let dot = line.firstIndex(of: "."),
           dot > line.startIndex,
           line[..<dot].allSatisfy(\.isNumber) {
            line = String(line[line.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
        }

        return line
    }

    private static func labelledField(in line: String) -> (field: Field, value: String)? {
        guard let groups = label.groups(in: line), let name = groups[1]?.lowercased() else {
            return nil
        }
        let field: Field = name.hasPrefix("stor") || name.hasPrefix("con") || name.hasPrefix("auf") ? .storage
            : name.hasPrefix("pr") || name.hasPrefix("zub") ? .prep : .flavour
        return (field, (groups[2] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static let names = "flavou?r(?: profile)?|taste|sabor|go[ûu]t|geschmack|sapore"
        + "|storage|storing|store|conservaci[oó]n|conservation|conservazione|conserva[cç][aã]o|aufbewahrung"
        + "|prep|preparation|preparing|preparaci[oó]n|pr[ée]paration|preparazione|preparo|zubereitung"
    private static let label = ModelPattern("^(\(names))\\s*(?:[:：]|\\s[-–—]\\s)\\s*(.*)$")
    private static let inlineLabel = ModelPattern("(?<=[.。!])\\s+((?:\\*\\*)?(?:\(names))(?:\\*\\*)?\\s*[:：])")

    private static func joined(_ parts: [String]?) -> String? {
        guard let parts, !parts.isEmpty else {
            return nil
        }
        let text = String(parts.joined(separator: " ").prefix(maxLineLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
