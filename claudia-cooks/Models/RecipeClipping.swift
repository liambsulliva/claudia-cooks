//
//  RecipeClipping.swift
//  claudia-cooks
//

import Foundation

//* the readable text of a Markdown file saved from a web page
enum RecipeClipping {
    private static let image = ModelPattern(#"!\[[^\]]*\]\([^)]*\)|!\[\[[^\]]*\]\]|<img\b[^>]*>"#)
    private static let link = ModelPattern(#"\[([^\[\]]*)\]\((?:[^()]|\([^()]*\))*\)"#)
    private static let wikiLink = ModelPattern(#"\[\[(?:[^\]|]*\|)?([^\]|]*)\]\]"#)
    private static let address = ModelPattern(#"<?https?://\S+"#)
    private static let tag = ModelPattern(#"</?[a-z][^>]*>|<!--.*?-->"#)
    private static let escape = ModelPattern(#"\\([\\`*_{}\[\]()#+.!|~>-])"#)
    private static let emphasis = ModelPattern(#"\*\*|__"#)
    private static let property = ModelPattern(#"^title:\s*["']?(.*?)["']?\s*$"#)

    static func lines(of markdown: String) -> [String] {
        var body = markdown.components(separatedBy: .newlines)
        var title: String?
        if body.first?.trimmingCharacters(in: .whitespaces) == "---", let end = body.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            title = body[1..<end].lazy.compactMap { property.groups(in: $0)?[1] }.first
            body = Array(body[(end + 1)...])
        }

        var lines: [String] = title.map { [$0] } ?? []
        for line in body {
            var text = image.replacing(in: line, with: "")
            // a link can wrap another one
            for _ in 0..<2 { text = link.replacing(in: text, with: "$1") }
            text = wikiLink.replacing(in: text, with: "$1")
            for pattern in [address, tag, emphasis] { text = pattern.replacing(in: text, with: "") }
            text = escape.replacing(in: text, with: "$1").trimmingCharacters(in: .whitespaces)
            guard text.contains(where: { $0.isLetter || $0.isNumber }), text != lines.last else { continue }
            lines.append(text)
        }
        return lines
    }
}
