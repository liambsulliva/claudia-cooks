//
//  IngredientLineParser.swift
//  claudia-cooks
//

import Foundation

struct ParsedIngredientLine: Equatable, Sendable {
    let amount: String?
    let name: String
}

enum IngredientLineParser {
    static func parse(_ line: String) -> ParsedIngredientLine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = amountEnd(in: trimmed[...]) else {
            return ParsedIngredientLine(amount: nil, name: withoutArticle(trimmed))
        }

        var name = trimmed[end...].drop(while: \.isWhitespace)
        if let first = name.first, "-–—:,".contains(first), name.dropFirst().first == " " { name = name.dropFirst(2) }
        var amount = trimmed[..<end].trimmingCharacters(in: .whitespaces)
        if name.lowercased().hasPrefix("of ") {
            // the line has to read the same once its parts are joined again
            amount += " " + name.prefix(2)
            name = name.dropFirst(3)
        }
        // the portion at the end of "2 lb ribs" is the food
        if name.allSatisfy(\.isWhitespace), case let start = RecipeAmount.afterLead(trimmed[...]), let unit = RecipeAmount.leading(start)?.unit,
           !unit.unit.isLength, unit.endWithStop < end, case let food = trimmed[unit.endWithStop...].trimmingCharacters(in: .whitespaces),
           food.first?.isLetter == true {
            return ParsedIngredientLine(amount: trimmed[..<unit.endWithStop].trimmingCharacters(in: .whitespaces), name: food)
        }
        // a line such as "5 cloves" ends on its unit, which is then the name
        guard !name.allSatisfy(\.isWhitespace) else { return ParsedIngredientLine(amount: nil, name: withoutArticle(trimmed)) }
        return ParsedIngredientLine(amount: amount, name: name.trimmingCharacters(in: .whitespaces))
    }

    //* whether the text is an amount and nothing else, such as "1 1/2 cups", "2 (14 oz) cans" or "a pinch"
    static func isAmount(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let end = amountEnd(in: trimmed[...]) else { return false }
        return ["", "of"].contains(trimmed[end...].trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased())
    }

    static func normalizedName(for name: String) -> String {
        name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func word(_ text: Substring) -> Substring {
        text.drop { $0 == " " }.prefix { $0.isLetter }
    }

    private static func isPortion(_ text: Substring) -> Bool {
        let portion = word(text)
        let name = portion.lowercased()
        guard RecipeAmount.portions.contains(name) else { return false }
        guard let foods = RecipeLanguageWords.foodsAfterPortion[name] else { return true }
        return !foods.contains(word(text[portion.endIndex...]).lowercased())
    }

    //* where the name starts, or nil when the line opens with no amount
    private static func amountEnd(in text: Substring) -> String.Index? {
        let start = RecipeAmount.afterLead(text)
        var end: String.Index
        if let amount = RecipeAmount.leading(start) {
            end = amount.end
            if let unit = amount.unit, unit.unit.isLength {
                // the size in 2 1/2-inch pieces belongs to the name, and only the 2 is the amount
                guard let whole = amount.low.whole, amount.high == nil, unit.isHyphenated else { return nil }
                return whole.end
            }
            let next = text[end...].first
            guard next == nil || next!.isWhitespace || "(,;:-–—×".contains(next!) || amount.unit != nil || next!.unicodeScalars.first!.value > 0x2E80 else {
                return nil
            }
        } else {
            // an article only opens an amount before a unit or a portion, as in "a pinch of"
            let article = word(start)
            guard ["a", "an", "one"].contains(article.lowercased()) else { return nil }
            let rest = text[article.endIndex...]
            let qualified = RecipeAmount.afterQualifier(rest)
            guard qualified.unit != nil || isPortion(qualified.rest) else { return nil }
            end = article.endIndex
        }

        while true {
            let rest = text[end...].drop { $0 == " " }
            guard let first = rest.first else { return end }
            let qualified = RecipeAmount.afterQualifier(rest)
            if first == "(", let close = rest.firstIndex(of: ")"), isPortion(text[text.index(after: close)...]) {
                end = text.index(after: close)
            } else if "x×".contains(first), let size = RecipeAmount.leading(rest.dropFirst().drop { $0 == " " }), size.unit != nil {
                end = size.end
            } else if first.isNumber, let size = RecipeAmount.leading(rest), let unit = size.unit, !unit.unit.isLength, isPortion(text[size.end...]) {
                end = size.end
            } else if isPortion(qualified.rest) {
                let portion = word(qualified.rest)
                end = portion.endIndex
                if text[end...].first == "." { end = text.index(after: end) }
            } else if end == article(in: text) || qualified.rest.startIndex > rest.startIndex, let unit = qualified.unit, !unit.unit.isLength {
                end = unit.endWithStop
            } else {
                return end
            }
        }
    }

    private static func article(in text: Substring) -> String.Index? {
        let first = word(RecipeAmount.afterLead(text))
        return ["a", "an", "one"].contains(first.lowercased()) ? first.endIndex : nil
    }

    private static func withoutArticle(_ line: String) -> String {
        let lowercased = line.lowercased()
        if lowercased.hasPrefix("an ") { return String(line.dropFirst(3)) }
        if lowercased.hasPrefix("a ") { return String(line.dropFirst(2)) }
        return line
    }
}
