//
//  RecipeWordDiff.swift
//  claudia-cooks
//

import Foundation

enum RecipeWordDiff {
    struct Segment: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case same
            case removed
            case added
        }

        var kind: Kind
        var text: String
        var hasSpaceBefore: Bool
    }

    private struct Token: Equatable {
        var text: String
        var hasSpaceBefore: Bool
        var isWord: Bool
    }

    // below this share of kept words, marking single words reads worse than replacing the line
    private static let minimumSharedWords = 0.3

    static func segments(from old: String, to new: String) -> [Segment] {
        let oldTokens = tokens(in: old)
        let newTokens = tokens(in: new)
        return segments(oldTokens, newTokens)
    }

    static func richSegments(from old: String, to new: String) -> [Segment] {
        segments(tokens(in: old, rendered: true), tokens(in: new, rendered: true))
    }

    private static func segments(_ oldTokens: [Token], _ newTokens: [Token]) -> [Segment] {
        let pairs = commonPairs(oldTokens.map(\.text), newTokens.map(\.text))

        let sharedWords = pairs.filter { oldTokens[$0.old].isWord }.count
        let words = max(oldTokens.filter(\.isWord).count, newTokens.filter(\.isWord).count)
        if words > 0, Double(sharedWords) < Double(words) * minimumSharedWords {
            return [segment(.removed, oldTokens), segment(.added, newTokens)].compactMap { $0 }
        }

        var segments: [Segment] = []
        var oldIndex = 0
        var newIndex = 0
        var run: [Token] = []

        func flushRun() {
            if let same = segment(.same, run) {
                segments.append(same)
            }
            run = []
        }

        for pair in pairs + [(old: oldTokens.count, new: newTokens.count)] {
            if oldIndex < pair.old || newIndex < pair.new {
                flushRun()
                segments += [
                    segment(.removed, Array(oldTokens[oldIndex..<pair.old])),
                    segment(.added, Array(newTokens[newIndex..<pair.new]))
                ].compactMap { $0 }
            }
            if pair.old < oldTokens.count {
                var token = newTokens[pair.new]
                token.hasSpaceBefore = token.hasSpaceBefore || oldTokens[pair.old].hasSpaceBefore
                run.append(token)
            }
            oldIndex = pair.old + 1
            newIndex = pair.new + 1
        }
        flushRun()

        return segments
    }

    private static func segment(_ kind: Segment.Kind, _ tokens: [Token]) -> Segment? {
        guard let first = tokens.first else {
            return nil
        }

        let text = tokens.dropFirst().reduce(first.text) { text, token in
            text + (token.hasSpaceBefore ? " " : "") + token.text
        }
        return Segment(kind: kind, text: text, hasSpaceBefore: first.hasSpaceBefore)
    }

    //* splits into words, numbers and single punctuation marks, so "24g" and "chicken," each give two tokens
    private static func tokens(in text: String, rendered: Bool = false) -> [Token] {
        let characters = Array(text)
        var tokens: [Token] = []
        var index = 0
        var hasSpace = false

        func isJoiner(_ character: Character, in joiners: String, numeric: Bool) -> Bool {
            guard joiners.contains(character), index + 1 < characters.count else {
                return false
            }
            let next = characters[index + 1]
            return numeric ? next.isNumber : next.isLetter
        }

        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace {
                hasSpace = true
                index += 1
                continue
            }

            if rendered, character == "<" || character == "&" {
                let ending = character == "<" ? "</span>" : ";"
                if let range = characters[index...].firstRange(of: Array(ending)) {
                    let last = range.upperBound - 1
                    tokens.append(Token(text: String(characters[index...last]), hasSpaceBefore: hasSpace && !tokens.isEmpty, isWord: true))
                    index = last + 1
                    hasSpace = false
                    continue
                }
            }

            var word = String(character)
            let isNumber = character.isNumber
            let isLetter = character.isLetter
            index += 1
            while index < characters.count, isNumber || isLetter {
                let next = characters[index]
                let continues = isNumber
                    ? next.isNumber || isJoiner(next, in: "./,", numeric: true)
                    : next.isLetter || isJoiner(next, in: "'’-", numeric: false)
                guard continues else { break }
                word.append(next)
                index += 1
            }

            tokens.append(Token(text: word, hasSpaceBefore: hasSpace && !tokens.isEmpty, isWord: isNumber || isLetter))
            hasSpace = false
        }

        return tokens
    }

    //* returns the index pairs of a longest common subsequence
    private static func commonPairs(_ old: [String], _ new: [String]) -> [(old: Int, new: Int)] {
        guard !old.isEmpty, !new.isEmpty else {
            return []
        }

        var lengths = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for oldIndex in stride(from: old.count - 1, through: 0, by: -1) {
            for newIndex in stride(from: new.count - 1, through: 0, by: -1) {
                lengths[oldIndex][newIndex] = old[oldIndex] == new[newIndex]
                    ? lengths[oldIndex + 1][newIndex + 1] + 1
                    : max(lengths[oldIndex + 1][newIndex], lengths[oldIndex][newIndex + 1])
            }
        }

        var pairs: [(old: Int, new: Int)] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.count, newIndex < new.count {
            if old[oldIndex] == new[newIndex] {
                pairs.append((oldIndex, newIndex))
                oldIndex += 1
                newIndex += 1
            } else if lengths[oldIndex + 1][newIndex] >= lengths[oldIndex][newIndex + 1] {
                oldIndex += 1
            } else {
                newIndex += 1
            }
        }
        return pairs
    }
}
