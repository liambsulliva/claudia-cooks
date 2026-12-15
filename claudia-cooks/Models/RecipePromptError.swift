import Foundation

enum RecipePromptError: LocalizedError {
    case unreadable

    var title: String {
        "Couldn't read that prompt"
    }

    var errorDescription: String? {
        "Try a dish, an ingredient or a change to the recipe."
    }

    static func validate(_ prompt: String) throws(RecipePromptError) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        if words.isEmpty {
            if text.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) { throw .unreadable }
            return
        }

        let isGibberish = words.allSatisfy { word in
            guard word.count >= 6, word.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
            if Set(word).count == 1 { return true }
            if ["qwertyuiop", "asdfghjkl", "zxcvbnm"].contains(where: { $0.contains(word) }) { return true }
            let vowels = word.filter { "aeiouy".contains($0) }.count
            return vowels * 5 < word.count
                && word.range(of: "[bcdfghjklmnpqrstvwxz]{6}", options: .regularExpression) != nil
        }
        if isGibberish { throw .unreadable }
    }
}
