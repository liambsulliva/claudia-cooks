//
//  RecipeMarkdownDocument.swift
//  claudia-cooks
//

import Foundation

enum RecipePageScroll: Equatable, Sendable {
    case top
    case firstChange
    case offset(Double)

    fileprivate var attribute: String {
        switch self {
        case .top: "top"
        case .firstChange: "change"
        case .offset(let offset): String(offset)
        }
    }
}

enum RecipeMarkdownDocument {
    static func bodyHTML(
        markdown: String,
        framework: RecipeFramework,
        scene: RecipeSceneMode = .off
    ) -> String {
        MarkdownToHTML.convert(
            withScene(RecipeMarkdownFrontmatter.renderableBody(markdown), framework: framework, mode: scene)
        )
    }

    static func html(
        markdown: String,
        framework: RecipeFramework,
        isInteractive: Bool = true,
        scroll: RecipePageScroll = .top,
        scene: RecipeSceneMode = .off
    ) -> String {
        let body = bodyHTML(markdown: markdown, framework: framework, scene: scene)
        return documentHTML(
            body: body,
            framework: framework,
            isInteractive: isInteractive,
            includesEditScript: true,
            scroll: scroll
        )
    }

    static func diffHTML(
        body: String,
        framework: RecipeFramework,
        scroll: RecipePageScroll = .firstChange
    ) -> String {
        documentHTML(
            body: body,
            framework: framework,
            isInteractive: false,
            includesEditScript: false,
            scroll: scroll
        )
    }

    //* builds a JS call that swaps the paper content in place without reloading the web view
    static func updateBodyJavaScript(
        bodyHTML: String,
        isInteractive: Bool,
        scroll: RecipePageScroll
    ) -> String? {
        guard let encodedHTML = jsStringLiteral(bodyHTML),
              let encodedScroll = jsStringLiteral(scroll.attribute) else {
            return nil
        }
        return "window.claudiaUpdateBody ? window.claudiaUpdateBody(\(encodedHTML), \(isInteractive ? "true" : "false"), \(encodedScroll)) : false;"
    }

    private static func jsStringLiteral(_ value: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arrayJSON = String(data: data, encoding: .utf8),
              arrayJSON.count >= 2 else {
            return nil
        }
        return String(arrayJSON.dropFirst().dropLast())
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    //* takes the Layers line off the page and puts the scene, which carries the line, above the first section
    private static func withScene(_ markdown: String, framework: RecipeFramework, mode: RecipeSceneMode) -> String {
        var kept: [String] = []
        var layers: String?
        var firstSection: Int?

        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if firstSection == nil, let body = RecipeLayers.body(of: trimmed) {
                layers = layers ?? body
                continue
            }
            if let body = RecipeFigure.source(trimmed).flatMap({ RecipeLayers.body(of: $0) }) {
                layers = layers ?? MarkdownToHTML.escapeMarkdown(body)
                continue
            }
            if firstSection == nil, trimmed.hasPrefix("## ") {
                firstSection = kept.count
            }
            kept.append(line)
        }

        guard let firstSection else { return markdown }
        let recipe = mode == .settled ? RecipeMarkdownRecipeParser.parse(markdown, framework: framework) : nil
        let scene = RecipeMarkdownScene.html(
            parts: recipe.map { RecipeLayers.parts(for: $0, framework: framework) } ?? [],
            framework: framework,
            mode: mode,
            layersMarkdown: layers,
            ingredients: recipe?.ingredientEntries ?? []
        )
        if !scene.isEmpty {
            kept.insert(contentsOf: [scene, ""], at: firstSection)
        }
        return kept.joined(separator: "\n")
    }

    private static func documentHTML(
        body: String,
        framework: RecipeFramework,
        isInteractive: Bool,
        includesEditScript: Bool,
        scroll: RecipePageScroll
    ) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <style>
        \(stylesheet(framework: framework, includesDiffStyles: true))
        #claudia-content { display: block; margin: 0; padding: 0; }
        figure[data-recipe] { margin: 1em 0; overflow-x: auto; }
        figure table { width: 100%; border-collapse: collapse; }
        figure :is(th, td) { text-align: start; padding: .45em .7em; border-bottom: 1px solid color-mix(in srgb, currentColor 18%, transparent); }
        figure th { background: color-mix(in srgb, currentColor 8%, transparent); }
        \(RecipeMarkdownScene.stylesheet)
        </style>
        </head>
        <body
            data-interactive="\(isInteractive ? "true" : "false")"
            data-scroll="\(scroll.attribute)"
            contenteditable="\(isInteractive ? "true" : "false")"
            spellcheck="true"
        >
        <main id="claudia-content">\(body)</main>
        <script>
        \(includesEditScript ? editScript(framework: framework) : "")
        \(reviewScript)
        \(scrollScript)
        window.claudiaInitScene = function() {
        \(RecipeMarkdownScene.script)
        };
        window.claudiaInitScene();
        \(updateBodyScript)
        </script>
        </body>
        </html>
        """
    }

    private static let updateBodyScript = """
        (function() {
            window.claudiaUpdateBody = function(html, isInteractive, scrollTarget) {
                var root = document.getElementById('claudia-content');
                if (!root) {
                    return false;
                }
                if (window.claudiaCancelPendingEdit) {
                    window.claudiaCancelPendingEdit();
                }
                root.innerHTML = html;
                var interactive = isInteractive ? 'true' : 'false';
                document.body.dataset.interactive = interactive;
                document.body.setAttribute('contenteditable', interactive);
                document.body.dataset.scroll = scrollTarget || '';
                if (window.claudiaInitScene) {
                    window.claudiaInitScene();
                }
                if (window.claudiaApplyScroll) {
                    window.claudiaApplyScroll();
                }
                return true;
            };
        })();
        """

    private static let reviewScript = """
        (function() {
            document.addEventListener('click', function(event) {
                var button = event.target.closest ? event.target.closest('button[data-review]') : null;
                if (!button || button.disabled) {
                    return;
                }
                event.preventDefault();
                var change = button.closest('[data-change-id]');
                var name = button.dataset.review === 'accept' ? 'acceptChange' : 'denyChange';
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[name];
                if (change && handler) {
                    handler.postMessage(change.getAttribute('data-change-id'));
                }
            });
        })();
        """

    private static let scrollScript = """
        (function() {
            var pendingPost;

            window.claudiaApplyScroll = function() {
                var target = document.body.dataset.scroll || '';
                if (target === 'change') {
                    var first = document.querySelector('[data-change-id]');
                    if (first) {
                        first.scrollIntoView({ block: 'center' });
                    }
                } else if (target === 'top') {
                    document.body.scrollTop = 0;
                } else if (target) {
                    document.body.scrollTop = parseFloat(target) || 0;
                }
            };
            window.claudiaApplyScroll();

            document.body.addEventListener('scroll', function() {
                window.clearTimeout(pendingPost);
                pendingPost = window.setTimeout(function() {
                    var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scrollChange;
                    if (handler) {
                        handler.postMessage(document.body.scrollTop);
                    }
                }, 80);
            });
        })();
        """

    private static func editScript(framework: RecipeFramework) -> String {
        """
        (function() {
            var pendingPost;

            window.claudiaCancelPendingEdit = function() {
                window.clearTimeout(pendingPost);
            };

            function cleanText(value) {
                return (value || '').replace(/\\u00a0/g, ' ').replace(/[ \\t]+/g, ' ').trim();
            }

            function blockText(node) {
                return cleanText(node.innerText || node.textContent || '');
            }

            function serializeList(list) {
                var ordered = list.tagName.toLowerCase() === 'ol';
                return Array.from(list.children)
                    .flatMap(function(item) { return (item.innerText || item.textContent || '').split('\\n'); })
                    .map(cleanText)
                    .filter(Boolean)
                    .map(function(text, index) { return (ordered ? (index + 1) + '. ' : '- ') + text; })
                    .join('\\n');
            }

            function serializeMarkdown() {
                var blocks = [];
                var root = document.getElementById('claudia-content') || document.body;
                Array.from(root.children).forEach(function(node) {
                    if (node.tagName && node.tagName.toLowerCase() === 'script') {
                        return;
                    }

                    if (node.classList.contains('scene')) {
                        if (node.dataset.layers) {
                            blocks.push('\(RecipeLayers.label): ' + node.dataset.layers);
                        }
                        return;
                    }

                    var tag = (node.tagName || '').toLowerCase();
                    var text = blockText(node);

                    if (!text) {
                        return;
                    }

                    if (tag === 'figure' && node.dataset.recipe) {
                        blocks.push(node.outerHTML);
                    } else if (node.classList.contains('framework-label')) {
                        blocks.push('<p class="framework-label">' + text + '</p>');
                    } else if (tag === 'h1') {
                        blocks.push('<h1 class="recipe-title" style="color: \(framework.htmlAccentHex)">' + text + '</h1>');
                    } else if (tag === 'h2') {
                        blocks.push('## ' + text);
                    } else if (tag === 'h3') {
                        blocks.push('### ' + text);
                    } else if (tag === 'ul' || tag === 'ol') {
                        var list = serializeList(node);
                        if (list) {
                            blocks.push(list);
                        }
                    } else {
                        blocks.push(text);
                    }
                });
                return blocks.join('\\n\\n');
            }

            //! a diff holds both versions of a line, so never save its text
            function canPost() {
                return document.body.dataset.interactive === 'true'
                    && !document.querySelector('#claudia-content :is(.diff-list, [data-change-id])');
            }

            function postMarkdownChange() {
                if (!canPost()) {
                    return;
                }
                window.clearTimeout(pendingPost);
                pendingPost = window.setTimeout(function() {
                    if (!canPost()) {
                        return;
                    }
                    window.webkit.messageHandlers.markdownChange.postMessage(serializeMarkdown());
                }, 250);
            }

            document.body.addEventListener('input', postMarkdownChange);
        })();
        """
    }

    private static func stylesheet(framework: RecipeFramework, includesDiffStyles: Bool = false) -> String {
        var rules = """
        :root {
            color-scheme: light dark;
            --accent: \(framework.htmlAccentHex);
        }
        * { box-sizing: border-box; }
        html {
            -webkit-text-size-adjust: 100%;
            text-size-adjust: 100%;
            font-size: 10pt;
            height: 100%;
            overflow: hidden;
        }
        html, body {
            margin: 0;
            padding: 0;
            background: #ffffff;
            color: #1d1d1f;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
        }
        body {
            box-sizing: border-box;
            height: 100%;
            overflow-x: hidden;
            overflow-y: auto;
            overscroll-behavior: contain;
            padding: 14px 16px 18px;
            font-size: 1rem;
            line-height: 1.45;
            outline: none;
            -webkit-user-select: text;
            user-select: text;
        }
        body[data-interactive="true"] {
            cursor: text;
        }
        .framework-label {
            margin: 0 0 12px;
            font-size: 0.8rem;
            font-weight: 600;
            letter-spacing: 0.08em;
            color: var(--accent);
        }
        h1.recipe-title {
            margin: 0 0 8px;
            font-size: 1.45rem;
            font-weight: 700;
            line-height: 1.2;
        }
        h1, h2, h3 {
            margin: 0;
        }
        h2 {
            margin-top: 12px;
            margin-bottom: 6px;
            font-size: 1.12rem;
            font-weight: 600;
        }
        h3 {
            margin-top: 10px;
            margin-bottom: 4px;
            font-size: 1.02rem;
            font-weight: 600;
        }
        p {
            margin: 0 0 8px;
            color: #636366;
        }
        ul, ol {
            margin: 0 0 8px;
            padding-left: 16px;
        }
        li {
            margin-bottom: 4px;
        }
        li:last-child {
            margin-bottom: 0;
        }
        """

        if includesDiffStyles {
            rules += """

        .diff-list {
            list-style: none;
            padding-left: 0;
        }
        .diff-list > li {
            position: relative;
            padding-left: 16px;
        }
        .diff-marker {
            position: absolute;
            left: -8px;
            width: 24px;
            padding-right: 0.35em;
            text-align: right;
            -webkit-user-select: none;
            user-select: none;
        }
        [data-change-id] {
            position: relative;
            padding-right: 52px;
        }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]) {
            margin: -2px -6px 2px;
            padding: 2px 58px 2px 22px;
            border-radius: 6px;
        }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]):last-child {
            margin-bottom: -2px;
        }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]) > .diff-marker {
            left: -2px;
        }
        [data-diff="block"] .diff-list {
            margin-bottom: 0;
        }
        [data-diff="block"] {
            margin-bottom: 8px;
        }
        [data-diff="block"] li:is([data-diff="added"], [data-diff="removed"]) {
            padding-right: 6px;
        }
        [data-diff="added"], ins {
            color: #1b7f3b;
            background: rgba(27, 127, 59, 0.16);
        }
        [data-diff="removed"], del {
            color: #b42318;
            background: rgba(180, 35, 24, 0.14);
        }
        [data-diff="removed"] .diff-text, del {
            text-decoration: line-through;
            text-decoration-color: currentColor;
        }
        ins, del {
            padding: 0 2px;
            border-radius: 3px;
            -webkit-box-decoration-break: clone;
            box-decoration-break: clone;
        }
        ins {
            text-decoration: none;
        }
        .diff-actions {
            position: absolute;
            top: 0;
            right: 0;
            display: flex;
            align-items: center;
            gap: 2px;
            height: 1lh;
            -webkit-user-select: none;
            user-select: none;
        }
        li:is([data-diff="added"], [data-diff="removed"]) > .diff-actions {
            top: 2px;
            right: 6px;
        }
        .diff-action {
            display: inline-flex;
            align-items: center;
            justify-content: center;
            width: 22px;
            height: 18px;
            margin: 0;
            padding: 0;
            border: 0;
            border-radius: 6px;
            background: transparent;
            color: #636366;
            cursor: pointer;
            -webkit-appearance: none;
            appearance: none;
        }
        .diff-action:hover {
            background: rgba(0, 0, 0, 0.08);
        }
        .diff-action:active {
            background: rgba(0, 0, 0, 0.14);
        }
        .diff-action:disabled {
            background: transparent;
            opacity: 0.35;
            cursor: default;
        }
        """
        }

        return rules
    }
}
