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
        case .top: ""
        case .firstChange: "change"
        case .offset(let offset): String(offset)
        }
    }
}

enum RecipeMarkdownDocument {
    static func html(
        markdown: String,
        framework: RecipeFramework,
        isInteractive: Bool = true,
        scroll: RecipePageScroll = .top,
        scene: RecipeSceneMode = .off
    ) -> String {
        let body = MarkdownToHTML.convert(
            withScene(RecipeMarkdownFrontmatter.renderableBody(markdown), framework: framework, mode: scene)
        )
        return documentHTML(
            body: body,
            framework: framework,
            isInteractive: isInteractive,
            includesDiffStyles: false,
            scroll: scroll,
            script: editScript(framework: framework)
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
            includesDiffStyles: true,
            scroll: scroll,
            script: reviewScript
        )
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
        let parts = RecipeMarkdownRecipeParser.parse(markdown, framework: framework)
            .map { RecipeLayers.parts(for: $0, framework: framework) } ?? []
        let scene = RecipeMarkdownScene.html(parts: parts, framework: framework, mode: mode, layersMarkdown: layers)
        if !scene.isEmpty {
            kept.insert(contentsOf: [scene, ""], at: firstSection)
        }
        return kept.joined(separator: "\n")
    }

    private static func documentHTML(
        body: String,
        framework: RecipeFramework,
        isInteractive: Bool,
        includesDiffStyles: Bool,
        scroll: RecipePageScroll,
        script: String
    ) -> String {
        let hasScene = body.contains("<div class=\"scene\"")
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <style>
        \(stylesheet(framework: framework, includesDiffStyles: includesDiffStyles))
        figure[data-recipe] { margin: 1em 0; overflow-x: auto; }
        figure table { width: 100%; border-collapse: collapse; }
        figure :is(th, td) { text-align: start; padding: .45em .7em; border-bottom: 1px solid color-mix(in srgb, currentColor 18%, transparent); }
        figure th { background: color-mix(in srgb, currentColor 8%, transparent); }
        \(hasScene ? RecipeMarkdownScene.stylesheet : "")
        </style>
        </head>
        <body
            data-interactive="\(isInteractive ? "true" : "false")"
            data-scroll="\(scroll.attribute)"
            contenteditable="\(isInteractive ? "true" : "false")"
            spellcheck="true"
        >
        \(body)
        <script>
        \(script)
        \(scrollScript)
        \(hasScene ? RecipeMarkdownScene.script : "")
        </script>
        </body>
        </html>
        """
    }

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
            var target = document.body.dataset.scroll || '';
            var pendingPost;

            window.claudiaApplyScroll = function() {
                if (target === 'change') {
                    var first = document.querySelector('[data-change-id]');
                    if (first) {
                        first.scrollIntoView({ block: 'center' });
                    }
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
            if (document.body.dataset.interactive !== 'true') {
                return;
            }

            var pendingPost;

            function cleanText(value) {
                return (value || '').replace(/\\u00a0/g, ' ').replace(/[ \\t]+/g, ' ').trim();
            }

            function blockText(node) {
                return cleanText(node.innerText || node.textContent || '');
            }

            function listItemText(item) {
                return cleanText(item.innerText || item.textContent || '');
            }

            function serializeList(list) {
                var ordered = list.tagName.toLowerCase() === 'ol';
                return Array.from(list.children)
                    .filter(function(item) { return item.tagName && item.tagName.toLowerCase() === 'li'; })
                    .map(function(item, index) {
                        var marker = ordered ? (index + 1) + '. ' : '- ';
                        return marker + listItemText(item);
                    })
                    .filter(function(line) { return line.trim().length > 2; })
                    .join('\\n');
            }

            function serializeMarkdown() {
                var blocks = [];
                Array.from(document.body.children).forEach(function(node) {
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

            function postMarkdownChange() {
                window.clearTimeout(pendingPost);
                pendingPost = window.setTimeout(function() {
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
