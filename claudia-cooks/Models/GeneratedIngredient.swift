//
//  GeneratedIngredient.swift
//  claudia-cooks
//

import Foundation

struct GeneratedIngredient: Codable, Equatable, Hashable, Sendable {
    var quantity: String?
    var name: String
    var variant: String?
    //* the language its line is worded in, or nil for the English word order
    var language: RecipeGenerationLanguage?

    private static let invalidNameTokens: Set<String> = [
        "[object object]",
        "object object",
        "undefined",
        "null"
    ]

    var isValidForPersistence: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return false
        }

        return !Self.invalidNameTokens.contains(trimmedName.lowercased())
    }

    /// Markdown ingredient line: quantity, optional catalog variant, and name in natural reading order.
    var displayLine: String {
        if let language {
            let parts = [quantity, name, variant].map { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts[1].isEmpty { return "" }
            if let line = RecipeLanguageLines.line(quantity: parts[0], name: parts[1], variant: parts[2], in: language) { return line }
        }
        let phrase = naturalNamePhrase
        guard !phrase.isEmpty else {
            return ""
        }

        guard let trimmedQuantity = quantity?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedQuantity.isEmpty else {
            return phrase
        }

        if Self.trailingAmounts.contains(trimmedQuantity.lowercased()) {
            return "\(phrase), \(trimmedQuantity.lowercased())"
        }
        return RecipeLanguageLines.joined(trimmedQuantity, before: phrase)
    }

    // amounts that follow their ingredient, as in "salt, to taste"
    private static let trailingAmounts: Set<String> = [
        "to taste", "as needed", "as desired", "as required", "optional", "for garnish", "for serving", "for frying", "for dusting", "for greasing"
    ]

    init(quantity: String? = nil, name: String, variant: String? = nil) {
        self.quantity = quantity
        self.name = name
        self.variant = variant
    }

    static func fromIngredientLine(_ line: String) -> GeneratedIngredient {
        let parsed = IngredientLineParser.parse(line)
        return GeneratedIngredient(quantity: parsed.amount, name: parsed.name, variant: nil)
    }

    //* an ingredient from the cells a model filled, where an empty one can say "none" or "-" and the first two can trade places
    static func fromCells(quantity: String?, name: String?, variant: String?) -> GeneratedIngredient? {
        func cell(_ text: String?) -> String? {
            let text = ModelText.withoutEmphasis((text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            return ModelText.isPlaceholder(text) ? nil : text
        }
        var quantity = cell(quantity)
        guard var name = cell(name) else { return nil }
        var variant = cell(variant)
        if variant?.lowercased() == "optional" { variant = nil }

        func isAmount(_ text: String) -> Bool {
            IngredientLineParser.isAmount(text) || trailingAmounts.contains(text.lowercased())
        }
        if let written = quantity, !isAmount(written), isAmount(name), !written.contains(where: \.isNumber) {
            (quantity, name) = (name, written)
        }
        // "4 pork chops | bone-in" has no cell for the name, so it shares one with the amount
        if let written = quantity, !isAmount(written), !isAmount(name), IngredientCatalogIndex.isNote(name),
           !IngredientCatalogIndex.isNote(fromIngredientLine(written).name), variant.map(IngredientCatalogIndex.isNote) ?? true {
            variant = [name, variant].compactMap { $0 }.joined(separator: ", ")
            (quantity, name) = (nil, written)
        }
        // the amount is in the name, or written twice
        let parsed = fromIngredientLine(name)
        if let amount = parsed.quantity, !ModelText.isPlaceholder(parsed.name) {
            if quantity == nil || quantity?.lowercased() == amount.lowercased() {
                quantity = amount
                name = parsed.name
            }
        }
        if let written = quantity, written.lowercased().hasSuffix(" of"), written.first?.isNumber == true { quantity = String(written.dropLast(3)) }
        return GeneratedIngredient(quantity: quantity, name: name, variant: variant)
    }

    static func sanitized(_ entries: [GeneratedIngredient]) -> [GeneratedIngredient] {
        entries.filter(\.isValidForPersistence)
    }

    private var naturalNamePhrase: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return ""
        }

        guard let trimmedVariant = variant?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedVariant.isEmpty else {
            return trimmedName
        }

        let nameWords = IngredientNameKey.words(trimmedName)
        let match = IngredientCatalogIndex.current.match(in: nameWords)
        let base = match == nil ? trimmedName : trimmedName.lowercased()
        let addition = trimmedVariant.lowercased()
            .replacingOccurrences(of: #"\s*\(.*\)"#, with: "", options: .regularExpression)
            .split(separator: " ")
            .filter { !Set(IngredientNameKey.words(String($0))).isSubset(of: nameWords) }
            .joined(separator: " ")

        guard !addition.isEmpty else {
            return base
        }

        if let match, match.endsName, match.category == .protein || match.key == "garlic",
           let cut = Self.cutNames[IngredientNameKey.key(addition)] {
            return "\(base) \(cut)"
        }
        return "\(addition == "florets" && isSingle ? "floret" : addition) \(base)"
    }

    //* an amount of one or less with no unit, as in 1 or 1/2
    private var isSingle: Bool {
        let amount = quantity?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let number = RecipeNumber.leading(amount[...]), number.end == amount.endIndex else { return false }
        return number.value <= 1
    }

    // the variants that follow their ingredient, as in chicken thighs
    private static let cutNames = [
        "breast": "breasts", "thigh": "thighs", "wing": "wings", "leg": "legs", "drumstick": "drumsticks",
        "chop": "chops", "steak": "steaks", "fillet": "fillets", "clove": "cloves",
        "loin": "loin", "tenderloin": "tenderloin", "shoulder": "shoulder", "belly": "belly", "brisket": "brisket",
        "chuck": "chuck", "side": "side", "stew meat": "stew meat"
    ]
}
