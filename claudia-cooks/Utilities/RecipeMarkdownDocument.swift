//
//  RecipeMarkdownDocument.swift
//  claudia-cooks
//

import Foundation

enum RecipePageScroll: Equatable, Sendable {
    case top
    case firstChange
    case offset(Double)
    //* leaves the page where the reader has it
    case stay

    fileprivate var attribute: String {
        switch self {
        case .top: "top"
        case .firstChange: "change"
        case .offset(let offset): String(offset)
        case .stay: ""
        }
    }
}

enum RecipeMarkdownDocument {
    static func bodyHTML(
        markdown: String,
        framework: RecipeFramework,
        scene: RecipeSceneMode = .off
    ) -> String {
        bodyHTML(markdown: markdown, framework: framework, scene: scene, budget: .infinity)!
    }

    private struct Page {
        let markdown: String
        let framework: RecipeFramework
        let scene: RecipeSceneMode
        let html: String
    }

    //* the pages made last, with the newest at the end
    private static var pages: [Page] = []

    //* gives nil when it takes longer than the seconds in the budget, and gets further each time, since the lines it read are remembered
    static func bodyHTML(
        markdown: String,
        framework: RecipeFramework,
        scene: RecipeSceneMode,
        budget: Double
    ) -> String? {
        if let index = pages.lastIndex(where: { $0.framework == framework && $0.scene == scene && $0.markdown == markdown }) {
            let page = pages.remove(at: index)
            pages.append(page)
            return page.html
        }

        let source = withScene(RecipeMarkdownFrontmatter.renderableBody(markdown), framework: framework, mode: scene)
        let plain = MarkdownToHTML.convert(RecipeMarkdownMacroChart.replacingNutrition(in: source))
        guard let chips = RecipeMarkdownRichChips.annotate(plain, until: CFAbsoluteTimeGetCurrent() + budget),
              let html = RecipeMarkdownIngredientIcons.annotate(chips, until: CFAbsoluteTimeGetCurrent() + budget) else { return nil }
        pages.append(Page(markdown: markdown, framework: framework, scene: scene, html: html))
        if pages.count > 32 { pages.removeFirst() }
        return html
    }

    static func html(
        markdown: String,
        framework: RecipeFramework,
        isInteractive: Bool = true,
        scroll: RecipePageScroll = .top,
        scene: RecipeSceneMode = .off,
        drawChart: Bool = false
    ) -> String {
        html(
            body: bodyHTML(markdown: markdown, framework: framework, scene: scene), framework: framework,
            isInteractive: isInteractive, scroll: scroll, drawChart: drawChart
        )
    }

    static func html(
        body: String,
        framework: RecipeFramework,
        isInteractive: Bool,
        scroll: RecipePageScroll,
        drawChart: Bool
    ) -> String {
        documentHTML(
            body: body,
            framework: framework,
            isInteractive: isInteractive,
            includesEditScript: true,
            drawChart: drawChart,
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
        scroll: RecipePageScroll,
        drawChart: Bool = false,
        framework: RecipeFramework? = nil
    ) -> String? {
        guard let encodedHTML = jsStringLiteral(bodyHTML),
              let encodedScroll = jsStringLiteral(scroll.attribute) else {
            return nil
        }
        let colors = framework.map { "{ accent: '\($0.htmlAccentHex)', fill: '\($0.htmlFillHex)' }" } ?? "null"
        return "window.claudiaUpdateBody ? window.claudiaUpdateBody(\(encodedHTML), \(isInteractive ? "true" : "false"), \(encodedScroll), \(drawChart), \(colors)) : false;"
    }

    //* builds a JS call that puts another recipe on the page
    //* it answers with the text typed on the recipe before that wasn't sent yet, and where that recipe was scrolled to
    static func turnPageJavaScript(
        bodyHTML: String,
        framework: RecipeFramework,
        isInteractive: Bool,
        scroll: RecipePageScroll,
        drawChart: Bool
    ) -> String? {
        guard let encodedHTML = jsStringLiteral(bodyHTML),
              let encodedScroll = jsStringLiteral(scroll.attribute) else {
            return nil
        }
        return """
            window.claudiaTurnPage ? window.claudiaTurnPage(\(encodedHTML), \(isInteractive), \(encodedScroll), \(drawChart), \
            '\(framework.htmlAccentHex)', '\(framework.htmlFillHex)') : null;
            """
    }

    private static func jsStringLiteral(_ value: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              data.count >= 2 else {
            return nil
        }
        let literal = String(decoding: data.dropFirst().dropLast(), as: UTF8.self)
        guard literal.utf8.contains(0xE2), literal.contains("\u{2028}") || literal.contains("\u{2029}") else { return literal }
        return literal
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    //* takes the Layers line off the page and puts the scene, which carries the line, above the first section
    //* a hidden scene stays where the line was, so a save puts it back in its place
    private static func withScene(_ markdown: String, framework: RecipeFramework, mode: RecipeSceneMode) -> String {
        var kept: [String] = []
        var layers: String?
        var layersPlace: Int?
        var firstSection: Int?

        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if layers == nil, trimmed.first != "-", trimmed.first != "#", let body = RecipeLayers.body(of: trimmed), !isTyped(trimmed) {
                layers = body
                layersPlace = kept.count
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

        guard firstSection != nil || layers != nil else { return markdown }
        let mode = firstSection == nil ? .off : mode
        let recipe = mode == .settled ? RecipeMarkdownRecipeParser.parse(markdown, framework: framework) : nil
        let scene = RecipeMarkdownScene.html(
            parts: recipe.map { RecipeLayers.parts(for: $0, framework: framework) } ?? [],
            framework: framework,
            mode: mode,
            layersMarkdown: layers,
            ingredients: recipe?.ingredientEntries ?? []
        )
        if !scene.isEmpty {
            let place = mode == .off ? layersPlace ?? firstSection : firstSection
            kept.insert(contentsOf: ["", scene, ""], at: place ?? kept.count)
        }
        return kept.joined(separator: "\n")
    }

    //* whether the line is text that only starts like the Layers line, which the app writes with a plain colon
    private static func isTyped(_ layers: String) -> Bool {
        let label = layers.prefix { $0 != ":" && $0 != "：" }
        return label.contains("\\") || layers.dropFirst(label.count).first != ":"
    }

    private static func documentHTML(
        body: String,
        framework: RecipeFramework,
        isInteractive: Bool,
        includesEditScript: Bool,
        drawChart: Bool = false,
        scroll: RecipePageScroll
    ) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
        \(stylesheet(framework: framework, includesDiffStyles: true))
        #claudia-content { display: block; margin: 0; padding: 0; }
        .recipe-body, h1.recipe-title { outline: none; }
        h1.recipe-title { min-height: 1.2em; }
        h1.recipe-title:empty::before { content: attr(data-title); opacity: .35; }
        figure[data-recipe] { margin: 1em 0; overflow-x: auto; }
        figure table { width: 100%; border-collapse: collapse; }
        figure :is(th, td) { text-align: start; padding: .45em .7em; border-bottom: 1px solid color-mix(in srgb, currentColor 18%, transparent); }
        figure th { background: color-mix(in srgb, currentColor 8%, transparent); }
        \(RecipeMarkdownScene.stylesheet)
        \(RecipeMarkdownRichChips.stylesheet)
        \(RecipeMarkdownMacroChart.stylesheet)
        \(RecipeMarkdownIngredientIcons.stylesheet)
        \(RecipeMarkdownHeadings.stylesheet)
        \(focusStylesheet)
        </style>
        </head>
        <body
            data-interactive="\(isInteractive ? "true" : "false")"
            data-scroll="\(scroll.attribute)"
            spellcheck="true"
        >
        <main id="claudia-content">\(body)</main>
        <script>
        \(includesEditScript ? editScript : "")
        \(reviewScript)
        \(scrollScript)
        \(focusScript)
        window.claudiaInitScene = function() {
        \(RecipeMarkdownScene.script)
        };
        window.claudiaInitScene();
        \(RecipeMarkdownIngredientIcons.script)
        \(frameworkLabelScript)
        \(RecipeMarkdownHeadings.script)
        \(RecipeMarkdownRichChips.script)
        \(motionScript)
        \(updateBodyScript)
        \(drawChart ? "window.claudiaMotion.play(document.getElementById('claudia-content'), true);" : "")
        </script>
        </body>
        </html>
        """
    }

    //* compares the page before and after a swap, and animates what is new or has another number
    private static let motionScript = """
        (function() {
            var PARTS = '.rich-chip, .ingredient-bullet-icon';
            var ENTER = 220, UPDATE = 300, CHART_ENTER = 800, CHART_UPDATE = 500;
            // the last page that wasn't a review, which is null until there is one
            var shown = null;
            var lastChart = null;
            var targets = '.macro-row, .macro-slice, .macro-previous';
            function isolate(event) {
                var chart = event.target.closest?.('.macro-chart');
                if (!chart) return;
                var target = event.type === 'pointerout' ? event.relatedTarget : event.target;
                var part = target?.closest?.(targets);
                var name = part && chart.contains(part) ? part.dataset.macro : null;
                chart.querySelectorAll(targets).forEach(function(item) {
                    item.classList.toggle('is-dimmed', !!name && item.dataset.macro !== name);
                    item.classList.toggle('is-focused', item.dataset.macro === name);
                });
            }
            document.addEventListener('pointerover', isolate);
            document.addEventListener('pointerout', isolate);

            function readPart(element) {
                return { text: element.textContent, motion: element.claudiaMotion, element: element };
            }

            //* lists the paragraphs and list items with their place under a heading and the parts they hold
            function readLines(root) {
                var section = '';
                var count = 0;
                var lines = [];
                var blocks = [];
                Array.from(root.children).forEach(function(block) {
                    blocks = blocks.concat(block.matches('.recipe-body') ? Array.from(block.children) : [block]);
                });
                blocks.forEach(function(block) {
                    if (block.matches('h1, h2')) {
                        section = block.textContent;
                        count = 0;
                        return;
                    }
                    if (block.matches('figure, .scene, .macro-anchor')) return;
                    var items = block.matches('ul, ol') ? Array.from(block.querySelectorAll('li')) : [block];
                    items.forEach(function(item, index) {
                        var counts = {};
                        var parts = {};
                        item.querySelectorAll(PARTS).forEach(function(element) {
                            var kind = element.dataset.chipKind || 'icon';
                            counts[kind] = (counts[kind] || 0) + 1;
                            parts[kind + counts[kind]] = element;
                        });
                        lines.push({ section: section, place: count + '.' + index, text: item.textContent, parts: parts });
                    });
                    count += 1;
                });
                return lines;
            }

            function chartLayout(chart) {
                return Array.from(chart.querySelectorAll('.macro-slice'), function(slice) {
                    return [slice.dataset.macro, slice.style.getPropertyValue('--start'), slice.style.getPropertyValue('--share')].join(':');
                }).join('|');
            }

            function readChart(root) {
                var chart = root.querySelector('.macro-chart');
                if (!chart) return null;
                var values = {};
                var slices = {};
                chart.querySelectorAll('.macro-value').forEach(function(element) {
                    values[element.dataset.macro] = readPart(element);
                });
                chart.querySelectorAll('.macro-slice').forEach(function(slice) {
                    var style = getComputedStyle(slice);
                    slices[slice.dataset.macro] = {
                        start: style.getPropertyValue('--start'), share: style.getPropertyValue('--share'),
                        fromStart: slice.style.getPropertyValue('--from-start'), fromShare: slice.style.getPropertyValue('--from-share')
                    };
                });
                return { layout: chartLayout(chart), motion: chart.claudiaMotion, values: values, slices: slices };
            }

            function isRunning(motion) {
                return !!motion && performance.now() - motion.started < motion.duration;
            }

            function begin(element, mode, duration, running) {
                var motion = running || { mode: mode, duration: duration, started: performance.now() };
                var elapsed = Math.round(performance.now() - motion.started);
                element.claudiaMotion = motion;
                element.style.setProperty('--chip-delay', (elapsed > 0 ? -elapsed : 0) + 'ms');
                element.classList.add('is-' + motion.mode);
                window.setTimeout(function() {
                    if (element.claudiaMotion !== motion) return;
                    element.claudiaMotion = null;
                    element.classList.remove('is-' + motion.mode);
                    element.style.removeProperty('--chip-delay');
                }, motion.duration - elapsed + 60);
            }

            function compare(element, old, isStreaming) {
                var text = element.textContent;
                // a part that stayed on the page goes on with what it was doing
                if (old && old.element === element) return;
                if (!old) {
                    begin(element, 'entering', ENTER);
                } else if (isRunning(old.motion) && (old.motion.mode === 'entering' || old.text === text)) {
                    begin(element, '', 0, old.motion);
                } else if (old.text !== text && !(isStreaming && text.indexOf(old.text) === 0)) {
                    // a longer text in a recipe that is still being written is the same amount
                    begin(element, 'updating', UPDATE);
                }
            }

            function playLines(root) {
                var before = shown.lines.slice();
                function take(matches) {
                    var index = before.findIndex(matches);
                    return index < 0 ? null : before.splice(index, 1)[0];
                }
                var lines = readLines(root);
                // lines that only moved are paired first, so adding one line doesn't change the rest
                lines.forEach(function(line) {
                    function isSame(old) { return old.section === line.section && old.text === line.text; }
                    line.old = take(function(old) { return isSame(old) && old.place === line.place; }) || take(isSame);
                });
                lines.forEach(function(line) {
                    var old = line.old || take(function(old) { return old.section === line.section && old.place === line.place; });
                    Object.keys(line.parts).forEach(function(key) {
                        compare(line.parts[key], old && old.parts[key], shown.isStreaming);
                    });
                });
            }

            function playChart(root, drawChart) {
                var chart = root.querySelector('.macro-chart');
                var old = lastChart;
                if (!chart) return;
                if (drawChart) {
                    begin(chart, 'entering', CHART_ENTER);
                    return;
                }
                if (!old) return;
                var isSame = old.layout === chartLayout(chart);
                var running = isRunning(old.motion) && (isSame || old.motion.mode === 'entering') ? old.motion : null;
                chart.querySelectorAll('.macro-value').forEach(function(element) {
                    var value = old.values[element.dataset.macro];
                    if (value && !element.querySelector("ins, del")) compare(element, value, false);
                });
                if (!running && isSame) return;
                chart.querySelectorAll('.macro-slice').forEach(function(slice) {
                    var from = old.slices[slice.dataset.macro];
                    slice.style.setProperty('--from-start', from ? (running && from.fromStart) || from.start : slice.style.getPropertyValue('--start'));
                    slice.style.setProperty('--from-share', from ? (running && from.fromShare) || from.share : '0');
                });
                begin(chart, 'updating', CHART_UPDATE, running);
            }

            window.claudiaMotion = {
                //* another recipe comes in whole, since its text isn't a change to the one before
                forget: function() {
                    shown = null;
                    lastChart = null;
                },
                remember: function(root) {
                    lastChart = readChart(root);
                    if (root.querySelector('.diff-list, [data-change-id]')) return;
                    shown = {
                        isStreaming: document.body.dataset.interactive !== 'true',
                        lines: readLines(root).map(function(line) {
                            Object.keys(line.parts).forEach(function(key) { line.parts[key] = readPart(line.parts[key]); });
                            return line;
                        })
                    };
                },
                play: function(root, drawChart) {
                    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
                    if (shown && !root.querySelector('.diff-list, [data-change-id]')) playLines(root);
                    playChart(root, drawChart);
                }
            };
        })();
        """

    private static let updateBodyScript = """
        (function() {
            //* notes the text each block was made from, before the page's scripts change it
            function keepSources(blocks) {
                blocks.forEach(function(block) {
                    block.claudiaSource = block.outerHTML;
                    if (block.matches('ul, ol')) keepSources(Array.from(block.children));
                });
            }

            function isLead(block) { return block.matches('h1, .framework-label'); }

            //* puts the new blocks in place of the old ones, and leaves each one that is the same alone
            function writeBlocks(host, old, fresh) {
                fresh.forEach(function(block, index) {
                    var shown = old[index];
                    if (!shown) {
                        host.appendChild(block);
                    } else if (shown.claudiaSource !== block.claudiaSource) {
                        if (block.matches('ul, ol') && shown.tagName === block.tagName && shown.getAttribute('start') === block.getAttribute('start')) {
                            shown.claudiaSource = block.claudiaSource;
                            writeBlocks(shown, Array.from(shown.children), Array.from(block.children));
                        } else {
                            shown.replaceWith(block);
                        }
                    }
                });
                old.slice(fresh.length).forEach(function(block) { block.remove(); });
            }

            //* adds what a recipe being written has gained since the last update
            //! rebuilding the whole page each time draws every line again, which stutters under a scroll
            function writeParts(root, html) {
                var host = root.querySelector(':scope > .recipe-body');
                if (!host) return false;
                var lead = Array.from(root.children).filter(function(block) { return block !== host; });
                var rest = Array.from(host.children);
                if (lead.concat(rest).some(function(block) { return !block.claudiaSource; })) return false;
                var template = document.createElement('template');
                template.innerHTML = html;
                var fresh = Array.from(template.content.children);
                var start = fresh.findIndex(function(block) { return !isLead(block); });
                if (start < 0) start = fresh.length;
                if (start !== lead.length) return false;
                keepSources(fresh);
                writeBlocks(root, lead, fresh.slice(0, start));
                writeBlocks(host, rest, fresh.slice(start));
                return true;
            }

            window.claudiaUpdateBody = function(html, isInteractive, scrollTarget, drawChart, colors, isNewRecipe) {
                var root = document.getElementById('claudia-content');
                if (!root) {
                    return false;
                }
                if (window.claudiaCancelPendingEdit) {
                    window.claudiaCancelPendingEdit();
                }
                var caret = window.claudiaReadCaret && !isNewRecipe ? window.claudiaReadCaret() : null;
                // a page waiting for its first recipe has nothing to animate from
                var isFirst = !root.hasChildNodes();
                if (isNewRecipe) window.claudiaMotion.forget(); else if (!isFirst) window.claudiaMotion.remember(root);
                if (colors) {
                    document.documentElement.style.setProperty('--accent', colors.accent);
                    document.documentElement.style.setProperty('--fill', colors.fill);
                }
                var scene = root.querySelector('.scene');
                var isWriting = !isInteractive && !isNewRecipe && !drawChart && document.body.dataset.interactive === 'false';
                if (!(isWriting && writeParts(root, html))) {
                    root.innerHTML = html;
                    keepSources(Array.from(root.children));
                }
                document.body.dataset.interactive = isInteractive ? 'true' : 'false';
                document.body.dataset.scroll = scrollTarget || '';
                if (window.claudiaArrange) {
                    window.claudiaArrange();
                }
                if (!isFirst || drawChart) window.claudiaMotion.play(root, drawChart);
                // a scene that stayed on the page already has its listeners
                if (window.claudiaInitScene && !(scene && scene.isConnected)) {
                    window.claudiaInitScene();
                }
                if (window.claudiaApplyScroll) {
                    window.claudiaApplyScroll();
                }
                if (window.claudiaRestoreCaret) {
                    window.claudiaRestoreCaret(caret);
                }
                if (window.claudiaReportFormat) {
                    window.claudiaReportFormat();
                }
                return true;
            };

            window.claudiaTurnPage = function(html, isInteractive, scrollTarget, drawChart, accent, fill) {
                var answer = {
                    typed: window.claudiaFlushPendingEdit ? window.claudiaFlushPendingEdit() : null,
                    offset: document.body.scrollTop,
                    isTurned: false
                };
                // a review has no edit script, so a recipe that can be typed in needs a new page
                if (isInteractive && !window.claudiaForgetRecipe) return answer;
                if (document.activeElement) document.activeElement.blur();
                window.getSelection().removeAllRanges();
                if (window.claudiaForgetRecipe) window.claudiaForgetRecipe();
                answer.isTurned = window.claudiaUpdateBody(html, isInteractive, scrollTarget, drawChart, { accent: accent, fill: fill }, true);
                return answer;
            };
        })();
        """

    //* one change at a time, for the iPhone's review bar
    #if os(iOS)
    private static let focusStylesheet = """
        .diff-action { display: none; }
        [data-change-id] { padding-right: 0; }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]) { padding-right: 6px; }
        /* a finger needs more room than the icon takes */
        .ingredient-bullet-icon {
            box-sizing: content-box;
            margin: calc(-.2rem - 5px) calc(.5rem - 6px) calc(-.2rem - 5px) calc(-14px - var(--hang));
            padding: 5px 6px 5px 14px;
            background-origin: content-box;
        }
        [data-change-id].is-later { opacity: .55; }
        """

    private static let focusScript = """
        window.claudiaFocusChange = function(id) {
            var focused = null;
            document.querySelectorAll('[data-change-id]').forEach(function(change) {
                var isFocused = change.dataset.changeId === id;
                change.classList.toggle('is-later', !isFocused);
                if (isFocused) focused = change;
            });
            var isStill = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
            if (focused) focused.scrollIntoView({ block: 'center', behavior: isStill ? 'auto' : 'smooth' });
        };
        """
    #else
    private static let focusStylesheet = ""
    private static let focusScript = ""
    #endif

    //* asks the app for its framework menu, at the lower left corner of the label
    private static let frameworkLabelScript = """
        document.addEventListener('click', function(event) {
            var label = event.target.closest ? event.target.closest('.framework-label') : null;
            var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.pickFramework;
            if (!label || !handler) return;
            var box = label.getBoundingClientRect();
            handler.postMessage({ x: box.left, y: box.bottom + 4 });
        });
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

    private static let editScript = """
        (function() {
            var pendingPost = null;

            window.claudiaCancelPendingEdit = function() {
                window.clearTimeout(pendingPost);
                pendingPost = null;
            };

            //* hands over text typed since the last post, for an undo that comes before it was sent
            window.claudiaFlushPendingEdit = function() {
                if (pendingPost === null) {
                    return null;
                }
                window.claudiaCancelPendingEdit();
                return canPost() ? serializeMarkdown() : null;
            };

            \(serializeScript)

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
                    pendingPost = null;
                    if (!canPost()) {
                        return;
                    }
                    window.webkit.messageHandlers.markdownChange.postMessage(serializeMarkdown());
                }, 250);
            }

            //* sends typed text at once when the page loses the keyboard or a shortcut such as Quit starts
            function postPendingEdit() {
                if (pendingPost === null) return;
                var markdown = window.claudiaFlushPendingEdit();
                if (markdown !== null) window.webkit.messageHandlers.markdownChange.postMessage(markdown);
            }
            window.addEventListener('blur', postPendingEdit);
            document.body.addEventListener('focusout', postPendingEdit);
            document.body.addEventListener('keydown', function(event) {
                if (event.key === 'Meta') postPendingEdit();
            });

            document.body.addEventListener('input', function(event) {
                keepTitle();
                if (!event.isComposing) tidyText();
                postMarkdownChange();
                if (!event.isComposing) refreshChips();
            });
            document.body.addEventListener('compositionend', function() { refreshChips(); });

            document.body.addEventListener('beforeinput', function(event) {
                var isDelete = event.inputType.indexOf('delete') === 0;
                // a run of deletions starts after typing or with a selection
                if (isDelete && (!lastInput.isDelete || !window.getSelection().isCollapsed)) rememberTitle();
                var isTyping = isDelete || /^insert(Text|Paragraph|LineBreak)$/.test(event.inputType);
                lastInput = { isDelete: isDelete, isTyping: isTyping, hitsChip: isDelete && deleteHitsChip(/Forward/.test(event.inputType)) };
                //! backspace at the start of the heading would delete the chart beside it, and the Nutrition section with it
                var chart = document.querySelector('.macro-chart');
                if (!chart || event.inputType.indexOf('delete') !== 0 || !window.getSelection().isCollapsed) return;
                var isHit = event.getTargetRanges().some(function(target) {
                    var range = document.createRange();
                    range.setStart(target.startContainer, target.startOffset);
                    range.setEnd(target.endContainer, target.endOffset);
                    return range.intersectsNode(chart);
                });
                if (isHit) event.preventDefault();
            });
            \(formatScript)
            \(paperScript)

            window.claudiaForgetRecipe = function() {
                savedRange = undefined;
                savedActive = [];
                held = null;
                lastState = undefined;
                lastInput = { isDelete: false, hitsChip: false };
                // an answer about the recipe before is for text that is gone
                chipRequest += 1;
            };
        })();
        """

    //* reads the paper back into Markdown, where text typed with a * or ~~ comes out escaped
    private static let serializeScript = #"""
        var BOLD = 1, ITALIC = 2, STRIKE = 4;
            var MARKS = { 1: '**', 2: '*', 4: '~~' };
            var BLOCK = /^(P|DIV|H[1-6]|UL|OL|LI|FIGURE|BLOCKQUOTE|PRE|TABLE|TBODY|THEAD|TR|TD|TH|SECTION|ARTICLE|HR)$/;
            // the start of a line that reads as a list, a heading or a rule
            var MARKER = /^([0-9]*)([.)]|(?<![0-9])[-+#])/;
            var HOLDS_BLOCKS = ':scope > :is(ul, ol, h1, h2, h3, figure, .scene, .macro-anchor)';

            // the values that leave a style as it is around them
            var KEEPS = /^(inherit|unset|revert|revert-layer)$/;

            function formatsOf(element, formats) {
                var tag = element.tagName;
                var style = element.style;
                if (tag === 'B' || tag === 'STRONG') formats |= BOLD;
                if (tag === 'I' || tag === 'EM') formats |= ITALIC;
                if (tag === 'S' || tag === 'DEL' || tag === 'STRIKE') formats |= STRIKE;
                if (style.fontWeight && !KEEPS.test(style.fontWeight)) {
                    formats = /bold/.test(style.fontWeight) || parseInt(style.fontWeight, 10) >= 600 ? formats | BOLD : formats & ~BOLD;
                }
                if (style.fontStyle && !KEEPS.test(style.fontStyle)) {
                    formats = style.fontStyle === 'normal' ? formats & ~ITALIC : formats | ITALIC;
                }
                if (/line-through/.test(style.textDecorationLine || style.textDecoration)) formats |= STRIKE;
                return formats;
            }

            var DRAWN = '.ingredient-bullet-icon, .macro-chart, .macro-anchor';

            // the characters of each line with their formats, where a block or a br starts a new line
            function readLines(nodes) {
                var lines = [[]];
                function add(node, formats) {
                    if (node.nodeType === Node.TEXT_NODE) {
                        Array.from(node.data).forEach(function(character) {
                            lines[lines.length - 1].push({ text: /\s/.test(character) ? ' ' : character, formats: formats });
                        });
                    } else if (node.nodeType === Node.ELEMENT_NODE && node.tagName !== 'SCRIPT' && !node.matches(DRAWN)) {
                        var breaks = node.tagName === 'BR' || BLOCK.test(node.tagName);
                        if (breaks) lines.push([]);
                        node.childNodes.forEach(function(child) { add(child, formatsOf(node, formats)); });
                        if (breaks) lines.push([]);
                    }
                }
                nodes.forEach(function(node) { add(node, 0); });
                return lines.map(tidy).filter(function(line) { return line.length; });
            }

            // joins runs of spaces, trims the ends, and keeps a format on a space only when it goes on after it
            function tidy(line) {
                var kept = line.filter(function(item, index) {
                    return item.text !== ' ' || (index > 0 && line[index - 1].text !== ' ');
                });
                if (kept.length && kept[kept.length - 1].text === ' ') kept.pop();
                return kept.map(function(item, index) {
                    return item.text !== ' ' ? item
                        : { text: ' ', formats: item.formats & kept[index - 1].formats & kept[index + 1].formats };
                });
            }

            function plainText(line) {
                return line.map(function(item) { return item.text; }).join('');
            }

            //* the formats on each letter of the markdown as MarkdownToHTML pairs its markers, or null when one has no partner
            function readFormats(markdown) {
                var characters = Array.from(markdown);
                var markers = [];
                var formats = [];
                for (var index = 0, end; index < characters.length; index = end) {
                    var character = characters[index];
                    end = index + 1;
                    if (character === '\\' && end < characters.length) {
                        if (!/[!-\/:-@\[-`{-~]/.test(characters[end])) formats.push(0);
                        formats.push(0);
                        end += 1;
                        continue;
                    }
                    while (/[*~]/.test(character) && characters[end] === character) end++;
                    var length = end - index;
                    if (character !== '*' && !(character === '~' && length === 2)) {
                        for (var count = 0; count < length; count++) formats.push(0);
                        continue;
                    }
                    markers.push({
                        character: character, length: length, count: length, place: formats.length,
                        canOpen: end < characters.length && characters[end] !== ' ', canClose: index > 0 && characters[index - 1] !== ' '
                    });
                }
                function pairs(opener, closer) {
                    if (!opener.canOpen || !opener.count || opener.character !== closer.character) return false;
                    return !(opener.canClose || closer.canOpen) || (opener.length + closer.length) % 3 !== 0
                        || (opener.length % 3 === 0 && closer.length % 3 === 0);
                }
                markers.forEach(function(closer, place) {
                    while (closer.canClose && closer.count) {
                        var start = place - 1;
                        while (start >= 0 && !pairs(markers[start], closer)) start--;
                        if (start < 0) break;
                        var opener = markers[start];
                        var used = Math.min(2, opener.count, closer.count);
                        var format = closer.character === '~' ? STRIKE : used === 2 ? BOLD : ITALIC;
                        for (var letter = opener.place; letter < closer.place; letter++) formats[letter] |= format;
                        opener.count -= used;
                        closer.count -= used;
                        markers.slice(start + 1, place).forEach(function(between) { between.canOpen = false; });
                    }
                });
                return markers.some(function(marker) { return marker.count; }) ? null : formats;
            }

            //* keeps the formats that a whole word has
            function wholeWords(line) {
                var start = 0;
                var words = line.slice();
                line.forEach(function(item, index) {
                    if (item.text !== ' ' && index + 1 < line.length) return;
                    var end = item.text === ' ' ? index : index + 1;
                    var shared = line.slice(start, end).reduce(function(formats, letter) { return formats & letter.formats; }, BOLD | ITALIC | STRIKE);
                    for (var place = start; place < end; place++) words[place] = { text: line[place].text, formats: shared };
                    start = end + 1;
                });
                return tidy(words);
            }

            //! stars inside a word can pair up another way, so the line is written again until it reads back as it was written
            function inlineMarkdown(line) {
                for (var attempt = 0; attempt < 8; attempt++) {
                    var markdown = writeInline(line);
                    var formats = readFormats(markdown);
                    var isRead = !!formats && formats.length === line.length;
                    if (isRead && line.every(function(item, index) { return item.formats === formats[index]; })) return markdown;
                    line = !isRead || attempt > 3 ? wholeWords(line)
                        : line.map(function(item, index) { return { text: item.text, formats: formats[index] }; });
                }
                return writeInline(line.map(function(item) { return { text: item.text, formats: 0 }; }));
            }

            function writeInline(line) {
                var escapesTildes = /~~/.test(plainText(line)) || line.some(function(item) { return item.formats & STRIKE; });
                var open = [];
                var dropped = 0;
                var markdown = '';
                // an escape before its colon keeps a typed Layers line on the page
                var colon = line.findIndex(function(item) { return item.text === ':'; });
                var label = plainText(line.slice(0, Math.max(colon, 0))).normalize('NFKD').replace(/[^\p{L}\p{N}]/gu, '');
                if (!/^[0-9]*layers?$/i.test(label)) colon = -1;
                // a tag or an entity would go when the recipe is read
                function readsAsHTML(index) {
                    var rest = line.slice(index, index + 80).map(function(item) { return item.text; }).join('');
                    return /^(?:<!--|<\/?(?:\#(MarkdownToHTML.tagNames))(?=[\s\/>])|&(?:#\d{1,6}|#x[0-9a-f]{1,6}|[a-z][a-z0-9]{1,7});)/i.test(rest);
                }

                function lasts(format, from) {
                    var end = from;
                    while (end < line.length && line[end].formats & format) end++;
                    return end;
                }

                line.forEach(function(item, index) {
                    if (item.text === ' ') dropped = 0;
                    var wanted = item.formats & ~dropped;
                    var reopened = 0;
                    var closed = 0;
                    while (open.some(function(format) { return !(wanted & format); })) {
                        closed = open.pop();
                        markdown += MARKS[closed];
                        reopened |= closed & wanted;
                    }
                    // stars that close and reopen inside one word run together, so the reopened one waits for the next word
                    if (item.text !== ' ') {
                        if (closed !== STRIKE) dropped |= reopened & (BOLD | ITALIC);
                        wanted &= ~dropped;
                        [BOLD, ITALIC, STRIKE]
                            .filter(function(format) { return wanted & format && open.indexOf(format) < 0; })
                            .sort(function(a, b) { return lasts(b, index) - lasts(a, index); })
                            .forEach(function(format) {
                                open.push(format);
                                markdown += MARKS[format];
                            });
                    }
                    var escapes = item.text === '\\' || item.text === '*' || (item.text === '~' && escapesTildes) || index === colon
                        || (/[<&]/.test(item.text) && readsAsHTML(index));
                    markdown += (escapes ? '\\' : '') + item.text;
                });
                while (open.length) markdown += MARKS[open.pop()];
                return markdown;
            }

            function escapeHTML(text) {
                return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
            }

            // after its mark, a row of dashes would read as a rule and [x] as a checkbox
            function escapeItem(text) { return text.replace(/^(- |[0-9]+\. )(?=[-\s]+$|\[[ xX]?\])/, '$1\\'); }

            function serializeBlocks(nodes) {
                var blocks = [];
                var loose = [];

                // the page can change to another framework after it loads
                function accent() { return getComputedStyle(document.documentElement).getPropertyValue('--accent').trim(); }
                function titleBlock(title) {
                    return '<h1 class="recipe-title" style="color: ' + accent() + '">' + escapeHTML(title) + '</h1>';
                }
                // lines that read as a list, a heading or a title when they are drawn again each stand alone
                function addParagraph(lines, isPlain) {
                    var plain = [];
                    function end() {
                        if (plain.length) blocks.push(plain.join('\n'));
                        plain = [];
                    }
                    lines.forEach(function(line) {
                        var text = escapeItem(inlineMarkdown(line).replace(/^(?=[<=])/, '\\'));
                        if (isPlain) text = text.replace(MARKER, '$1\\$2');
                        if (/^# ./.test(text)) {
                            if (takesTitle) {
                                end();
                                takesTitle = false;
                                blocks.push(titleBlock(plainText(line).slice(2)));
                                return;
                            }
                            text = '\\' + text;
                        }
                        if (/^(?:- |##{1,2} |[0-9]+\. |\\[-+#=]|[0-9]*\\[.)])/.test(text)) {
                            end();
                            blocks.push(text);
                        } else {
                            plain.push(text);
                        }
                    });
                    end();
                }
                function flush() {
                    addParagraph(readLines(loose));
                    loose = [];
                }

                nodes.forEach(function(node) {
                    // turning a list item back into text can leave it with no block of its own
                    if (node.nodeType !== Node.ELEMENT_NODE || !BLOCK.test(node.tagName)) {
                        loose.push(node);
                        return;
                    }
                    flush();

                    var tag = node.tagName.toLowerCase();
                    if (node.classList.contains('scene')) {
                        if (node.dataset.layers) blocks.push('\#(RecipeLayers.label): ' + node.dataset.layers);
                        return;
                    }
                    if (node.matches('.macro-chart, .macro-anchor')) {
                        if (node.matches('.macro-anchor')) blocks.push(node);
                        return;
                    }
                    if (node.classList.contains('recipe-body')) {
                        blocks = blocks.concat(serializeBlocks(node.childNodes));
                        return;
                    }
                    var lines = readLines([node]);
                    // an h1 the recipe came with is a title, wherever it sits, and one pasted into the text is a section
                    if (tag === 'h1' && (node.claudiaIsTitle || !node.closest('.recipe-body'))) {
                        var title = lines.map(plainText).join(' ') || node.dataset.title || '';
                        if (title) {
                            blocks.push(titleBlock(title));
                        }
                        return;
                    }
                    if (!lines.length) return;

                    if (tag === 'figure' && node.dataset.recipe) {
                        blocks.push(node.outerHTML);
                    } else if (node.classList.contains('framework-label')) {
                        blocks.push('<p class="framework-label">' + escapeHTML(lines.map(plainText).join(' ')) + '</p>');
                    } else if (tag === 'h1' || tag === 'h2' || tag === 'h3') {
                        lines.forEach(function(line) { blocks.push((tag === 'h3' ? '### ' : '## ') + inlineMarkdown(line)); });
                    } else if (tag === 'ul' || tag === 'ol') {
                        blocks.push(lines.map(function(line, index) {
                            return escapeItem((tag === 'ol' ? (index + node.start) + '. ' : '- ') + inlineMarkdown(line));
                        }).join('\n'));
                    } else if (node.querySelector(HOLDS_BLOCKS)) {
                        blocks = blocks.concat(serializeBlocks(node.childNodes));
                    } else {
                        addParagraph(lines, node.hasAttribute('data-plain'));
                    }
                });
                flush();
                return blocks;
            }

            // whether a typed "# " line can still become the page's title
            var takesTitle = false;

            function serializeMarkdown() {
                var root = document.getElementById('claudia-content') || document.body;
                takesTitle = !root.querySelector('h1');
                var blocks = serializeBlocks(root.childNodes);
                var chart = root.querySelector('.macro-chart');
                var nutrition = chart ? [chart.dataset.nutrition] : [];
                var place = blocks.findIndex(function(block) { return typeof block !== 'string'; });
                blocks.splice.apply(blocks, [place < 0 ? blocks.length : place, 0].concat(nutrition));
                // a first line of --- would open the block that holds the file's own details
                return blocks.filter(function(block) { return typeof block === 'string'; }).join('\n\n').replace(/^---(\n+|$)/, function(rule, gap) {
                    return '\\---' + (gap ? '\n\n' : '');
                });
            }
        """#

    //* runs inside the edit script, whose canPost and postMarkdownChange it uses
    private static let formatScript = #"""
        var STYLES = { bold: 'bold', italic: 'italic', strikethrough: 'strikeThrough' };
            // the last selection on the page with its buttons, and the one it had when it lost the keyboard
            var savedRange;
            var savedActive = [];
            var held = null;
            var lastState;
            // the title, the label above it and drawn sections save as plain text
            var LOCKED = 'h1, .framework-label, figure, .scene:not([hidden])';

            function contentRange() {
                var root = document.getElementById('claudia-content');
                var selection = window.getSelection();
                var range = selection.rangeCount ? selection.getRangeAt(0) : null;
                return range && root.contains(range.commonAncestorContainer) ? range : null;
            }

            function touches(range, selector) {
                return Array.from(document.querySelectorAll('#claudia-content :is(' + selector + ')'))
                    .some(function(element) { return range.intersectsNode(element); });
            }

            function enclosing(node, selector) {
                var element = node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
                return element ? element.closest(selector) : null;
            }

            function formatState() {
                var range = canPost() ? contentRange() || savedRange : null;
                // swapping the page's text leaves the old selection as a caret on the page itself
                var isLost = !range || !range.startContainer.isConnected
                    || (range.collapsed && range.startContainer.id === 'claudia-content');
                if (isLost || touches(range, LOCKED)) {
                    return { canFormat: false, canStyle: false, active: [] };
                }
                var lines = selectedLines(range);
                function isEvery(selector) { return lines.length > 0 && lines.every(function(line) { return line.matches(selector); }); }
                var canStyle = !lines.some(function(line) { return line.matches('h2, h3'); });
                var active = [];
                if (canStyle) {
                    active = Object.keys(STYLES).filter(function(style) {
                        return contentRange() ? document.queryCommandState(STYLES[style]) : savedActive.indexOf(style) >= 0;
                    });
                }
                if (isEvery('h2, h3')) active.push('heading');
                if (isEvery('ul > li')) active.push('bulletList');
                if (isEvery('ol > li')) active.push('numberedList');
                return { canFormat: true, canStyle: canStyle, active: active };
            }

            //* the paragraphs, headings and list items of the text, without the drawn parts
            function linesOf(parent) {
                return Array.from(parent.children).reduce(function(lines, child) {
                    if (child.matches('ul, ol') || (child.tagName === 'DIV' && child.querySelector(HOLDS_BLOCKS))) return lines.concat(linesOf(child));
                    var isLine = BLOCK.test(child.tagName) && !child.matches('h1, hr, .framework-label, figure, .scene, ' + DRAWN);
                    return isLine ? lines.concat(child) : lines;
                }, []);
            }

            function selectedLines(range) {
                var host = bodyHost();
                if (!host || !host.contains(range.startContainer)) return [];
                var lines = linesOf(host).filter(function(line) { return range.intersectsNode(line); });
                if (lines.length > 1) {
                    // a triple click ends at the start of the next line, which it doesn't select
                    var lead = document.createRange();
                    lead.selectNodeContents(lines[lines.length - 1]);
                    lead.setEnd(range.endContainer, range.endOffset);
                    if (!lead.toString()) lines.pop();
                }
                return lines;
            }

            //* the selection's two ends, held by the text they are in so moving that text can't lose them
            function readEdges() {
                var selection = window.getSelection();
                function deepest(node, offset) {
                    while (node && node.nodeType === Node.ELEMENT_NODE && node.childNodes.length) {
                        var isEnd = offset >= node.childNodes.length;
                        var child = node.childNodes[isEnd ? node.childNodes.length - 1 : offset];
                        if (child.nodeName === 'BR' || (child.nodeType === Node.ELEMENT_NODE && child.matches(DRAWN))) break;
                        node = child;
                        offset = !isEnd ? 0 : child.nodeType === Node.TEXT_NODE ? child.length : child.childNodes.length;
                    }
                    return { node: node, offset: offset };
                }
                return !selection.rangeCount ? [] : [
                    deepest(selection.anchorNode, selection.anchorOffset), deepest(selection.focusNode, selection.focusOffset)
                ];
            }

            function putEdges(edges) {
                if (!edges.length || !edges.every(function(edge) { return edge.node.isConnected; })) return;
                var places = edges.map(function(edge) {
                    var length = edge.node.nodeType === Node.TEXT_NODE ? edge.node.length : edge.node.childNodes.length;
                    return Math.min(edge.offset, length);
                });
                window.getSelection().setBaseAndExtent(edges[0].node, places[0], edges[1].node, places[1]);
            }

            //* gives text with no block of its own one
            function wrapLoose(parent, tag) {
                var loose = [];
                function wrap() {
                    if (loose.some(function(node) { return node.nodeType === Node.ELEMENT_NODE || /\S/.test(node.data); })) {
                        var block = document.createElement(tag);
                        loose[0].before(block);
                        block.append.apply(block, loose);
                    }
                    loose = [];
                }
                Array.from(parent.childNodes).forEach(function(node) {
                    if (node.nodeType === Node.ELEMENT_NODE && (BLOCK.test(node.tagName) || node.matches(DRAWN))) wrap(); else loose.push(node);
                });
                wrap();
            }

            //* joins neighbours with the same style and takes it off lone spaces, as a save does, so the chips come out the same
            function joinStyles(line) {
                var TAGS = ['b, strong', 'i, em', 's, strike, del'];
                keepLetters(line, function() {
                    TAGS.forEach(function(tags) {
                        line.querySelectorAll(tags).forEach(function(element) {
                            if (!element.isConnected) return;
                            if (!element.textContent.trim()) {
                                unwrap(element);
                                return;
                            }
                            while (element.nextSibling && element.nextSibling.nodeType === Node.ELEMENT_NODE && element.nextSibling.matches(tags)) {
                                var next = element.nextSibling;
                                element.append.apply(element, Array.from(next.childNodes));
                                next.remove();
                            }
                        });
                    });
                    line.normalize();
                });
            }

            function joinLists(list) {
                var before = list.previousElementSibling;
                if (before && before.tagName === list.tagName) {
                    before.append.apply(before, Array.from(list.children));
                    list.remove();
                    list = before;
                }
                var after = list.nextElementSibling;
                // a list that starts at another number keeps it
                if (after && after.tagName === list.tagName && (after.start || 1) === 1) {
                    list.append.apply(list, Array.from(after.children));
                    after.remove();
                }
            }

            //! WebKit's own block commands put lines in another order when the selection crosses a list, so this moves them itself
            function setBlocks(tag) {
                var host = bodyHost();
                var edges = readEdges();
                wrapLoose(host, 'p');
                putEdges(edges);
                var range = contentRange();
                var lines = range ? selectedLines(range) : [];
                if (!lines.length) {
                    lines = [document.createElement('p')];
                    host.appendChild(lines[0]);
                    edges = [{ node: lines[0], offset: 0 }, { node: lines[0], offset: 0 }];
                }
                lines.forEach(function(line) {
                    var list = line.tagName === 'LI' ? line.parentElement : null;
                    if (list && list.tagName.toLowerCase() === tag) return;
                    var isList = tag === 'ul' || tag === 'ol';
                    var fresh = document.createElement(isList ? 'li' : tag);
                    line.querySelectorAll('.ingredient-bullet-icon').forEach(function(icon) { icon.remove(); });
                    fresh.append.apply(fresh, Array.from(line.childNodes));
                    if (!fresh.firstChild) fresh.appendChild(document.createElement('br'));
                    // an item that starts with "2. " stays text when it leaves its list
                    var readsAsMarkup = tag === 'p' && /^(?:-|##{1,3}|[0-9]+\.)\s+\S/.test(fresh.textContent.trim());
                    if (line.hasAttribute('data-plain') || readsAsMarkup) fresh.dataset.plain = '';
                    edges.forEach(function(edge) { if (edge.node === line) edge.node = fresh; });
                    var block = fresh;
                    if (isList) {
                        block = document.createElement(tag);
                        block.appendChild(fresh);
                    }
                    if (list) {
                        var rest = document.createElement(list.tagName);
                        while (line.nextElementSibling) rest.appendChild(line.nextElementSibling);
                        list.after(block);
                        if (rest.firstChild) block.after(rest);
                        line.remove();
                        if (!list.querySelector('li')) list.remove();
                    } else {
                        line.replaceWith(block);
                    }
                    if (isList) joinLists(block);
                });
                putEdges(edges);
                lastInput = { isDelete: false, hitsChip: false };
                tidyText();
                refreshChips();
            }

            window.claudiaReportFormat = function() {
                var state = formatState();
                var key = JSON.stringify(state);
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.formatState;
                if (handler && key !== lastState) {
                    handler.postMessage(state);
                }
                lastState = key;
                return state;
            };

            window.claudiaFormat = function(format, isAway) {
                var isHeld = !!isAway && !!held && held.range.startContainer.isConnected && held.range.endContainer.isConnected;
                var range = isHeld ? held.range : contentRange() || savedRange;
                var scrollTop = document.body.scrollTop;
                if (range && range.startContainer.isConnected) {
                    range = range.cloneRange();
                    var host = enclosing(range.startContainer, '.recipe-body, h1');
                    if (host) host.focus({ preventScroll: true });
                    var current = contentRange();
                    // putting the same caret back would drop a format chosen for the next typed letter
                    if (!current || current.compareBoundaryPoints(Range.START_TO_START, range) !== 0
                        || current.compareBoundaryPoints(Range.END_TO_END, range) !== 0) {
                        window.getSelection().removeAllRanges();
                        window.getSelection().addRange(range);
                    }
                }

                var state = formatState();
                if (!state.canFormat) {
                    return state;
                }
                function is(name) { return state.active.indexOf(name) >= 0; }
                if (isHeld && state.canStyle && range.collapsed) {
                    // a style chosen at the caret waits for the next letter, and goes when the keyboard does
                    document.execCommand('styleWithCSS', false, false);
                    Object.keys(STYLES).forEach(function(style) {
                        if (is(style) !== (held.active.indexOf(style) >= 0)) document.execCommand(STYLES[style]);
                    });
                    state = formatState();
                }
                var block = { heading: 'h2', bulletList: 'ul', numberedList: 'ol' }[format];
                if (block) {
                    setBlocks(is(format) ? 'p' : block);
                } else if (state.canStyle) {
                    //! WebKit leaves part of a style behind around a chip, so the chips come off first and are found again
                    if (!contentRange().collapsed) {
                        selectedLines(contentRange()).forEach(function(line) {
                            line.claudiaChipText = null;
                            keepLetters(line, function() { removeChips(line); });
                        });
                    }
                    document.execCommand('styleWithCSS', false, false);
                    document.execCommand(STYLES[format]);
                    if (!contentRange().collapsed) selectedLines(contentRange()).forEach(joinStyles);
                }
                document.body.scrollTop = scrollTop;
                postMarkdownChange();
                return keepSelected();
            };

            function keepSelected() {
                var range = contentRange();
                var state = window.claudiaReportFormat();
                if (range) {
                    savedRange = range.cloneRange();
                    savedActive = state.active;
                }
                return state;
            }

            document.addEventListener('selectionchange', function() { keepSelected(); });

            //! WebKit drops the selection of a page that loses the keyboard, and puts a caret at the start when it returns
            window.addEventListener('blur', function() {
                held = savedRange ? { range: savedRange.cloneRange(), active: savedActive } : null;
            });
        """#

    //* runs inside the edit script: the title and the text under it are separate editable blocks, and typed chips
    private static let paperScript = #"""
        var root = document.getElementById('claudia-content');
            var BREAK = '￼';
            var CHIP_SKIPS = 'button, figure, svg, ul, ol, p, div, .scene, .macro-chart';
            var LINES = 'li, p, div, h1, h2, h3, h4, .framework-label';
            var chipRequest = 0;
            // whether the last edit was a deletion, and whether it took a letter from a chip
            var lastInput = { isDelete: false, hitsChip: false };

            function titleElement() { return root.querySelector(':scope > h1'); }
            function bodyHost() { return root.querySelector(':scope > .recipe-body'); }
            function isInteractive() { return document.body.dataset.interactive === 'true'; }

            //* puts everything under the label and the title in one editable block, so neither can be typed into the other
            window.claudiaArrange = function() {
                var host = bodyHost();
                if (!host) {
                    host = document.createElement('div');
                    host.className = 'recipe-body';
                    var nodes = Array.from(root.childNodes);
                    var lead = 0;
                    var hasTitle = false;
                    for (; lead < nodes.length; lead++) {
                        var node = nodes[lead];
                        if (node.nodeType === Node.TEXT_NODE && !node.data.trim()) continue;
                        if (hasTitle || node.nodeType !== Node.ELEMENT_NODE || !node.matches('h1, .framework-label')) break;
                        hasTitle = node.tagName === 'H1';
                    }
                    nodes.slice(lead).forEach(function(node) { host.appendChild(node); });
                    root.appendChild(host);
                }
                host.setAttribute('contenteditable', isInteractive() ? 'true' : 'false');
                var title = titleElement();
                if (title) {
                    // plain text keeps bold, lists and pasted markup out of the title
                    title.setAttribute('contenteditable', isInteractive() ? 'plaintext-only' : 'false');
                    title.dataset.title = title.textContent.trim();
                }
                host.querySelectorAll('h1, .framework-label').forEach(function(element) { element.claudiaIsTitle = true; });
                document.execCommand('defaultParagraphSeparator', false, 'p');
                chipBlocks().forEach(function(block) { block.claudiaChipText = readBlock(block).text; });
            };

            function keepTitle() {
                var title = titleElement();
                if (!title) return;
                if (!title.textContent.trim()) {
                    // an emptied title shows its last text as a placeholder, which a stray br would hide
                    if (title.firstChild) title.textContent = '';
                } else if (title.firstElementChild || /[\n\r]/.test(title.textContent)) {
                    // WebKit can still be part way through the insert, so the lines are joined once it is done
                    window.setTimeout(joinTitleLines, 0);
                }
            }

            // a pasted line break would split the title over two lines
            function joinTitleLines() {
                var title = titleElement();
                if (title && (title.firstElementChild || /[\n\r]/.test(title.textContent))) {
                    var selection = window.getSelection();
                    var typed = null;
                    if (selection.rangeCount && title.contains(selection.focusNode)) {
                        var lead = document.createRange();
                        lead.selectNodeContents(title);
                        lead.setEnd(selection.focusNode, selection.focusOffset);
                        var copy = document.createElement('div');
                        copy.appendChild(lead.cloneContents());
                        copy.querySelectorAll('br').forEach(function(line) { line.replaceWith(' '); });
                        typed = copy.textContent.replace(/\s+/g, ' ').length;
                    }
                    title.textContent = title.innerText.replace(/\s+/g, ' ');
                    if (typed !== null && title.firstChild) {
                        selection.collapse(title.firstChild, Math.min(typed, title.firstChild.length));
                    }
                }
            }

            // the text an emptied title goes back to is the one it had when the last run of deletions began
            function rememberTitle() {
                var title = titleElement();
                var text = title ? title.textContent.replace(/\s+/g, ' ').trim() : '';
                if (text) title.dataset.title = text;
                return text;
            }

            //* when the caret leaves the title, an emptied one gets its last text back and a typed one becomes that text
            function settleTitle(event) {
                var title = titleElement();
                if (!title || event.target !== title || title.dataset.title === undefined) return;
                if (!rememberTitle()) title.textContent = title.dataset.title;
            }

            //* an undo on an emptied title puts its text back, a change that never became a step
            window.claudiaRestoreTitle = function() {
                var title = titleElement();
                if (!title || document.activeElement !== title || title.textContent.trim() || !title.dataset.title) return false;
                title.textContent = title.dataset.title;
                placeCaretAtEdge(title, true);
                return true;
            };

            function keepSelection(change) {
                var edges = readEdges();
                change();
                var selection = window.getSelection();
                var isKept = edges.length && selection.anchorNode === edges[0].node && selection.anchorOffset === edges[0].offset
                    && selection.focusNode === edges[1].node && selection.focusOffset === edges[1].offset;
                // putting the same caret back would drop a format chosen for the next typed letter
                if (!isKept) putEdges(edges);
            }

            function isDrawn(element) {
                return !!element.closest('[contenteditable="false"], figure[data-recipe], .scene, .macro-chart, .macro-anchor');
            }

            function unwrap(element) { element.replaceWith.apply(element, Array.from(element.childNodes)); }

            // every line is a paragraph, a heading or a list item, with no other block around it or in it
            function isMisplaced(block) {
                if (!BLOCK.test(block.tagName) || block.claudiaIsTitle || isDrawn(block)) return false;
                var parent = block.parentElement;
                if (block.tagName === 'LI') return !parent.matches('.recipe-body > :is(ul, ol)');
                if (block.matches('ul, ol') && hasLooseText(block)) return true;
                return !parent.matches('.recipe-body') || !block.matches('p:not(.framework-label), div, h2, h3, ul, ol, hr');
            }

            function hasLooseText(parent) {
                return Array.from(parent.childNodes).some(function(node) {
                    return node.textContent.trim() && !BLOCK.test(node.tagName) && !(node.matches && node.matches(DRAWN));
                });
            }

            function rename(element, tag) {
                var fresh = document.createElement(tag);
                fresh.append.apply(fresh, Array.from(element.childNodes));
                element.replaceWith(fresh);
                return fresh;
            }

            function holdsBlocks(element) { return Array.from(element.children).some(function(child) { return BLOCK.test(child.tagName); }); }

            // pasted blocks become the lines they save as
            function flattenBlocks(host) {
                function blocks(selector) {
                    return Array.from(host.querySelectorAll(selector)).filter(function(element) { return !element.claudiaIsTitle && !isDrawn(element); });
                }
                blocks('*').forEach(function(block) {
                    // a style around a block can't be cut in two, so line breaks stand in for the block
                    if (!BLOCK.test(block.tagName) || BLOCK.test(block.parentElement.tagName)) return;
                    if (block.previousSibling) block.before(document.createElement('br'));
                    if (block.nextSibling) block.after(document.createElement('br'));
                    unwrap(block);
                });
                blocks('ul, ol').forEach(function(list) { wrapLoose(list, 'li'); });
                blocks('ul > *, ol > *').forEach(function(child) {
                    if (child.matches('ul, ol')) unwrap(child); else if (child.tagName !== 'LI') rename(child, 'li');
                });
                blocks('li').forEach(function split(item) {
                    if (!holdsBlocks(item)) return;
                    wrapLoose(item, 'p');
                    Array.from(item.children).forEach(function(block) {
                        // a block can hold more blocks, so each new item is split too
                        var items = block.matches('ul, ol') ? Array.from(block.children) : [rename(block, 'li')];
                        item.before.apply(item, items);
                        items.forEach(split);
                    });
                    item.remove();
                });
                blocks('p, div, h1, h2, h3, h4, h5, h6, blockquote, pre, figure, table, tbody, thead, tr, td, th, section, article').forEach(function(block) {
                    if (holdsBlocks(block)) {
                        wrapLoose(block, /^H[1-3]$/.test(block.tagName) ? block.tagName : 'p');
                        unwrap(block);
                    } else if (!block.matches('p:not(.framework-label), div, h2, h3')) {
                        rename(block, 'p');
                    }
                });
            }

            //* clears what WebKit leaves in the text: pasted blocks, a chip that a style or a heading cut into, and a deleted chip's look
            function tidyText() {
                var host = bodyHost();
                if (!host || !isInteractive()) return;
                var stale = Array.from(host.querySelectorAll('h1, font, span[style]:not(.rich-chip)')).filter(function(element) {
                    return !element.claudiaIsTitle && !isDrawn(element);
                });
                var chips = Array.from(host.querySelectorAll('.rich-chip')).filter(function(chip) {
                    return !chip.textContent || !isWhole(chip) || chip.closest('h1, h2, h3, h4, h5, h6');
                });
                var hasBlocks = Array.from(host.querySelectorAll('*')).some(isMisplaced);
                // the first letters on an empty page have no line of their own, and only a line has chips
                var hasLoose = hasLooseText(host);
                if (!stale.length && !chips.length && !hasBlocks && !hasLoose) return;
                keepSelection(function() {
                    chips.forEach(function(chip) {
                        var block = chip.closest('li, p, div');
                        // the text is the same, so the line is marked to have its chips found again
                        if (block) block.claudiaChipText = null;
                        unwrap(chip);
                    });
                    stale.forEach(function(element) {
                        if (element.tagName === 'H1') {
                            var heading = document.createElement('h2');
                            heading.append.apply(heading, Array.from(element.childNodes));
                            element.replaceWith(heading);
                            return;
                        }
                        if (element.tagName === 'SPAN') {
                            // only the styles that save as bold, italic or struck text stay
                            Array.from(element.style).forEach(function(name) {
                                if (!/^(font-weight|font-style|text-decoration-line)$/.test(name)) element.style.removeProperty(name);
                            });
                            // 500 is a chip's weight and 600 a heading's, which text joined onto another line brings along
                            if (element.style.fontWeight === '600' && !lastInput.isTyping) element.style.fontWeight = 'bold';
                            if (/^[56]00$/.test(element.style.fontWeight)) element.style.removeProperty('font-weight');
                            if (element.getAttribute('style')) return;
                        }
                        unwrap(element);
                    });
                    if (hasBlocks) flattenBlocks(host);
                    if (hasLoose) wrapLoose(host, 'p');
                });
            }

            function placeCaret(host, range) {
                host.focus({ preventScroll: true });
                var selection = window.getSelection();
                selection.removeAllRanges();
                selection.addRange(range);
            }

            // the caret goes into the first or last text, where it has a line to stand on
            function placeCaretAtEdge(host, isEnd) {
                var walker = document.createTreeWalker(host, NodeFilter.SHOW_TEXT);
                var node = null;
                var next;
                while ((next = walker.nextNode())) {
                    if (!next.data.trim() || next.parentElement.closest('[contenteditable="false"]')) continue;
                    node = next;
                    if (!isEnd) break;
                }
                var range = document.createRange();
                if (node) {
                    range.setStart(node, isEnd ? node.length : 0);
                } else {
                    range.selectNodeContents(host);
                    range.collapse(!isEnd);
                }
                placeCaret(host, range);
            }

            function caretBox() {
                var selection = window.getSelection();
                var box = selection.getRangeAt(0).getClientRects()[0];
                if (box && box.height) return box;
                // a caret between blocks has no box of its own, so the block beside it stands in
                var node = selection.focusNode;
                if (node.nodeType === Node.ELEMENT_NODE) {
                    node = node.childNodes[Math.min(selection.focusOffset, node.childNodes.length - 1)] || node;
                }
                var probe = document.createRange();
                probe.selectNodeContents(node);
                box = probe.getClientRects()[0];
                return box && box.height ? box : null;
            }

            function isOnEdgeLine(host, isFirst) {
                var selection = window.getSelection();
                if (!selection.isCollapsed || !selection.rangeCount) return false;
                var caret = caretBox();
                if (!caret) return !host.textContent.trim();
                var box = host.getBoundingClientRect();
                return isFirst ? caret.top - box.top < caret.height : box.bottom - caret.bottom < caret.height;
            }

            root.addEventListener('keydown', function(event) {
                var title = titleElement();
                var host = bodyHost();
                if (!title || !host || !isInteractive() || event.isComposing) return;
                var isReturn = event.key === 'Enter' && document.activeElement === title && !event.metaKey && !event.ctrlKey;
                if (!isReturn && (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey)) return;
                if (document.activeElement === title) {
                    // Return never breaks the title's one line, with Shift or without
                    if (isReturn || (event.key === 'ArrowDown' && isOnEdgeLine(title, false))) {
                        event.preventDefault();
                        placeCaretAtEdge(host, false);
                    }
                } else if (document.activeElement === host && event.key === 'ArrowUp' && isOnEdgeLine(host, true)) {
                    event.preventDefault();
                    placeCaretAtEdge(title, true);
                }
            });

            // the keyboard leaving the paper sends blur alone, which doesn't bubble
            root.addEventListener('focusout', settleTitle);
            root.addEventListener('blur', settleTitle, true);

            // a click on the page's margin lands on the nearest text, as it would if the whole page were editable
            document.addEventListener('mousedown', function(event) {
                var host = bodyHost();
                if (!host || !isInteractive() || event.button !== 0) return;
                if (event.target !== document.body && event.target !== document.documentElement && event.target !== root) return;
                event.preventDefault();
                var box = root.getBoundingClientRect();
                var range = document.caretRangeFromPoint(
                    Math.min(Math.max(event.clientX, box.left + 1), box.right - 1),
                    Math.min(Math.max(event.clientY, box.top + 1), box.bottom - 1)
                );
                var target = range && enclosing(range.startContainer, '.recipe-body, h1');
                if (target && target.getAttribute('contenteditable') !== 'false') {
                    placeCaret(target, range);
                } else {
                    placeCaretAtEdge(host, true);
                }
            });

            // MARK: the caret across a swap

            //* the page's text as it saves: one line per block or br, with runs of spaces and non-breaking spaces as one space
            //* caret is where the given place falls in that text, with the end of a line and the start of the next kept apart
            function readPage(caretNode, caretOffset) {
                var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
                var text = '';
                // the text node and the offset in it that each letter came from, with null for a line break
                var nodes = [];
                var offsets = [];
                var line = null;
                var isBroken = false;
                var caret = null;
                // a caret between elements sits before the child it points at, or at the end of its element
                var isElementCaret = !!caretNode && caretNode.nodeType === Node.ELEMENT_NODE;
                var caretChild = isElementCaret ? caretNode.childNodes[caretOffset] || null : null;
                var isInside = caretNode === root;
                var isWaiting = false;
                var node;
                function trim() {
                    while (text.slice(-1) === ' ') {
                        text = text.slice(0, -1);
                        nodes.pop();
                        offsets.pop();
                    }
                    if (caret !== null && caret > text.length) caret = text.length;
                }
                while ((node = walker.nextNode())) {
                    if (isElementCaret && caret === null && !isWaiting) {
                        // before a child the caret is on that child's line, and at an element's end it stays on the last one
                        if (caretChild) {
                            isWaiting = node === caretChild;
                        } else if (caretNode.contains(node)) {
                            isInside = true;
                        } else if (isInside) {
                            caret = text.length;
                        }
                    }
                    if (node.nodeType === Node.ELEMENT_NODE) {
                        if (node.tagName === 'BR') isBroken = true;
                        continue;
                    }
                    if (!node.data.trim() && node.parentElement.matches('#claudia-content, .recipe-body, ul, ol')) continue;
                    var next = node.parentElement.closest(LINES);
                    if (text && (next !== line || isBroken)) {
                        trim();
                        text += '\n';
                        nodes.push(null);
                        offsets.push(0);
                    }
                    line = next;
                    isBroken = false;
                    for (var index = 0; index <= node.length; index++) {
                        if ((node === caretNode && index === caretOffset) || isWaiting) {
                            caret = text.length;
                            isWaiting = false;
                        }
                        if (index === node.length) break;
                        var letter = /\s/.test(node.data[index]) ? ' ' : node.data[index];
                        if (letter === ' ' && (!text || /[ \n]/.test(text.slice(-1)))) continue;
                        text += letter;
                        nodes.push(node);
                        offsets.push(index);
                    }
                }
                trim();
                if (caretNode && caret === null) caret = text.length;
                return { text: text, nodes: nodes, offsets: offsets, caret: caret };
            }

            //* the page's text and where the caret is in it, or null when the page has no focus
            window.claudiaReadCaret = function() {
                var active = document.activeElement;
                if (!active || active === document.body || !root.contains(active)) return null;
                var selection = window.getSelection();
                var hasCaret = selection.rangeCount && root.contains(selection.focusNode);
                var page = hasCaret ? readPage(selection.focusNode, selection.focusOffset) : readPage(null, 0);
                // a caret on a line with no text reads as the start of the next line, which it is not on
                var block = hasCaret ? enclosing(selection.focusNode, LINES) : null;
                var isOnEmptyLine = !!block && !block.textContent.trim();
                return { text: page.text, offset: page.caret, kinds: lineKinds(page), isOnEmptyLine: isOnEmptyLine };
            };

            // the tag of each line's block, which tells a list item from a heading after the page has gone
            function lineKinds(page) {
                var kinds = [];
                var start = 0;
                page.text.split('\n').forEach(function(line) {
                    var block = line && page.nodes[start] ? enclosing(page.nodes[start], LINES) : null;
                    kinds.push(block ? block.tagName : '');
                    start += line.length + 1;
                });
                return kinds;
            }

            function lineAt(text, offset) { return text.slice(0, offset).split('\n').length - 1; }

            //* a whole line put in or taken out can read as ending part way into the next line, so the caret goes before that line's own break
            function lineEnd(page, before, start, end, oldEnd) {
                var text = page.text;
                var old = before.text;
                var added = text.slice(start, end);
                var removed = old.slice(start, oldEnd);
                var size = (added || removed).length;
                if (added.length + removed.length < 2) return end;
                var slide = -1;
                if (added && removed) {
                    if (added.slice(-1) === '\n' && removed.slice(-1) === '\n') slide = 0;
                } else {
                    // the same change can sit further left when the letters before it repeat the ones at its end
                    var whole = added ? text : old;
                    for (var back = 0; back <= start; back++) {
                        if (whole[start - back + size - 1] === '\n') {
                            slide = back;
                            break;
                        }
                        if (back === start || whole[start - back - 1] !== whole[start - back - 1 + size]) break;
                    }
                }
                if (slide < 0) return end;
                var next = end - slide;
                if (text[next - 1] !== '\n') return next;
                // a caret that sat at the start of the next line stays there
                if (!before.isOnEmptyLine && before.offset === (added ? start : oldEnd) - slide) return next;
                if (!added) {
                    // a line taken from the top of a list or a run of paragraphs leaves the caret on the line after it
                    var kinds = lineKinds(page);
                    var gone = before.kinds[lineAt(old, start - slide)];
                    var line = lineAt(text, next - 1);
                    if (gone !== kinds[line] && gone === kinds[line + 1]) return next;
                    // the line above a line that went can be the title or the label, which the caret stays out of
                    var above = page.nodes[next - 2];
                    if (above && !enclosing(above, '.recipe-body')) return next;
                }
                return next - 1;
            }

            //* puts the caret back after a swap, at the end of what changed when the text is different
            window.claudiaRestoreCaret = function(before) {
                var host = bodyHost();
                if (!before || !host || !isInteractive()) return;
                var page = readPage(null, 0);
                var text = page.text;
                var offset = before.offset;
                if (text !== before.text) {
                    var limit = Math.min(text.length, before.text.length);
                    var prefix = 0;
                    while (prefix < limit && text[prefix] === before.text[prefix]) prefix++;
                    var suffix = 0;
                    while (suffix < limit - prefix
                        && text[text.length - 1 - suffix] === before.text[before.text.length - 1 - suffix]) suffix++;
                    offset = text.length - suffix;
                    offset = lineEnd(page, before, prefix, offset, before.text.length - suffix);
                }
                var range = null;
                if (offset !== null && text.length) {
                    offset = Math.min(offset, text.length);
                    // after the letter before the caret, or before the first letter of a line
                    var isAfter = offset > 0 && page.nodes[offset - 1];
                    var index = isAfter ? offset - 1 : Math.min(offset, text.length - 1);
                    var node = page.nodes[index];
                    var editable = node && enclosing(node, '.recipe-body, h1');
                    if (editable && editable.getAttribute('contenteditable') !== 'false') {
                        range = document.createRange();
                        range.setStart(node, page.offsets[index] + (isAfter ? 1 : 0));
                        host = editable;
                    }
                }
                if (!range) {
                    placeCaretAtEdge(host, false);
                    return;
                }
                placeCaret(host, range);
                var box = range.getClientRects()[0] || range.startContainer.parentElement.getBoundingClientRect();
                if (box.top < 0 || box.bottom > window.innerHeight) {
                    document.body.scrollTop += box.top - window.innerHeight / 2;
                }
            };

            // MARK: chips

            function chipBlocks() {
                var host = bodyHost();
                return !host ? [] : Array.from(host.querySelectorAll('li, p, div')).filter(function(block) {
                    return !block.closest('figure, .scene, .macro-chart, .macro-anchor, [data-diff], [data-change-id]');
                });
            }

            //* a style turned on for letters still to come, which a save leaves out, so a chip can run past it
            function isSpaceOnly(element) {
                return element.matches('b, strong, i, em, s, strike, del, span[style]:not(.rich-chip)') && !element.textContent.trim();
            }

            function isWhole(chip) { return Array.from(chip.children).every(isSpaceOnly); }

            //* the block's text as the chip finder reads it, each text node's place in it, and the runs a chip can't leave
            function readBlock(block) {
                var text = '';
                var parts = [];
                var runs = [];
                var run = null;
                (function add(node) {
                    node.childNodes.forEach(function(child) {
                        if (child.nodeType === Node.TEXT_NODE) {
                            if (!child.length) return;
                            if (!run) {
                                run = { start: text.length, end: text.length };
                                runs.push(run);
                            }
                            parts.push({ node: child, start: text.length });
                            text += child.data;
                            run.end = text.length;
                        } else if (child.nodeType === Node.ELEMENT_NODE) {
                            // a chip is drawn over one run of text, so it doesn't end the run
                            var goesOn = child.matches('.rich-chip') ? isWhole(child) : isSpaceOnly(child);
                            if (!goesOn) run = null;
                            if (child.tagName === 'BR' || child.matches(CHIP_SKIPS)) {
                                text += BREAK;
                            } else {
                                add(child);
                            }
                            if (!goesOn) run = null;
                        }
                    });
                })(block);
                return { text: text, parts: parts, runs: runs };
            }

            function textOffset(block, parts, length, node, offset) {
                if (!node || !block.contains(node)) return null;
                var caret = document.createRange();
                caret.setStart(node, offset);
                for (var index = 0; index < parts.length; index++) {
                    if (parts[index].node === node) return parts[index].start + offset;
                    if (caret.comparePoint(parts[index].node, 0) >= 0) return parts[index].start;
                }
                return length;
            }

            //* keeps the selection on the same letters while the elements around them change
            function keepLetters(block, change) {
                var read = readBlock(block);
                var selection = window.getSelection();
                var edges = [[selection.anchorNode, selection.anchorOffset], [selection.focusNode, selection.focusOffset]].map(function(edge) {
                    return { node: edge[0], offset: edge[1], text: textOffset(block, read.parts, read.text.length, edge[0], edge[1]) };
                });
                change();
                if (edges.every(function(edge) { return edge.text === null; })) return;
                var parts = readBlock(block).parts;
                edges.forEach(function(edge) {
                    var place = edge.text === null ? null : parts.find(function(part) {
                        return part.start <= edge.text && edge.text <= part.start + part.node.length;
                    });
                    if (place) {
                        edge.node = place.node;
                        edge.offset = edge.text - place.start;
                    }
                });
                putEdges(edges);
            }

            function removeChips(block) {
                block.querySelectorAll('.rich-chip').forEach(unwrap);
                block.normalize();
            }

            function setChips(block, chips, input) {
                var read = readBlock(block);
                var selection = window.getSelection();
                var caret = selection.isCollapsed ? textOffset(block, read.parts, read.text.length, selection.focusNode, selection.focusOffset) : null;
                var starts = [];
                // the chip a letter was deleted from, where what is left can read as a shorter one
                var hit = null;
                var drawn = Array.from(block.querySelectorAll('.rich-chip')).map(function(element) {
                    var part = read.parts.find(function(part) { return element.contains(part.node); });
                    if (part) starts.push(part.start);
                    if (part && caret !== null && part.start <= caret && caret <= part.start + element.textContent.length) {
                        hit = { start: part.start, end: part.start + element.textContent.length };
                    }
                    return element.dataset.chipKind + ':' + (part ? part.start + ':' + (part.start + element.textContent.length) : '');
                });
                var wanted = chips.filter(function(chip) {
                    // a deletion takes the chip off the text it shortens, and never draws a new one under the caret
                    var isAtCaret = caret !== null && chip.start <= caret && caret <= chip.end;
                    if (input.isDelete && isAtCaret && (input.hitsChip || starts.indexOf(chip.start) < 0)) return false;
                    if (input.hitsChip && hit && chip.start < hit.end && hit.start < chip.end) return false;
                    return read.runs.some(function(run) { return run.start <= chip.start && chip.end <= run.end; });
                });
                block.claudiaChipText = read.text;
                if (drawn.join() === wanted.map(function(chip) { return chip.kind + ':' + chip.start + ':' + chip.end; }).join()) return;

                keepLetters(block, function() {
                    removeChips(block);
                    var parts = readBlock(block).parts;
                    // from the last chip to the first, so a split never moves text that is still to be wrapped
                    wanted.slice().reverse().forEach(function(chip) {
                        function partAt(letter) {
                            return parts.find(function(part) { return part.start <= letter && letter < part.start + part.node.length; });
                        }
                        var first = partAt(chip.start);
                        var last = partAt(chip.end - 1);
                        if (!first || !last || first.node.parentNode !== last.node.parentNode) return;
                        var range = document.createRange();
                        range.setStart(first.node, chip.start - first.start);
                        range.setEnd(last.node, chip.end - last.start);
                        var element = document.createElement('span');
                        element.className = 'rich-chip rich-chip--' + chip.kind;
                        element.dataset.chipKind = chip.kind;
                        range.surroundContents(element);
                    });
                });
            }

            //* asks the app which typed text is a time, a temperature or an amount, so typing and drawing agree
            function refreshChips() {
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.detectChips;
                if (!handler || !canPost()) return;
                var blocks = [];
                var texts = [];
                chipBlocks().forEach(function(block) {
                    var text = readBlock(block).text;
                    if (block.claudiaChipText === text) return;
                    blocks.push(block);
                    texts.push(text);
                });
                if (!blocks.length) return;
                var request = ++chipRequest;
                var input = lastInput;
                handler.postMessage({ texts: texts, page: document.body.innerText }).then(function(found) {
                    // a later request covers every block this one would have changed
                    if (request !== chipRequest || !canPost()) return;
                    blocks.forEach(function(block, index) {
                        if (block.isConnected && readBlock(block).text === texts[index]) setChips(block, found[index] || [], input);
                    });
                    window.claudiaReportFormat();
                }, function() {});
            }

            //* true when a deletion takes text from a chip, which then goes back to plain text
            function deleteHitsChip(isForward) {
                var selection = window.getSelection();
                if (!selection.rangeCount) return false;
                if (selection.isCollapsed) return !!chipBeside(!isForward);
                var range = selection.getRangeAt(0);
                return Array.from(root.querySelectorAll('.rich-chip')).some(function(chip) { return range.intersectsNode(chip); });
            }

            function chipBeside(isBackward) {
                var selection = window.getSelection();
                var node = selection.focusNode;
                var offset = selection.focusOffset;
                var inside = enclosing(node, '.rich-chip');
                if (inside) {
                    var range = document.createRange();
                    range.selectNodeContents(inside);
                    if (isBackward) range.setEnd(node, offset); else range.setStart(node, offset);
                    // at the chip's far edge the key acts on the text beside it
                    return range.toString().length ? inside : null;
                }
                var next;
                if (node.nodeType === Node.TEXT_NODE) {
                    if (isBackward ? offset > 0 : offset < node.length) return null;
                    next = isBackward ? node.previousSibling : node.nextSibling;
                } else {
                    next = node.childNodes[isBackward ? offset - 1 : offset];
                }
                while (next && next.nodeType === Node.TEXT_NODE && !next.length) {
                    next = isBackward ? next.previousSibling : next.nextSibling;
                }
                return next && next.nodeType === Node.ELEMENT_NODE && next.matches('.rich-chip') ? next : null;
            }

            window.claudiaArrange();
        """#

    private static func stylesheet(framework: RecipeFramework, includesDiffStyles: Bool = false) -> String {
        var rules = """
        :root {
            color-scheme: light dark;
            --accent: \(framework.htmlAccentHex);
            --fill: \(framework.htmlFillHex);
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
            color: #263e32;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
        }
        body {
            box-sizing: border-box;
            height: 100%;
            overflow-x: hidden;
            overflow-y: auto;
            overflow-wrap: anywhere;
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
            cursor: default;
            -webkit-user-select: none;
            user-select: none;
        }
        .framework-label:not(:empty) { width: fit-content; cursor: pointer; }
        .framework-label:not(:empty)::after {
            content: "";
            display: inline-block;
            width: .3em;
            height: .3em;
            margin: 0 0 .2em .5em;
            border: solid currentColor;
            border-width: 0 1.5px 1.5px 0;
            transform: rotate(45deg);
            opacity: .55;
            transition: opacity .14s ease-out;
        }
        .framework-label:hover::after { opacity: 1; }
        /* the same size as InteractionScale in the app */
        :is(.rich-chip, .ingredient-bullet-icon, .diff-action, .framework-label:not(:empty), .scene button) {
            transition: scale .34s cubic-bezier(.3, 1.9, .5, 1), background-color .14s ease-out, opacity .14s ease-out;
        }
        :is(.rich-chip, .ingredient-bullet-icon, .diff-action:enabled, .framework-label:not(:empty), .scene button):active {
            scale: .96;
            transition: scale .09s ease-out, background-color .09s ease-out, opacity .09s ease-out;
        }
        @media (prefers-reduced-motion: reduce) {
            :is(.rich-chip, .ingredient-bullet-icon, .diff-action, .framework-label, .scene button) { scale: none !important; transition: none; }
            .framework-label::after { transition: none !important; }
        }
        h1.recipe-title {
            margin: 0 0 8px;
            /* a saved recipe names the color it was written in */
            color: var(--accent) !important;
            font-size: min(1.5rem, 1rem + 12px);
            font-weight: 680;
            line-height: 1.15;
        }
        h1, h2, h3 {
            margin: 0;
        }
        h2 {
            margin-top: 12px;
            margin-bottom: 6px;
            font-size: 1.3rem;
            font-weight: 650;
            line-height: 1.2;
        }
        h3 {
            margin-top: 10px;
            margin-bottom: 4px;
            font-size: 1.02rem;
            font-weight: 600;
        }
        p {
            margin: 0 0 8px;
            color: #54604d;
        }
        ul, ol {
            --bullet: max(16px, 1.1rem);
            margin: 0 0 8px;
            padding-left: var(--bullet);
        }
        li {
            --hang: 0px;
            margin-bottom: 4px;
            padding-left: var(--hang);
        }
        ol {
            --tile: max(18px, 1.2rem);
            padding-left: calc(var(--tile) + 8px);
            list-style: none;
        }
        ol > li {
            margin-bottom: 6px;
        }
        ol > li::before, ol > li > .diff-marker:not(:empty) {
            box-sizing: border-box;
            min-width: var(--tile);
            height: var(--tile);
            margin-top: 1px;
            border-radius: 3px 8px 3px 8px;
            background: var(--fill);
            color: #263e32;
            font: 600 .8rem/var(--tile) -apple-system, sans-serif;
            white-space: nowrap;
            font-variant-numeric: tabular-nums;
            text-align: center;
            -webkit-print-color-adjust: exact;
        }
        ol > li::before {
            content: counter(list-item);
            /* a positioned tile gets a layer of its own, which WebKit can paint later than the step while a recipe streams in */
            float: left;
            width: var(--tile);
            margin: 1px 8px 0 calc(-8px - var(--tile));
        }
        li:last-child {
            margin-bottom: 0;
        }
        """

        if includesDiffStyles {
            rules += """

        .diff-list {
            display: flow-root;
            list-style: none;
            padding-left: 0;
        }
        .diff-list > li {
            position: relative;
            padding-left: calc(var(--bullet) + var(--hang));
        }
        ol.diff-list > li {
            padding-left: calc(var(--tile) + 8px);
        }
        ol.diff-list > li::before {
            content: none;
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
        /* drawn at the size of a list's own bullet, since the character is smaller */
        ul > li > .diff-marker {
            top: calc(.5lh - .19em);
            left: calc(var(--bullet) - 1.08em);
            width: .38em;
            height: .38em;
            padding: 0;
            overflow: hidden;
            border-radius: 50%;
            background: currentColor;
            text-indent: 1em;
            -webkit-print-color-adjust: exact;
        }
        ol > li > .diff-marker:not(:empty) {
            left: 0;
            width: auto;
            padding: 0 3px;
        }
        [data-change-id] {
            position: relative;
            padding-right: 52px;
        }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]) {
            margin: -2px -6px 2px;
            padding: 2px 58px 2px calc(var(--bullet) + 6px + var(--hang));
            border-radius: 3px 9px 9px 9px;
        }
        .diff-list > li:is([data-diff="added"], [data-diff="removed"]):last-child {
            margin-bottom: -2px;
        }
        ul.diff-list > li:is([data-diff="added"], [data-diff="removed"]) > .diff-marker {
            top: calc(.5lh - .19em + 2px);
            left: calc(var(--bullet) - 1.08em + 6px);
        }
        ol.diff-list > li:is([data-diff="added"], [data-diff="removed"]) {
            padding-left: calc(var(--tile) + 14px);
        }
        ol.diff-list > li:is([data-diff="added"], [data-diff="removed"]) > .diff-marker {
            left: 6px;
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
            color: #245c2f;
            background: rgba(175, 197, 135, 0.42);
        }
        [data-diff="removed"], del {
            color: #8a2f22;
            background: rgba(233, 160, 149, 0.36);
        }
        [data-diff="removed"] .diff-text, del {
            text-decoration: line-through;
            text-decoration-color: currentColor;
        }
        del .rich-chip, [data-diff="removed"] .rich-chip { text-decoration: line-through; }
        :is(ins, del) .rich-chip { display: inline; color: inherit; background: none; }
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
            border-radius: 2px 8px 8px 8px;
            background: transparent;
            color: #263e32;
            cursor: pointer;
            -webkit-appearance: none;
            appearance: none;
        }
        .diff-action:hover {
            background: rgba(38, 62, 50, 0.1);
        }
        .diff-action:active {
            background: rgba(38, 62, 50, 0.18);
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
