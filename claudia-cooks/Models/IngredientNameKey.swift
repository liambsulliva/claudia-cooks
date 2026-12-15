//
//  IngredientNameKey.swift
//  claudia-cooks
//

import Foundation

enum IngredientNameKey {
    //* lowercases, drops accents and punctuation, and makes each word singular, so "Jalapeños" and "jalapeno" share a key
    static func key(_ name: String) -> String {
        words(name).joined(separator: " ")
    }

    static func words(_ name: String) -> [String] {
        name.lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map { singular(String($0)) }
    }

    private static func singular(_ word: String) -> String {
        if word == "leaves" {
            return "leaf"
        }
        if word.hasSuffix("ies"), word.count > 4 {
            return word.dropLast(3) + "y"
        }
        if ["oes", "ches", "shes", "sses", "xes"].contains(where: word.hasSuffix) {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), word.count > 3 {
            return String(word.dropLast())
        }
        return word
    }
}
