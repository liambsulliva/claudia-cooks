//
//  ModelValue.swift
//  claudia-cooks
//

import Foundation

//* a value read from JSON a model wrote, with its keys in the order they came
nonisolated indirect enum ModelValue: Equatable, Sendable {
    struct Member: Equatable, Sendable {
        var key: String
        var value: ModelValue
    }

    case object([Member])
    case array([ModelValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    //* every object or array in the text, in order, where the last may be cut short
    static func values(in text: String) -> [ModelValue] {
        // a reply can carry on from an opening brace in the prompt
        var reader = ModelValueReader(openKey.matches(text) ? "{" + text : text)
        return reader.readAll()
    }

    private static let openKey = ModelPattern(#"^\s*["'“]\w+["'”]\s*:"#)

    var members: [Member]? {
        if case .object(let members) = self { return members }
        return nil
    }

    var items: [ModelValue]? {
        if case .array(let items) = self { return items }
        return nil
    }

    //* the text of a string or a number, or nil when it is empty or something else
    var text: String? {
        switch self {
        case .string(let value), .number(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        default:
            return nil
        }
    }

    //* the first value under any of the names, whatever case or separators the model gave the key
    subscript(_ names: String...) -> ModelValue? {
        self[names]
    }

    subscript(_ names: [String]) -> ModelValue? {
        guard let members else { return nil }
        for name in names {
            if let member = members.first(where: { $0.value != .null && ModelText.squashed($0.key) == name }) {
                return member.value
            }
        }
        return nil
    }
}

//! accepts what a strict parser rejects: single or curly quotes, bare keys, comments, stray or missing commas, raw line breaks,
//! unescaped quotes, the wrong closing bracket, and text that stops anywhere
nonisolated private struct ModelValueReader {
    private let text: [Character]
    private var index = 0
    private static let maximumDepth = 48
    private static let closers: [Character: Character] = ["\"": "\"", "'": "'", "“": "”", "‘": "’"]

    init(_ text: String) {
        self.text = Array(text)
    }

    mutating func readAll() -> [ModelValue] {
        var values: [ModelValue] = []
        while index < text.count {
            if text[index] == "{" || text[index] == "[" {
                if let value = readValue(depth: 0) { values.append(value) }
            } else {
                index += 1
            }
        }
        return values
    }

    private var current: Character? { index < text.count ? text[index] : nil }

    private func character(at position: Int) -> Character? { position < text.count ? text[position] : nil }

    private mutating func skipSpace() {
        while let character = current {
            if character.isWhitespace {
                index += 1
            } else if character == "/", self.character(at: index + 1) == "/" {
                while let next = current, !next.isNewline { index += 1 }
            } else if character == "/", self.character(at: index + 1) == "*" {
                index += 2
                while index < text.count, !(text[index] == "*" && self.character(at: index + 1) == "/") { index += 1 }
                index = min(index + 2, text.count)
            } else {
                return
            }
        }
    }

    private mutating func readValue(depth: Int) -> ModelValue? {
        skipSpace()
        guard let character = current else { return nil }
        guard depth < Self.maximumDepth else {
            index = text.count
            return nil
        }
        switch character {
        case "{": return readObject(depth: depth)
        case "[": return readArray(depth: depth)
        case "\"", "'", "“", "‘": return .string(readString(isKey: false, inArray: false))
        default: return readBare()
        }
    }

    private mutating func readObject(depth: Int) -> ModelValue {
        index += 1
        var members: [ModelValue.Member] = []
        while true {
            skipSpace()
            guard let character = current else { break }
            if character == "}" {
                index += 1
                break
            }
            // the bracket belongs to the array around this object, which was never closed
            if character == "]" { break }
            if character == "," || character == ";" {
                index += 1
                continue
            }

            let start = index
            let key: String
            if Self.closers[character] != nil {
                key = readString(isKey: true, inArray: false)
            } else {
                var name = ""
                while let next = current, !":=,}]\n".contains(next) {
                    name.append(next)
                    index += 1
                }
                key = name.trimmingCharacters(in: .whitespaces)
            }
            skipSpace()
            guard let separator = current else { break }
            guard ":：=".contains(separator) else {
                index = max(index, start + 1)
                continue
            }
            index += 1
            skipSpace()
            if let next = current, ",}]".contains(next) { continue }
            if let value = readValue(depth: depth + 1) {
                members.append(ModelValue.Member(key: key, value: value))
            }
        }
        return .object(members)
    }

    private mutating func readArray(depth: Int) -> ModelValue {
        index += 1
        var items: [ModelValue] = []
        while true {
            skipSpace()
            guard let character = current else { break }
            if character == "]" {
                index += 1
                break
            }
            if character == "}" { break }
            if character == "," || character == ";" {
                index += 1
                continue
            }
            if Self.closers[character] != nil {
                items.append(.string(readString(isKey: false, inArray: true)))
            } else if let value = readValue(depth: depth + 1) {
                items.append(value)
            }
        }
        return .array(items)
    }

    private mutating func readBare() -> ModelValue? {
        let start = index
        while let next = current, !",}]\n".contains(next) { index += 1 }
        if index == start { index += 1 }
        let word = String(text[start..<min(index, text.count)]).trimmingCharacters(in: .whitespaces)
        switch word.lowercased() {
        case "": return nil
        case "null", "none", "nil", "undefined": return .null
        case "true": return .bool(true)
        case "false": return .bool(false)
        default: return Double(word) == nil ? .string(word) : .number(word)
        }
    }

    private mutating func readString(isKey: Bool, inArray: Bool) -> String {
        let opening = text[index]
        let closing = Self.closers[opening] ?? opening
        index += 1
        var result = ""
        while let character = current {
            if character == "\\" {
                index += 1
                readEscape(into: &result)
                continue
            }
            if character == closing || (opening == "“" && character == "\""), isKey || closes(after: index + 1, inArray: inArray) {
                index += 1
                return result
            }
            result.append(character)
            index += 1
        }
        return result
    }

    private mutating func readEscape(into result: inout String) {
        guard let character = current else { return }
        index += 1
        switch character {
        case "n": result.append("\n")
        case "t": result.append("\t")
        case "r", "b", "f": break
        case "u":
            guard let unit = readHex() else { return }
            var units = [unit]
            if UTF16.isLeadSurrogate(unit), current == "\\", self.character(at: index + 1) == "u" {
                index += 2
                if let next = readHex() { units.append(next) }
            }
            if units.count == 1, UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit) { return }
            result.append(String(decoding: units, as: UTF16.self))
        default: result.append(character)
        }
    }

    private mutating func readHex() -> UInt16? {
        let digits = String(text[index..<min(index + 4, text.count)])
        guard digits.count == 4, let unit = UInt16(digits, radix: 16) else { return nil }
        index += 4
        return unit
    }

    //* a quote ends its string only when what follows could come after one, so quotes inside the text stay in it
    private func closes(after position: Int, inArray: Bool) -> Bool {
        var next = position
        while let character = character(at: next), character.isWhitespace { next += 1 }
        guard let character = character(at: next) else { return true }
        switch character {
        case "}", "]": return true
        case "/": return self.character(at: next + 1) == "/" || self.character(at: next + 1) == "*"
        case "\"", "'", "“": return next > position
        case ",":
            next += 1
            while let character = self.character(at: next), character.isWhitespace { next += 1 }
            guard let following = self.character(at: next) else { return true }
            if Self.closers[following] != nil || "{[}]/".contains(following) { return true }
            if inArray { return following.isNumber }
            while let letter = self.character(at: next), letter.isLetter || letter.isNumber || letter == "_" || letter == "-" { next += 1 }
            while let space = self.character(at: next), space == " " { next += 1 }
            return self.character(at: next) == ":"
        default: return false
        }
    }
}
