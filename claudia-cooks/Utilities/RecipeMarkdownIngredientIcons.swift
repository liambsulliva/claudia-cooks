//
//  RecipeMarkdownIngredientIcons.swift
//  claudia-cooks
//

import AppKit

//* puts a small button with the food's icon before each line of the Ingredients list
enum RecipeMarkdownIngredientIcons {
    //* expects MarkdownToHTML's output, where every heading and list item has a line of its own
    static func annotate(_ html: String) -> String {
        var isIngredients = false
        var isBulleted = false
        return html.components(separatedBy: "\n").map { line in
            if line.hasPrefix("<h1") || line.hasPrefix("<h2") {
                isIngredients = RecipeFieldLabel.section(named: text(of: line)) == .ingredients
            } else if line == "<ul>" || line.hasPrefix("<ol") {
                isBulleted = line == "<ul>"
            } else if isIngredients, isBulleted, line.hasPrefix("<li>") {
                return "<li>\(button(forLine: text(of: line)))\(line.dropFirst(4))"
            }
            return line
        }
        .joined(separator: "\n")
    }

    private static func text(of html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func button(forLine line: String) -> String {
        guard let ingredient = RecipeMarkdownIngredientsParser.ingredientNames(inLine: line).first, !ingredient.isEmpty else { return "" }
        let name = MarkdownToHTML.escapeHTML(ingredient.prefix(1).uppercased() + ingredient.dropFirst())
        let category = RecipeMarkdownIngredientsParser.catalogCategory(for: ingredient)
            .map { " data-category=\"\($0.rawValue)\"" } ?? ""
        return "<button type=\"button\" class=\"ingredient-bullet-icon\" data-name=\"\(name)\"\(category)"
            + " contenteditable=\"false\" aria-label=\"\(name)\"\(style(forAsset: asset(for: ingredient)))></button>"
    }

    //* falls back to the catalogue item the name ends in or contains, so "boneless chicken thighs" get the chicken
    private static func asset(for ingredient: String) -> String {
        let exact = IngredientIcon.name(for: ingredient)
        guard exact == IngredientIcon.placeholder else { return exact }
        let index = IngredientCatalogIndex.current
        let key = index.key(for: ingredient)
        let match = index.catalogueName(forKey: key)
            ?? index.match(in: key.split(separator: " ").map(String.init)).flatMap { index.catalogueName(forKey: $0.key) }
        return match.map { IngredientIcon.name(for: $0) } ?? exact
    }

    private static var styles: [String: String] = [:]

    private static func style(forAsset asset: String) -> String {
        if let cached = styles[asset] { return cached }
        guard let image = NSImage(named: asset), image.size.width > 0, image.size.height > 0,
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return "" }

        let scale = CGFloat(side) / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: CGRect(
            x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height
        ))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return "" }
        let style = " style=\"background-image: url(&quot;data:image/png;base64,\(png.base64EncodedString())&quot;)\""
        styles[asset] = style
        return style
    }

    private static let side = 48 // 16 px on the page, with room for a retina screen

    static let stylesheet = """
        .ingredient-bullet-icon {
            -webkit-appearance: none;
            appearance: none;
            display: inline-block;
            width: 1.2rem;
            height: 1.2rem;
            margin: -.2rem .38em -.2rem 0;
            padding: 0;
            border: 0;
            border-radius: 3px;
            background: center / contain no-repeat;
            vertical-align: -.22rem;
            opacity: .82;
            cursor: pointer;
            -webkit-user-select: none;
            user-select: none;
        }
        .ingredient-bullet-icon:hover { opacity: 1; }
        .ingredient-bullet-icon:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
        .ingredient-bullet-icon.is-entering {
            animation: rich-chip-enter .22s cubic-bezier(.2, .7, .3, 1) var(--chip-delay, 0s) backwards;
        }
        @media (prefers-reduced-motion: reduce) {
            .ingredient-bullet-icon.is-entering { animation: none; }
        }
        """

    static let script = """
        (function() {
            function icon(event) {
                return event.target.closest ? event.target.closest('.ingredient-bullet-icon') : null;
            }
            document.addEventListener('mousedown', function(event) {
                if (icon(event)) event.preventDefault();
            });
            document.addEventListener('click', function(event) {
                var button = icon(event);
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.inspectIngredient;
                if (!button || !handler) return;
                event.preventDefault();
                var payload = { name: button.dataset.name };
                if (button.dataset.category) payload.category = button.dataset.category;
                handler.postMessage(payload);
            });
        })();
        """
}
