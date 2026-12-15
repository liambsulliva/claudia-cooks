import Foundation

enum RecipeFigure {
    static let guidance = """
    Add optional sections only when useful for this dish or request. Give each a specific heading.
    Use one line per section, like "Storage: Chill overnight", "Layers: Bread > Filling > Bread" for a diagram or "Timing: Stage | Minutes; Prep | 5; Cook | 15" for a table. Use plain text.
    """

    private static let prefix = "<figure data-recipe=\""

    static func source(_ line: String) -> String? {
        guard line.hasPrefix(prefix),
              let end = line.dropFirst(prefix.count).firstIndex(of: "\""),
              let data = Data(base64Encoded: String(line[line.index(line.startIndex, offsetBy: prefix.count)..<end])) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func html(_ source: String) -> String {
        let line = source.components(separatedBy: .newlines).joined(separator: " ")
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return "" }

        let body = parts[1]
        let rows = body.components(separatedBy: ";").map { $0.components(separatedBy: "|") }
        let content: String
        if let header = rows.first, header.count > 1, rows.count > 1,
           rows.allSatisfy({ $0.count == header.count }) {
            let table = rows.enumerated().map { index, row in
                let tag = index == 0 ? "th" : "td"
                let cells = row.map { "<\(tag)>\(MarkdownToHTML.escapeHTML($0))</\(tag)>" }.joined()
                return "<tr>\(cells)</tr>"
            }.joined()
            content = "<table><tbody>\(table)</tbody></table>"
        } else if body.contains(" > ") {
            let nodes = body.components(separatedBy: " > ").map {
                "<span>\(MarkdownToHTML.escapeHTML($0))</span>"
            }
            content = "<div class=\"flow\">\(nodes.joined(separator: " → "))</div>"
        } else {
            content = "<p>\(MarkdownToHTML.escapeHTML(body))</p>"
        }

        let encoded = Data(line.utf8).base64EncodedString()
        return "\(prefix)\(encoded)\" contenteditable=\"false\"><h2>\(MarkdownToHTML.escapeHTML(parts[0]))</h2>\(content)</figure>"
    }
}
