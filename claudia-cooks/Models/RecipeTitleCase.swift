//
//  RecipeTitleCase.swift
//  claudia-cooks
//

import Foundation

enum RecipeTitleCase {
    private static let smallWords: Set<String> = [
        "a", "an", "and", "as", "at", "but", "by", "for", "from", "in", "nor", "of", "on", "or", "over", "the", "to", "with"
    ]
    // lowercase in dish names such as pasta al limone, and left as they are when capitalized
    private static let particles: Set<String> = ["al", "alla", "au", "con", "cu", "de", "di", "du", "e", "en", "la"]

    //* title case is for English, so a title in another language keeps its own
    static func title(_ title: String, in language: RecipeGenerationLanguage?) -> String {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard language == .english else { return title }
        let isShouted = title.contains(where: \.isLetter) && !title.contains(where: \.isLowercase)
        let words = (isShouted ? title.lowercased() : title).components(separatedBy: " ")
        return words.enumerated().map { index, word in
            let opensPhrase = index == 0 || words[index - 1].hasSuffix(":")
            return cased(word, isEdge: opensPhrase || index == words.count - 1)
        }.joined(separator: " ")
    }

    private static func cased(_ word: String, isEdge: Bool) -> String {
        let bare = word.trimmingCharacters(in: .punctuationCharacters)
        if !isEdge {
            if smallWords.contains(bare.lowercased()) { return word.lowercased() }
            if particles.contains(bare) { return word }
        }
        return word.components(separatedBy: "-").enumerated().map { index, part in
            index > 0 && smallWords.contains(part.lowercased()) ? part.lowercased() : capitalized(part)
        }.joined(separator: "-")
    }

    private static func capitalized(_ word: String) -> String {
        guard let first = word.firstIndex(where: { $0.isLetter || $0.isNumber }), word[first].isLowercase,
              !word.contains(where: \.isUppercase) else { return word }
        return word[..<first] + word[first].uppercased() + word[word.index(after: first)...]
    }
}
