//
//  MarkdownToHTML.swift
//  claudia-cooks
//

import Foundation

enum MarkdownToHTML {
    static func convert(_ markdown: String) -> String {
        var html = ""
        var inList = false
        var listTag = "ul"
        // lines with no blank line between them are one paragraph
        var paragraph: [String] = []
        // a page's first h1 is its title, however the file writes it
        var hasTitle = false

        func titled(_ html: String) -> String {
            guard !hasTitle, html.hasPrefix("<h1") else { return html }
            hasTitle = true
            guard html.hasPrefix("<h1>") else { return html }
            return "<h1 class=\"recipe-title\">" + html.dropFirst(4)
        }

        func closeParagraph() {
            guard !paragraph.isEmpty else { return }
            html += "<p>\(paragraph.joined(separator: "<br>"))</p>\n"
            paragraph = []
        }

        func closeList() {
            closeParagraph()
            guard inList else {
                return
            }
            html += "</\(listTag)>\n"
            inList = false
        }

        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                closeList()
                continue
            }

            if trimmed.hasPrefix("<") {
                closeList()
                html += "\(titled(line))\n"
                continue
            }

            if let heading = headingTag(for: trimmed) {
                closeList()
                html += titled(heading)
                continue
            }

            if let item = bulletItem(from: trimmed) {
                if !inList || listTag != "ul" {
                    closeList()
                    html += "<ul>\n"
                    inList = true
                    listTag = "ul"
                }
                html += "<li>\(inlineHTML(item))</li>\n"
                continue
            }

            if let item = numberedItem(from: trimmed) {
                if !inList || listTag != "ol" {
                    closeList()
                    html += item.number == 1 ? "<ol>\n" : "<ol start=\"\(item.number)\">\n"
                    inList = true
                    listTag = "ol"
                }
                html += "<li>\(inlineHTML(item.text))</li>\n"
                continue
            }

            if inList { closeList() }
            if escapedMarker.matches(trimmed) {
                closeParagraph()
                html += "<p data-plain>\(inlineHTML(trimmed))</p>\n"
                continue
            }
            paragraph.append(inlineHTML(trimmed))
        }

        closeList()
        return html
    }

    //* text that only looks like a list, a heading or a rule, which the paper has to escape again when it saves
    private static let escapedMarker = ModelPattern(#"^(?:\\[-+#=]|\d*\\[.)=])"#)

    private static func headingTag(for line: String) -> String? {
        if line.hasPrefix("### ") {
            let text = String(line.dropFirst(4))
            return "<h3>\(inlineHTML(text))</h3>\n"
        }
        if line.hasPrefix("## ") {
            let text = String(line.dropFirst(3))
            return "<h2>\(inlineHTML(text))</h2>\n"
        }
        if line.hasPrefix("# ") {
            let text = String(line.dropFirst(2))
            return "<h1>\(inlineHTML(text))</h1>\n"
        }
        return nil
    }

    private static func inlineHTML(_ text: String) -> String {
        inline(text, literal: { escapeHTML(unescapeMarkdown($0)) }, tag: { "<\($0)>" })
    }

    //* the text without its bold, italic and strikethrough markers, with its escapes left in place
    static func strippingInlineMarkers(_ text: String) -> String {
        inline(text, literal: { $0 }, tag: { _ in "" })
    }

    //* pairs the markers the way CommonMark does, and leaves a marker with no partner as text
    private static func inline(_ text: String, literal: (String) -> String, tag: (String) -> String) -> String {
        struct Marker {
            let character: Character
            let length: Int
            var count: Int
            var canOpen: Bool
            var canClose: Bool
            var opening = ""
            var closing = ""

            func pairs(with closer: Marker) -> Bool {
                guard canOpen, count > 0, character == closer.character else { return false }
                // the rule that lets *a **b** c* nest instead of closing at the first star
                return !(canClose || closer.canOpen) || (length + closer.length) % 3 != 0
                    || (length % 3 == 0 && closer.length % 3 == 0)
            }
        }

        let characters = Array(text)
        var literals = [""]
        var markers: [Marker] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\\", index + 1 < characters.count {
                literals[literals.count - 1] += String(characters[index...index + 1])
                index += 2
                continue
            }

            var end = index + 1
            while (character == "*" || character == "~") && end < characters.count && characters[end] == character {
                end += 1
            }
            if character == "*" || (character == "~" && end - index == 2) {
                markers.append(Marker(
                    character: character,
                    length: end - index,
                    count: end - index,
                    canOpen: end < characters.count && !characters[end].isWhitespace,
                    canClose: index > 0 && !characters[index - 1].isWhitespace
                ))
                literals.append("")
            } else {
                literals[literals.count - 1] += String(characters[index..<end])
            }
            index = end
        }

        for closer in markers.indices {
            while markers[closer].canClose, markers[closer].count > 0,
                  let opener = markers[..<closer].lastIndex(where: { $0.pairs(with: markers[closer]) }) {
                let used = min(2, markers[opener].count, markers[closer].count)
                let name = markers[closer].character == "~" ? "s" : used == 2 ? "strong" : "em"
                markers[opener].opening = tag(name) + markers[opener].opening
                markers[closer].closing += tag("/\(name)")
                markers[opener].count -= used
                markers[closer].count -= used
                for between in markers[(opener + 1)..<closer].indices {
                    markers[between].canOpen = false
                }
            }
        }

        return zip(markers, literals.dropFirst()).reduce(literal(literals[0])) { html, next in
            let (marker, following) = next
            return html + marker.closing + String(repeating: marker.character, count: marker.count)
                + marker.opening + literal(following)
        }
    }

    private static func bulletItem(from line: String) -> String? {
        if line.hasPrefix("- ") {
            return String(line.dropFirst(2))
        }
        if line.hasPrefix("* ") {
            return String(line.dropFirst(2))
        }
        return nil
    }

    private static func numberedItem(from line: String) -> (number: Int, text: String)? {
        guard let dotIndex = line.firstIndex(of: ".") else {
            return nil
        }

        let prefix = line[..<dotIndex]
        guard prefix.allSatisfy({ $0.isASCII }), prefix.count < 10, let number = Int(prefix), String(number) == prefix else {
            return nil
        }

        let remainderStart = line.index(after: dotIndex)
        guard remainderStart < line.endIndex, line[remainderStart] == " " else {
            return nil
        }

        return (number, String(line[line.index(after: remainderStart)...]))
    }

    static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func unescapeMarkdown(_ text: String) -> String {
        var unescaped = ""
        unescaped.reserveCapacity(text.count)

        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "\\" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next].isASCII, text[next].isPunctuation || text[next].isSymbol {
                    unescaped.append(text[next])
                    index = text.index(after: next)
                    continue
                }
            }
            unescaped.append(character)
            index = text.index(after: index)
        }

        return unescaped
    }

    static func escapeMarkdown(_ text: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(text.count)

        for character in text {
            switch character {
            case "\\", "`", "*", "_", "#", "+", "-", "!", "[", "]", "(", ")", "<":
                escaped.append("\\")
                escaped.append(character)
            default:
                escaped.append(character)
            }
        }

        // a lone ~ is an ordinary character, and only a pair strikes text out
        escaped = escaped.replacingOccurrences(of: "~~", with: "\\~\\~")
        // an & is only special where it would read as an entity, as in &amp;
        return escaped.contains("&") ? entity.replacing(in: escaped, with: #"\\$0"#) : escaped
    }

    // MARK: - Plain text

    //* a line break inside an item would start another line of the page
    static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static let entity = ModelPattern(#"&(?:\\?#\d{1,6}|\\?#x[0-9a-f]{1,6}|[a-z][a-z0-9]{1,7});"#)
    //* the tags that read as markup in a line, where any other <word> is text
    static let tagNames = "a|abbr|article|b|big|blockquote|br|center|code|dd|del|details|div|dl|dt|em|figcaption|figure|font|h[1-6]|hr|i|img|ins|kbd|li|mark|ol|p|pre|s|section|small|span|strike|strong|sub|summary|sup|table|tbody|td|th|thead|tr|u|ul"
    private static let htmlToken = #"<!--.*?-->|</?(?:\#(tagNames))(?=[\s/>])[^<>]*>|&(?:#\d{1,6}|#x[0-9a-f]{1,6}|[a-z][a-z0-9]{1,7});"#
    private static let html = ModelPattern(htmlToken)
    private static let escapedHTML = ModelPattern(#"\\[!-/:-@\[-`{-~]|"# + htmlToken)
    private static let entities = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "deg": "°", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "ndash": "–", "mdash": "—", "hellip": "…", "times": "×"
    ]

    //* the text a line of markdown stands for, with no emphasis, tags, entities or escapes left in it
    static func plainText(_ markdown: String) -> String {
        replacing(escapedHTML, in: strippingInlineMarkers(markdown))
    }

    static func plainText(ofHTML text: String) -> String {
        replacing(html, in: text)
    }

    //! takes each token once from the start, since &amp;lt; is the text &lt; and \<b> is the text <b>
    private static func replacing(_ pattern: ModelPattern, in text: String) -> String {
        guard text.contains(where: { "\\<&".contains($0) }) else { return text }
        var result = ""
        var cursor = text.startIndex
        for range in pattern.ranges(in: text) {
            result += text[cursor..<range.lowerBound] + plain(String(text[range]))
            cursor = range.upperBound
        }
        return result + text[cursor...]
    }

    private static func plain(_ token: String) -> String {
        if token.hasPrefix("\\") { return String(token.dropFirst()) }
        if token.hasPrefix("<") { return token.lowercased().hasPrefix("<br") ? " " : "" }
        let name = token.dropFirst().dropLast().lowercased()
        if name.hasPrefix("#") {
            let code = name.hasPrefix("#x") ? UInt32(name.dropFirst(2), radix: 16) : UInt32(name.dropFirst())
            return code.flatMap(Unicode.Scalar.init).map { $0.value < 32 || $0.value == 160 ? " " : String($0) } ?? token
        }
        return entities[name] ?? token
    }
}
