//
//  ModelText.swift
//  claudia-cooks
//

import Foundation

//* a compiled pattern that hands back its groups as strings
nonisolated struct ModelPattern: Sendable {
    private let regex: NSRegularExpression?

    init(_ pattern: String, options: NSRegularExpression.Options = [.caseInsensitive]) {
        regex = try? NSRegularExpression(pattern: pattern, options: options)
    }

    func groups(in text: String) -> [String?]? {
        guard let match = regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }
        return (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
    }

    func ranges(in text: String) -> [Range<String.Index>] {
        (regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [])
            .compactMap { Range($0.range, in: text) }
    }

    func allGroups(in text: String) -> [(range: Range<String.Index>, texts: [String?])] {
        (regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { match in
            Range(match.range, in: text).map { range in
                (range, (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } })
            }
        }
    }

    func matches(_ text: String) -> Bool {
        regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func replacing(in text: String, with template: String) -> String {
        regex?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template) ?? text
    }
}

//* what every reader of a model's reply does first, whatever format the reply is in
nonisolated enum ModelText {
    private static let thinkingTag = "(?:think|thinking|redacted_thinking|reasoning|reflection|thought)"
    private static let closedThinking = ModelPattern(
        #"<\|?(\#(thinkingTag))\|?>.*?<\|?/\1\|?>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let thoughtChannel = ModelPattern(
        #"<\|channel\|?>\s*(?:thought|analysis).*?<\|?channel\|>(?:final)?"#, options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let openThinking = ModelPattern(
        #"(?:<\|?\#(thinkingTag)\|?>|<\|channel\|?>\s*(?:thought|analysis)).*$"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let strayClosing = ModelPattern(
        #"^.*<\|?/\#(thinkingTag)\|?>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let thinkingMark = ModelPattern(#"<\|?/?\#(thinkingTag)\|?>|<\|?channel\|?>\s*(?:thought|analysis|final)?"#)
    private static let controlToken = ModelPattern(
        #"<(?:/?s|bos|eos|pad|(?:start|end)_of_turn|turn\|)>(?:model\b)?|<\|[a-z_]+\|>"#
    )
    private static let lineBreakTag = ModelPattern(#"<br\s*/?>"#)

    //* drops thinking blocks, control tokens and invisible characters, and gives every line one kind of break
    static func cleaned(_ text: String, keepsOpenThinking: Bool = false) -> String {
        var result = text
        if result.contains("<") {
            result = closedThinking.replacing(in: result, with: "")
            result = thoughtChannel.replacing(in: result, with: "")
            result = strayClosing.replacing(in: result, with: "")
            //! while a reply streams in, a thought with no end yet runs to the end of the text
            result = keepsOpenThinking
                ? thinkingMark.replacing(in: result, with: "")
                : openThinking.replacing(in: result, with: "")
            result = controlToken.replacing(in: result, with: "")
            result = lineBreakTag.replacing(in: result, with: " ")
        }
        result = result
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        // a reply that was escaped once too often arrives as one line
        if !result.contains("\n"), result.contains("\\n"), !result.contains("{") {
            result = result.replacingOccurrences(of: "\\n", with: "\n")
        }
        var scalars = String.UnicodeScalarView()
        for scalar in result.unicodeScalars {
            switch scalar.value {
            case 0xFEFF, 0x200B, 0x2060, 0x00AD: continue
            case 0x00A0, 0x2007, 0x2009, 0x200A, 0x202F, 0x3000: scalars.append(" ")
            default: scalars.append(scalar)
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let placeholders: Set<String> = Set([
        "", "none", "na", "null", "nil", "undefined", "empty", "blank", "notapplicable", "unspecified", "notspecified", "novariant", "ninguno", "keine", "aucun",
        "nessuno", "nenhum", "geen", "なし", "없음", "无"
    ]).union(RecipeLanguageWords.placeholders.map(squashed))

    //* whether a cell only says that it has nothing in it, as "n/a", "-" and "(none)" do
    static func isPlaceholder(_ text: String) -> Bool {
        placeholders.contains(squashed(text)) && !text.contains(where: { $0.isNumber || "½¼¾⅓⅔⅛".contains($0) })
    }

    static func isFence(_ line: String) -> Bool {
        line.hasPrefix("```") || line.hasPrefix("~~~")
    }

    //* lowercase letters and digits only, so "Recipe title", "recipe_title" and "recipeTitle" are one name
    static func squashed(_ name: String) -> String {
        String(name.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber })
    }

    private static let emphasis = ModelPattern(#"(\*{1,3}|_{2,3}|`+)(?=\S)(.+?)(?<=\S)\1"#)

    static func withoutEmphasis(_ text: String) -> String {
        guard text.contains(where: { "*_`".contains($0) }) else { return text }
        if text.count > 2, text.first == "_", text.last == "_" { return withoutEmphasis(String(text.dropFirst().dropLast())) }
        return emphasis.replacing(in: emphasis.replacing(in: text, with: "$2"), with: "$2")
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static let quotePairs: [Character: Character] = ["\"": "\"", "“": "”", "'": "'", "‘": "’", "«": "»", "「": "」"]

    static func withoutQuotes(_ text: String) -> String {
        guard text.count > 2, let first = text.first, quotePairs[first] == text.last else { return text }
        let inner = text.dropFirst().dropLast()
        return inner.contains(first) ? text : inner.trimmingCharacters(in: .whitespaces)
    }
}
