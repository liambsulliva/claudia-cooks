//
//  CreditsPage.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the same credits the Mac shows in its About window, read from the same file
struct CreditsPage: View {
    private struct Credit: Identifiable {
        let id: String
        let text: AttributedString
    }

    @State private var credits = Self.read()

    var body: some View {
        Page(title: "Credits", back: "Settings") {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(credits) { credit in
                    VStack(alignment: .leading, spacing: 4) {
                        Heading(credit.id, size: 20, weight: 680)
                            .accessibilityAddTraits(.isHeader)
                        Text(credit.text)
                            .foregroundStyle(Color.appSecondaryText)
                            .tint(.appText)
                            .lineSpacing(3)
                    }
                }
            }
        }
    }

    private static func read() -> [Credit] {
        guard let file = Bundle.main.url(forResource: "Credits", withExtension: "html"),
              let page = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return page.matches(of: #/<p><b>(.*?)</b><br>\s*(.*?)</p>/#.dotMatchesNewlines()).map { match in
            let markdown = String(match.output.2)
                .replacing(#/\s*<br>\s*/#, with: "\n")
                .replacing(#/<a href="(.*?)">(.*?)</a>/#) { "[\($0.output.2)](\($0.output.1))" }
            var text = (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(markdown)
            for run in text.runs where run.link != nil { text[run.range].underlineStyle = .single }
            return Credit(id: String(match.output.1), text: text)
        }
    }
}
