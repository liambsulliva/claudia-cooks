//
//  GeneratedIngredient.swift
//  claudia-cooks
//

import Foundation

struct GeneratedIngredient: Codable, Equatable, Hashable, Sendable {
    var quantity: String?
    var name: String
    var variant: String?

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
        let phrase = naturalNamePhrase
        guard !phrase.isEmpty else {
            return ""
        }

        guard let trimmedQuantity = quantity?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmedQuantity.isEmpty else {
            return phrase
        }

        return "\(trimmedQuantity) \(phrase)"
    }

    init(quantity: String? = nil, name: String, variant: String? = nil) {
        self.quantity = quantity
        self.name = name
        self.variant = variant
    }

    static func fromIngredientLine(_ line: String) -> GeneratedIngredient {
        let parsed = IngredientLineParser.parse(line)
        return GeneratedIngredient(quantity: parsed.amount, name: parsed.name, variant: nil)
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
        return "\(addition) \(base)"
    }

    // the variants that follow their ingredient, as in chicken thighs
    private static let cutNames = [
        "breast": "breasts", "thigh": "thighs", "wing": "wings", "leg": "legs", "drumstick": "drumsticks",
        "chop": "chops", "steak": "steaks", "fillet": "fillets", "clove": "cloves",
        "loin": "loin", "tenderloin": "tenderloin", "shoulder": "shoulder", "belly": "belly", "brisket": "brisket",
        "chuck": "chuck", "side": "side", "stew meat": "stew meat"
    ]
}
