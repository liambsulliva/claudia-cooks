//
//  RecipeMarkdownStyles.swift
//  claudia-cooks
//

import Foundation

extension String {
    private static let listMark = ModelPattern(#"^(?:[-*+]|\d{1,3}[.)])\s+"#)

    private static func split(_ line: String) -> (mark: String, text: String) {
        let mark = listMark.groups(in: line)?[0] ?? ""
        return (mark, String(line.dropFirst(mark.count)))
    }

    //* puts the bold, italic and strikethrough of an earlier page back on the lines whose words are the same
    func keepingStyles(of earlier: String) -> String {
        var styled: [String: [String]] = [:]
        for line in earlier.components(separatedBy: "\n") where !line.hasPrefix("#") && !line.hasPrefix("<") {
            let text = Self.split(line).text
            let plain = MarkdownToHTML.plainText(text)
            if !plain.isEmpty { styled[plain, default: []].append(text) }
        }

        return components(separatedBy: "\n").map { line in
            guard !line.hasPrefix("#"), !line.hasPrefix("<") else { return line }
            let (mark, text) = Self.split(line)
            let plain = MarkdownToHTML.plainText(text)
            guard let next = styled[plain]?.first else { return line }
            styled[plain]?.removeFirst()
            return MarkdownToHTML.strippingInlineMarkers(next) == next ? line : mark + next
        }
        .joined(separator: "\n")
    }
}
