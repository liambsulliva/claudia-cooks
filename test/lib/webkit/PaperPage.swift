import AppKit
import WebKit
@testable import ClaudiaCore

//* a letter's place on the page, where a negative offset counts back from the end of the element
struct Spot {
    var selector: String
    var offset: Int

    init(_ selector: String, _ offset: Int) {
        self.selector = selector
        self.offset = offset
    }
}

//* what a page shows, read from its elements and computed styles instead of from what it saves
struct PageText: Equatable {
    var title = ""
    var label = ""
    var hasChart = false
    //* one per visible line, as the tag, the text with b, i and s around its styled runs, and the chips
    var lines: [Line] = []

    struct Line: Equatable, CustomStringConvertible {
        var tag: String
        var text: String
        var styled: String
        var chips: [String]
        //* whether a style starts or ends inside a word, where markdown can't always keep it
        var splitsWord: Bool
        var description: String { "\(tag) \(styled)\(chips.isEmpty ? "" : " \(chips)")" }
    }

    var letters: String { lines.map(\.text).joined().filter { !$0.isWhitespace } }
}

//* the app's paper in a window that never opens, with the undo steps the app keeps for typing
final class PaperPage {
    let view: RecipePreviewWebView
    private let coordinator: MarkdownRecipePreview.Coordinator
    private let window: NSWindow
    private var undoSteps = UndoManager()
    //* the recipe as the page last saved it
    private(set) var markdown = ""

    init() {
        _ = NSApplication.shared
        coordinator = MarkdownRecipePreview.Coordinator(
            onMarkdownChange: nil, onAcceptPendingChange: nil, onDenyPendingChange: nil, onInspectIngredient: nil
        )
        view = RecipePreviewWebView(messageHandler: coordinator)
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSView(frame: view.frame)
        window.contentView!.addSubview(view)
        coordinator.webView = view
        view.navigationDelegate = coordinator
        view.onTypedMarkdown = { [weak self] in self?.coordinator.receiveTypedMarkdown($0) }
        coordinator.onMarkdownChange = { [weak self] in self?.save($0) }
    }

    func load() async {
        view.loadHTMLString(RecipeMarkdownDocument.html(markdown: "", framework: .bowls), baseURL: nil)
        for _ in 0..<1000 where !coordinator.isDocumentLoaded { try? await Task.sleep(for: .milliseconds(10)) }
        precondition(coordinator.isDocumentLoaded, "the page did not load")
        await run(Self.script)
    }

    // MARK: - The app's side

    //* draws the saved recipe again, as a switch to another recipe and back does, and keeps the undo steps
    func redraw() async { await draw(markdown) }

    //* opens a recipe, with no steps to undo
    func open(_ markdown: String) async {
        undoSteps = UndoManager()
        undoSteps.groupsByEvent = false
        view.recipeEditUndoManager = undoSteps
        self.markdown = markdown
        // a page with no focus takes no caret from the recipe before it
        await run("if (document.activeElement) document.activeElement.blur(); window.getSelection().removeAllRanges();")
        await draw(markdown)
    }

    private func draw(_ markdown: String) async {
        let isDrawn = (try? await view.evaluateJavaScript(drawing(markdown))) as? Bool
        precondition(isDrawn == true, "the page did not take the new body")
    }

    private func drawing(_ markdown: String) -> String {
        RecipeMarkdownDocument.updateBodyJavaScript(
            bodyHTML: RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: .bowls), isInteractive: true, scroll: .offset(0)
        )!
    }

    private func save(_ new: String) {
        guard new.trimmingCharacters(in: .whitespacesAndNewlines) != markdown.trimmingCharacters(in: .whitespacesAndNewlines) else {
            markdown = new
            return
        }
        register(restoring: markdown)
        markdown = new
    }

    private func register(restoring old: String) {
        let opensGroup = !undoSteps.isUndoing && !undoSteps.isRedoing
        if opensGroup { undoSteps.beginUndoGrouping() }
        undoSteps.registerUndo(withTarget: self) { page in
            page.register(restoring: page.markdown)
            page.markdown = old
            page.view.evaluateJavaScript(page.drawing(old), completionHandler: nil)
        }
        if opensGroup { undoSteps.endUndoGrouping() }
    }

    //* waits for the chips and the title to settle, then takes in what the page has to save
    @discardableResult
    func settle() async -> String {
        let pending: String?
        do {
            pending = try await view.callAsyncJavaScript(
            "return await window.paperTest.settle();", arguments: [:], in: nil, contentWorld: .page
        ) as? String
        } catch {
            fatalError("the page did not settle, \(error)")
        }
        if let pending { coordinator.receiveTypedMarkdown(pending) }
        return markdown
    }

    //* what the page saves without an edit, for a check that drawing and saving agree
    func resave() async -> String {
        await run("document.body.dispatchEvent(new Event('input'));")
        return await settle()
    }

    var canUndo: Bool { undoSteps.canUndo }
    var canRedo: Bool { undoSteps.canRedo }

    @discardableResult
    func undo(isRedo: Bool = false) async -> String {
        view.stepRecipeEdit(isRedo: isRedo)
        // the step's own answer comes back before this one
        await run("")
        return await settle()
    }

    // MARK: - The person's side

    func select(_ start: Spot, _ end: Spot? = nil) async {
        let end = end ?? start
        let isFound = await run("return window.paperTest.select('\(start.selector)', \(start.offset), '\(end.selector)', \(end.offset));")
        precondition(isFound as? Bool == true, "\(start) to \(end) is not on the page")
    }

    @discardableResult
    func format(_ format: RecipeTextFormat) async -> String {
        await run("window.claudiaFormat('\(format.rawValue)');")
        return await settle()
    }

    @discardableResult
    func command(_ name: String, _ value: String = "") async -> String {
        await run("document.execCommand('\(name)', false, \(Self.literal(value)));")
        return await settle()
    }

    @discardableResult
    func type(_ text: String) async -> String { await command("insertText", text) }

    //* types one letter at a time, and waits for the chips after each
    @discardableResult
    func typeLetters(_ text: String) async -> String {
        for letter in text { await type(String(letter)) }
        return markdown
    }

    @discardableResult
    func backspace() async -> String { await command("delete") }

    //* Return in the title leaves it, and anywhere else starts a new line
    @discardableResult
    func pressReturn() async -> String {
        let isTaken = await isTrue("window.paperTest.press('Enter')")
        return isTaken ? await settle() : await command("insertParagraph")
    }

    //! the Mac jobs run with no pasteboard, so this inserts what a paste would instead of pasting it
    @discardableResult
    func paste(text: String) async -> String { await command("insertText", text) }

    @discardableResult
    func paste(html: String) async -> String { await command("insertHTML", html) }

    // MARK: - Reading

    func read() async -> PageText {
        let values = await run("return window.paperTest.read();") as! [String: Any]
        return PageText(
            title: values["title"] as! String,
            label: values["label"] as! String,
            hasChart: values["hasChart"] as! Bool,
            lines: (values["lines"] as! [[String: Any]]).map { line in
                PageText.Line(
                    tag: line["tag"] as! String, text: line["text"] as! String, styled: line["styled"] as! String,
                    chips: line["chips"] as! [String], splitsWord: line["splitsWord"] as! Bool
                )
            }
        )
    }

    //* the text's elements, without the pictures of its icons
    func markup() async -> String {
        await text("document.querySelector('.recipe-body').innerHTML.replace(/<figure.*?<.figure>/gs, '').replace(/<button.*?<.button>/g, '').replace(/ data-chip-kind=\"\\w+\"/g, '')")
    }
    func strings(_ script: String) async -> [String] { await run("return \(script);") as? [String] ?? [] }
    func text(_ script: String) async -> String { await run("return String(\(script));") as? String ?? "" }
    func isTrue(_ script: String) async -> Bool { await run("return !!(\(script));") as? Bool == true }
    func errors() async -> [String] { await run("return window.paperTest.takeErrors();") as? [String] ?? [] }

    @discardableResult
    func run(_ script: String) async -> Any? {
        do {
            return try await view.evaluateJavaScript("(function() { \(script)\n return true; })()")
        } catch {
            fatalError("\(script) threw \(error)")
        }
    }

    static func literal(_ value: String) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: [value]), encoding: .utf8)! + "[0]"
    }

    private static let script = #"""
        document.body.spellcheck = false;
        var errors = [];
        window.addEventListener('error', function(event) { errors.push(String(event.message)); });
        window.addEventListener('unhandledrejection', function(event) { errors.push(String(event.reason)); });

        var root = document.getElementById('claudia-content');
        var SKIPS = 'figure, .scene, .macro-chart, .macro-anchor, .ingredient-bullet-icon, script';

        function textNodes(element) {
            var walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
            var nodes = [];
            while (walker.nextNode()) {
                var node = walker.currentNode;
                // the line breaks drawn between blocks are not letters
                if (node.length && !node.parentElement.closest(SKIPS) && !node.parentElement.matches('ul, ol, .recipe-body')) nodes.push(node);
            }
            return nodes;
        }

        // an edge between two nodes is the end of the first for a caret or an end, and the start of the second for a start
        function place(element, offset, isStart) {
            var nodes = textNodes(element);
            var length = nodes.reduce(function(sum, node) { return sum + node.length; }, 0);
            if (offset < 0) offset += length + 1;
            if (!nodes.length) return offset === 0 ? { node: element, offset: 0 } : null;
            for (var index = 0; index < nodes.length; index++) {
                var node = nodes[index];
                // never between the halves of one character
                if (/[\uDC00-\uDFFF]/.test(node.data[offset] || '')) offset -= 1;
                if (offset < node.length || (offset === node.length && (!isStart || index === nodes.length - 1))) return { node: node, offset: offset };
                offset -= node.length;
            }
            return null;
        }

        function put(start, end) {
            var element = start.node.nodeType === 1 ? start.node : start.node.parentElement;
            element.closest('[contenteditable]').focus({ preventScroll: true });
            window.getSelection().setBaseAndExtent(start.node, start.offset, end.node, end.offset);
            return true;
        }

        function formatsOf(node, line) {
            var formats = '';
            var style = getComputedStyle(node.parentElement);
            if (!/^H/.test(line.tagName) && parseInt(style.fontWeight, 10) >= 600) formats += 'b';
            if (style.fontStyle === 'italic') formats += 'i';
            for (var element = node.parentElement; element && element !== root; element = element.parentElement) {
                if (/line-through/.test(getComputedStyle(element).textDecorationLine)) { formats += 's'; break; }
            }
            return formats;
        }

        function read() {
            var title = root.querySelector(':scope > h1');
            var label = root.querySelector('.framework-label');
            var body = root.querySelector(':scope > .recipe-body');
            var lines = [];
            var line = null;
            var current = null;
            function start(element) {
                var tag = element.tagName.toLowerCase();
                if (tag === 'li') tag = element.parentElement.tagName.toLowerCase();
                current = { element: element, tag: /^(ul|ol|h1|h2|h3)$/.test(tag) ? tag : 'p', letters: [], chips: [] };
                lines.push(current);
            }
            (function walk(node) {
                if (node.nodeType === 3) {
                    if (!node.data.trim() && node.parentElement.matches('ul, ol, .recipe-body')) return;
                    var element = node.parentElement.closest('li') || node.parentElement.closest('p, div, h1, h2, h3, h4, h5, h6, blockquote, pre, td, th');
                    if (!current || current.element !== element) start(element);
                    var formats = formatsOf(node, element);
                    var chip = node.parentElement.closest('.rich-chip');
                    Array.from(node.data).forEach(function(letter) {
                        var isSpace = /\s/.test(letter);
                        var last = current.letters[current.letters.length - 1];
                        if (isSpace && (!last || last.isSpace)) return;
                        current.letters.push({ text: isSpace ? ' ' : letter, isSpace: isSpace, formats: formats });
                    });
                    if (chip && chip !== current.chip) {
                        current.chip = chip;
                        current.chips.push(chip.dataset.chipKind + ' ' + chip.textContent.replace(/\s+/g, ' '));
                    }
                    return;
                }
                if (node.nodeType !== 1 || node.matches(SKIPS)) return;
                if (node.tagName === 'BR') { current = null; return; }
                var isBlock = getComputedStyle(node).display !== 'inline' && !node.matches('.rich-chip');
                if (isBlock) current = null;
                node.childNodes.forEach(walk);
                if (isBlock) current = null;
            })(body);
            return {
                title: title ? title.textContent.replace(/\s+/g, ' ').trim() : '',
                label: label ? label.textContent : '',
                hasChart: !!root.querySelector('.macro-chart'),
                lines: lines.map(function(line) {
                    while (line.letters.length && line.letters[line.letters.length - 1].isSpace) line.letters.pop();
                    var styled = '';
                    var open = '';
                    var splitsWord = false;
                    line.letters.forEach(function(letter, index) {
                        if (!letter.isSpace && letter.formats !== open) {
                            if (index && !line.letters[index - 1].isSpace) splitsWord = true;
                            styled += '[' + letter.formats + ']';
                            open = letter.formats;
                        }
                        styled += letter.text;
                    });
                    return {
                        tag: line.tag, text: line.letters.map(function(letter) { return letter.text; }).join(''),
                        styled: styled, chips: line.chips, splitsWord: splitsWord
                    };
                }).filter(function(line) { return line.text; })
            };
        }

        function pause() { return new Promise(function(done) { window.setTimeout(done, 0); }); }

        window.paperTest = {
            read: read,
            takeErrors: function() { return errors.splice(0); },
            select: function(startSelector, startOffset, endSelector, endOffset) {
                var first = document.querySelector(startSelector);
                var last = document.querySelector(endSelector);
                var isCaret = startSelector === endSelector && startOffset === endOffset;
                var start = first && place(first, startOffset, !isCaret);
                var end = last && place(last, endOffset, false);
                return !!start && !!end && put(start, end);
            },
            //* picks by line and letter from any two numbers, so a step still means something after others are cut
            selectAt: function(line, offset, endLine, endOffset) {
                var lines = Array.from(root.querySelectorAll('.recipe-body :is(li, p, h2, h3, div)')).filter(function(element) {
                    return !element.closest(SKIPS) && !element.querySelector('li, p, div, h2, h3');
                });
                if (!lines.length) lines = [root.querySelector(':scope > .recipe-body')];
                function at(line, offset, isStart) {
                    var element = lines[line % lines.length];
                    var length = textNodes(element).reduce(function(sum, node) { return sum + node.length; }, 0);
                    return place(element, offset % (length + 1), isStart);
                }
                var isCaret = line % lines.length === endLine % lines.length && offset === endOffset;
                return put(at(line, offset, !isCaret), at(endLine, endOffset, false));
            },
            //* whether the letter a deletion takes is a chip's
            isChipNext: function(isForward) {
                var selection = window.getSelection();
                if (!selection.rangeCount || !selection.isCollapsed || selection.focusNode.nodeType !== 3) return false;
                var line = selection.focusNode.parentElement.closest('li, p, h1, h2, h3');
                if (!line) return false;
                var nodes = textNodes(line);
                var index = nodes.indexOf(selection.focusNode);
                var offset = selection.focusOffset;
                if (isForward && offset === selection.focusNode.length) { index += 1; offset = 0; }
                if (!isForward && offset === 0) { index -= 1; offset = nodes[index] ? nodes[index].length : 0; }
                if (!nodes[index]) return false;
                var between = document.createRange();
                between.setStart(isForward ? selection.focusNode : nodes[index], isForward ? selection.focusOffset : offset);
                between.setEnd(isForward ? nodes[index] : selection.focusNode, isForward ? offset : selection.focusOffset);
                return !between.cloneContents().querySelector('br') && !!nodes[index].parentElement.closest('.rich-chip');
            },
            //* the text of the caret's block, with one entry for each line a break makes in it
            caretLines: function() {
                var selection = window.getSelection();
                var node = selection.focusNode;
                var element = node && (node.nodeType === 1 ? node : node.parentElement);
                var line = element && element.closest('li, p, h1, h2, h3');
                if (!line) return [];
                var copy = line.cloneNode(true);
                copy.querySelectorAll('br').forEach(function(element) { element.replaceWith('\n'); });
                return copy.textContent.split('\n').map(function(text) { return text.replace(/\s+/g, ' ').trim(); });
            },
            press: function(key) {
                return !document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: key, bubbles: true, cancelable: true }));
            },
            //* the styles on the selected letters, with one entry when they all look alike
            selectedFormats: function(countsSpaces) {
                var range = window.getSelection().getRangeAt(0);
                var found = {};
                textNodes(root).forEach(function(node) {
                    if (!range.intersectsNode(node)) return;
                    var from = node === range.startContainer ? range.startOffset : 0;
                    var to = node === range.endContainer ? range.endOffset : node.length;
                    if (!(countsSpaces ? node.data.slice(from, to) : node.data.slice(from, to).trim())) return;
                    found[formatsOf(node, node.parentElement.closest('li, p, div, h1, h2, h3'))] = true;
                });
                return Object.keys(found);
            },
            //* the tags of the lines the selection reaches
            selectedTags: function() {
                var range = window.getSelection().getRangeAt(0);
                var tags = {};
                root.querySelectorAll('h1, h2, h3, p, li').forEach(function(element) {
                    if (range.intersectsNode(element) && !element.closest(SKIPS)) tags[element.tagName] = true;
                });
                return Object.keys(tags);
            },
            settle: async function() {
                await pause();
                var handlers = window.webkit.messageHandlers;
                await handlers.detectChips.postMessage({ texts: [], page: '' });
                await pause();
                return window.claudiaFlushPendingEdit();
            }
        };
        """#
}

//* the lines two texts don't share
func lineChanges(_ gave: String, _ expected: String) -> String {
    let (new, old) = (gave.components(separatedBy: "\n"), expected.components(separatedBy: "\n"))
    let changes = new.difference(from: old).map { change in
        switch change {
        case .insert(let offset, let line, _): "\n      gave     \(offset): \(line.debugDescription)"
        case .remove(let offset, let line, _): "\n      expected \(offset): \(line.debugDescription)"
        }
    }
    return changes.joined()
}

extension PageText {
    //* text with a marker that drawing turns into a list or a heading
    private static let marker = try! NSRegularExpression(pattern: "^(?:- |#{1,3} |[0-9]+\\. )")

    var readsAsMarkup: Bool {
        lines.contains { $0.tag == "p" && Self.marker.firstMatch(in: $0.text, range: NSRange($0.text.startIndex..., in: $0.text)) != nil }
    }

    //* what drawing the saved text would change about this page, or nil when nothing
    func difference(fromDrawn drawn: PageText, ignoringChipsOn excused: Set<String> = [], ignoresSplitWords: Bool = false) -> String? {
        let plain = Set(ignoresSplitWords ? lines.filter(\.splitsWord).map(\.text) : [])
        func outline(_ text: PageText) -> String {
            (["title \(text.title)", "label \(text.label)"] + text.lines.map { line in
                let chips = excused.contains(line.text) ? "" : " \(line.chips)"
                return "\(line.tag) \(plain.contains(line.text) ? line.text : line.styled)\(chips)"
            }).joined(separator: "\n")
        }
        let (gave, expected) = (outline(self), outline(drawn))
        return gave == expected ? nil : lineChanges(gave, expected)
    }
}
