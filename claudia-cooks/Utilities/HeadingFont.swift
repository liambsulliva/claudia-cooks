//
//  HeadingFont.swift
//  claudia-cooks
//

import CoreText
import SwiftUI

//* the bundled Fraunces, for headings in the languages it can write
enum HeadingFont {
    private static let isRegistered: Bool = {
        guard let url = Bundle.main.url(forResource: "Fraunces", withExtension: "ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    private static let otherScripts = try! NSRegularExpression(
        pattern: #"[\p{Cyrillic}\p{Greek}\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}\p{Devanagari}\p{Arabic}\p{Hebrew}]"#
    )

    //* false for a text with a letter Fraunces lacks, which then uses the system font for all of it
    static func canWrite(_ text: String) -> Bool {
        text.utf8.allSatisfy { $0 < 0x80 } || otherScripts.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    }

    private static var fonts: [String: Font] = [:]

    static func font(for text: String, size: CGFloat, weight: CGFloat = 650) -> Font {
        guard isRegistered, canWrite(text) else {
            return .system(size: size, weight: weight >= 700 ? .bold : .semibold)
        }

        let key = "\(size) \(weight)"
        if let font = fonts[key] { return font }

        let axes: [(tag: String, value: CGFloat)] = [
            ("wght", weight), ("opsz", min(max(size, 9), 144)), ("SOFT", 50), ("WONK", 1),
        ]
        let variation = Dictionary(uniqueKeysWithValues: axes.map { axis in
            (NSNumber(value: axis.tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }), NSNumber(value: Double(axis.value)))
        })
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontFamilyNameAttribute: "Fraunces",
            kCTFontVariationAttribute: variation,
        ] as CFDictionary)
        let font = Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
        fonts[key] = font
        return font
    }
}

//* text in the heading font
struct Heading: View {
    let text: String
    #if os(iOS)
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1
    #endif
    let size: CGFloat
    var weight: CGFloat = 650

    init(_ text: String, size: CGFloat, weight: CGFloat = 650) {
        self.text = text
        self.size = size
        self.weight = weight
    }

    var body: some View {
        #if os(iOS)
        let size = self.size * scale
        #endif
        Text(text)
            .font(HeadingFont.font(for: text, size: size, weight: weight))
            .tracking(HeadingFont.canWrite(text) ? size * -0.02 : 0)
    }
}
