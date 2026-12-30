#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI
import WebKit

func expect<Value: Equatable>(_ value: Value, _ expected: Value, _ what: String) {
    precondition(value == expected, "\(what) gave \(value), not \(expected)")
}

// MARK: - Markdown to HTML

for (markdown, html) in [
    ("**bold**", "<strong>bold</strong>"), ("*italic*", "<em>italic</em>"), ("~~struck~~", "<s>struck</s>"),
    ("a **b *c* d** e", "a <strong>b <em>c</em> d</strong> e"), ("***both***", "<em><strong>both</strong></em>"),
    ("*a **b** c*", "<em>a <strong>b</strong> c</em>"), ("**~~*all*~~**", "<strong><s><em>all</em></s></strong>"),
    ("heat**,** then", "heat<strong>,</strong> then"),
    // text that only looks like a marker
    ("2 * 3 * 4", "2 * 3 * 4"), ("**open", "**open"), ("~5 minutes~", "~5 minutes~"), ("~~~a~~~", "~~~a~~~"),
    (#"\*plain\* and \~\~plain\~\~"#, "*plain* and ~~plain~~"), (#"**a\*b**"#, "<strong>a*b</strong>"), ("****", "****"),
    // markup in the text stays text
    ("**<b onclick=x>** & \"q\"", "<strong>&lt;b onclick=x&gt;</strong> &amp; &quot;q&quot;"),
    (#"\<script>*x*"#, "&lt;script&gt;<em>x</em>")
] {
    expect(MarkdownToHTML.convert(markdown), "<p>\(html)</p>\n", markdown)
}
expect(MarkdownToHTML.convert("## The *end*\n- **a**\n* b\n\n1. ~~c~~\n<hr>"),
       "<h2>The <em>end</em></h2>\n<ul>\n<li><strong>a</strong></li>\n<li>b</li>\n</ul>\n<ol>\n<li><s>c</s></li>\n</ol>\n<hr>\n", "blocks")
// a page's first h1 gets the framework's color and font, whichever way the file writes it
for title in ["# Rice & *Peas*", "<h1>Rice &amp; <em>Peas</em></h1>"] {
    expect(MarkdownToHTML.convert("\(title)\n\n# More"),
           "<h1 class=\"recipe-title\">Rice &amp; <em>Peas</em></h1>\n<h1>More</h1>\n", "the title \(title)")
}
expect(MarkdownToHTML.convert("<h1 class=\"recipe-title\" style=\"color: #123456\">Rice</h1>\n\n# More"),
       "<h1 class=\"recipe-title\" style=\"color: #123456\">Rice</h1>\n<h1>More</h1>\n", "a title the app wrote")
for text in ["5*3 **x** ~~y~~ ~z", #"a\b <c>"#, "1 (14 oz) can"] {
    expect(MarkdownToHTML.convert(MarkdownToHTML.escapeMarkdown(text)), "<p>\(MarkdownToHTML.escapeHTML(text))</p>\n", "escaped \(text)")
}

// MARK: - Parsing a formatted recipe

let plain = """
<p class="framework-label">BOWLS</p>

<h1 class="recipe-title" style="color: \(RecipeFramework.bowls.htmlAccentHex)">Chicken Bowl</h1>

A quick dinner for two.

Layers: Rice > Chicken > Scallions

## Ingredients

- 1 lb chicken thighs
- 2 cups rice
- 1 tbsp olive oil

## Steps

1. Heat the oil.
2. Cook the chicken.
3. Serve over the rice.

## Tips

- Rest the chicken.
"""
func parse(_ markdown: String) -> GeneratedRecipe { RecipeMarkdownRecipeParser.parse(markdown, framework: .bowls)! }
var formatted = plain
for (old, new) in [
    ("A quick dinner", "A *quick* dinner"), ("## Ingredients", "## *Ingredients*"), ("- 1 lb chicken thighs", "- **1 lb** *chicken* thighs"),
    ("- 2 cups rice", "- ~~2 cups rice~~"), ("1. Heat the oil.", "1. **Heat** the ~~oil~~."), ("- Rest the", "- Rest ***the***")
] { formatted = formatted.replacingOccurrences(of: old, with: new) }
expect(parse(formatted), parse(plain), "a formatted recipe")
expect(parse(plain.replacingOccurrences(of: "2. Cook the", with: #"2. Cook \*the\* \~\~big\~\~"#)).steps[1], "Cook *the* ~~big~~ chicken.", "escaped marks")
// the paper can turn either list into the other kind
expect(parse(plain.replacingOccurrences(of: "- 2 cups", with: "2. 2 cups").replacingOccurrences(of: "2. Cook", with: "- Cook")),
       parse(plain), "swapped lists")

// MARK: - The bar under the paper

var narrowest: CGFloat = 999
for width in stride(from: 704, through: 2400, by: 24) {
    for height in stride(from: 556, through: 1500, by: 40) {
        for (dockWidth, dockHeight) in [(430, 96), (430, 130), (520, 158)] as [(CGFloat, CGFloat)] {
            let editor = CGSize(width: width, height: height)
            let preview = FrameworkBuildScreenLayout(size: editor, dockHeight: dockHeight).preview
            let dock = CGRect(x: (editor.width - dockWidth) / 2, y: editor.height - 14 - dockHeight, width: dockWidth, height: dockHeight)
            for depth in 0...7 {
                let sheet = FrameworkBuildScreenLayout.paper(size: preview.size, depth: depth, hasActions: true)
                expect((sheet.width / sheet.height * 1000).rounded(), 773, "the sheet's shape")
                let sheetX = preview.minX + (preview.width - sheet.overhang - sheet.width) / 2 + sheet.overhang
                let sheetBottom = preview.minY + (preview.height - sheet.actions - sheet.drop - sheet.height) / 2 + sheet.actions + sheet.height
                for clearance in [0, dock.maxX + 8 - preview.minX] {
                    let bar = FrameworkBuildScreenLayout.formattingBar(
                        previewSize: preview.size, depth: depth, hasActions: true, leadingClearance: clearance
                    )
                    let frame = CGRect(
                        x: sheetX + bar.x, y: sheetBottom + bar.y,
                        width: CGFloat(bar.columns * 28 - 2), height: CGFloat(6 / bar.columns * 28 - 2)
                    )
                    precondition(bar.x >= 0 && frame.maxX <= sheetX + sheet.width + 0.001, "the bar leaves the paper's sides")
                    precondition(frame.minY >= sheetBottom + sheet.drop, "the bar covers the paper")
                    precondition(frame.maxY <= editor.height, "the bar leaves the window")
                    if clearance == 0 {
                        expect(bar.x, 0, "a bar with nothing to clear")
                    } else {
                        let room = sheetX + sheet.width - dock.maxX - 8
                        if room >= 54 { precondition(!frame.intersects(dock), "the bar hides under the dock at \(editor) \(depth)") }
                        if dockWidth == 430 { narrowest = min(narrowest, room) }
                    }
                }
            }
        }
    }
}
precondition(narrowest >= 54, "a dock with no tags leaves \(narrowest) beside it")

// MARK: - The paper

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 90) { fatalError("the page took too long") }
_ = NSApplication.shared
var posts: [String] = []
let coordinator = MarkdownRecipePreview.Coordinator(
    onMarkdownChange: { posts.append($0) }, onAcceptPendingChange: nil, onDenyPendingChange: nil, onInspectIngredient: nil
)
let view = RecipePreviewWebView(messageHandler: coordinator)
let formatter = RecipeTextFormatter()
coordinator.webView = view
coordinator.formatter = formatter
formatter.attach(to: view)
view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
view.navigationDelegate = coordinator
let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSView(frame: view.frame)
window.contentView!.addSubview(view)

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), "\(what), with \(formatter.state) and \(posts.last ?? "no post")")
}
@discardableResult
func run(_ script: String) async -> Any? {
    do { return try await view.evaluateJavaScript("(function() { \(script)\n return true; })()") } catch { fatalError("\(script) threw \(error)") }
}
func show(_ markdown: String, isInteractive: Bool = true) async {
    let html = RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: .bowls)
    let script = RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: html, isInteractive: isInteractive, scroll: .top)!
    let applied = try? await view.evaluateJavaScript(script) as? Bool
    precondition(applied == true, "the page did not take the new body")
    posts = []
}
//* selects the first place the text is on the page, or puts the caret in its middle
func select(_ text: String, caret: Bool = false) async {
    let found = await run("""
        var walker = document.createTreeWalker(document.getElementById('claudia-content'), NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            var at = walker.currentNode.data.indexOf('\(text)');
            if (at < 0) continue;
            var range = document.createRange();
            range.setStart(walker.currentNode, at + \(caret ? text.count / 2 : 0));
            range.setEnd(walker.currentNode, at + \(caret ? text.count / 2 : text.count));
            window.getSelection().removeAllRanges();
            window.getSelection().addRange(range);
            return true;
        }
        return false;
        """)
    precondition(found as? Bool == true, "\(text) is not on the page")
}
func selected() async -> String { await run("return window.getSelection().toString();") as? String ?? "" }
func press(_ format: RecipeTextFormat) async -> String {
    let count = posts.count
    formatter.apply(format)
    await until("\(format) saves") { posts.count > count }
    return posts.last!
}
func changed(_ old: String, _ new: String, in markdown: String = plain) -> String {
    precondition(markdown.contains(old), "\(old) is not in the recipe")
    return markdown.replacingOccurrences(of: old, with: new)
}

view.loadHTMLString(RecipeMarkdownDocument.html(markdown: plain, framework: .bowls), baseURL: nil)
await until("the page loads") { coordinator.isDocumentLoaded }
await run("document.body.spellcheck = false;")
expect(formatter.state, RecipeFormatState(), "the state before a click")

// each style goes on, keeps the selection, lights its button and comes off again
for (format, mark) in [(RecipeTextFormat.bold, "**"), (.italic, "*"), (.strikethrough, "~~")] {
    await select("Cook")
    await until("a selection allows formatting") { formatter.state.canStyle && formatter.state.active == [.numberedList] }
    expect(await press(format), changed("2. Cook", "2. \(mark)Cook\(mark)"), "\(format) on")
    expect(await selected(), "Cook", "the selection after \(format)")
    expect(formatter.state.active, [format, .numberedList], "buttons after \(format)")
    expect(await press(format), plain, "\(format) off")
    expect(formatter.state.active, [.numberedList], "buttons after \(format) came off")
}
precondition((window.firstResponder as? NSView)?.isDescendant(of: view) == true, "the page lost the keyboard")

// styles stack, reach over spaces, and the button follows the caret
await select("the chicken.")
_ = await press(.bold)
expect(await press(.italic), changed("the chicken.\n3", "***the chicken.***\n3"), "bold and italic")
await select("Serve", caret: true)
await until("plain text clears the buttons") { formatter.state.active == [.numberedList] }
await select("chicken.", caret: true)
await until("styled text lights them") { formatter.state.active == [.bold, .italic, .numberedList] }

// a style chosen at a bare caret applies to what is typed next
await show(plain)
await select("Cook", caret: true)
formatter.apply(.bold)
await until("bold waits at the caret") { formatter.state.active.contains(.bold) }
formatter.apply(.italic)
await until("italic joins it") { formatter.state.active.isSuperset(of: [.bold, .italic]) }
await run("document.execCommand('insertText', false, 'XY');")
await until("typing saves") { posts.last?.contains("***XY***") == true }
expect(posts.last!, changed("2. Cook", "2. Co***XY***ok"), "typing in a chosen style")

// a heading, and a list out of plain text and back, without losing a line
await show(plain)
await select("A quick", caret: true)
expect(await press(.heading), changed("A quick", "## A quick"), "heading on")
expect(formatter.state.active, [.heading], "buttons in a heading")
precondition(formatter.state.canFormat && !formatter.state.canStyle, "a heading takes a style")
expect(await press(.heading), plain, "heading off")
expect(await press(.bulletList), changed("A quick", "- A quick"), "bullets on")
expect(formatter.state.active, [.bulletList], "buttons in a list")
expect(await press(.numberedList), changed("A quick", "1. A quick"), "bullets to numbers")
expect(await press(.numberedList), plain, "numbers off")

for (line, after) in [
    ("2 cups", "- 1 lb chicken thighs\n\n2 cups rice\n\n- 1 tbsp olive oil"),
    ("1 lb", "1 lb chicken thighs\n\n- 2 cups rice\n- 1 tbsp olive oil"),
    ("1 tbsp", "- 1 lb chicken thighs\n- 2 cups rice\n\n1 tbsp olive oil")
] {
    await show(plain)
    await select(line, caret: true)
    let post = await press(.bulletList)
    expect(post, changed("- 1 lb chicken thighs\n- 2 cups rice\n- 1 tbsp olive oil", after), "\(line) out of its list")
    expect(parse(post), parse(plain), "\(line) out of its list, read back")
}
await show(plain)
await select("2 cups", caret: true)
expect(await press(.heading), changed("- 2 cups rice\n", "\n## 2 cups rice\n\n"), "a list item as a heading")
await show(plain)
await select("Heat", caret: true)
expect(parse(await press(.bulletList)).steps, parse(plain).steps, "bulleted steps")

// the title, headings and a page that takes no typing refuse
await show(plain)
await select("Chicken Bowl")
await until("the title refuses") { !formatter.state.canFormat }
formatter.apply(.bold)
await select("Ingredients")
await until("a heading refuses a style") { formatter.state.canFormat && !formatter.state.canStyle }
formatter.apply(.bold)
await select("Cook")
await show(plain, isInteractive: false)
await until("swapped text clears the buttons") { !formatter.state.canFormat }
await select("Cook")
formatter.apply(.bold)
try await Task.sleep(for: .milliseconds(500))
expect(posts, [], "posts from pages that refuse")

// a review on the page is never saved, even when the page is told it can be edited
var review = RecipeEditPendingDiff(recipe: parse(plain))
review.merge(RecipeEditToolCallApplier.apply(
    [RecipeEditToolCall(name: "replace_step", arguments: RecipeEditToolArguments(index: 2, to: "Cook the tofu."))], to: parse(plain)
).changes)
let diff = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true)
_ = try await view.evaluateJavaScript(RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: diff, isInteractive: true, scroll: .top)!)
await select("Heat")
formatter.apply(.bold)
try await Task.sleep(for: .milliseconds(500))
expect(posts, [], "posts from a review")
expect(formatter.state.canFormat, false, "buttons in a review")

// formatting far down the page leaves the scroll where it was
await show(changed("3. Serve", (3...60).map { "\($0). Stir." }.joined(separator: "\n") + "\n61. Serve"))
await run("document.body.scrollTop = 500;")
await select("Stir.")
_ = await press(.bold)
expect(await run("return document.body.scrollTop;") as? Int, 500, "the scroll after bold")

// MARK: - Saving

//* saves the body as it stands
func save(_ html: String) async -> String {
    await show(plain)
    let literal = String(data: try! JSONSerialization.data(withJSONObject: [html]), encoding: .utf8)!
    await run("document.getElementById('claudia-content').innerHTML = \(literal)[0]; document.body.dispatchEvent(new Event('input'));")
    await until("the page saves") { posts.count == 1 }
    return posts[0]
}
for (html, markdown) in [
    ("<p><b>a</b><strong>b</strong> <i>c</i><em>d</em> <s>e</s><strike>f</strike><del>g</del></p>", "**ab** *cd* ~~efg~~"),
    ("<p>a<b> b </b>c</p>", "a **b** c"), ("<p><b>a</b> <b>b</b></p>", "**a** **b**"), ("<p><b> </b>a<i></i></p>", "a"),
    ("<p><b>a<i>b</i></b><i>c</i> d</p>", "**a*b***c d"),
    ("<p><span style=\"font-weight: 700\">a</span> <b>b <span style=\"font-weight: normal\">c</span></b></p>", "**a** **b** c"),
    ("<p>5*3 \\ ~~x~~ ~y &lt;z&gt;</p>", #"5\*3 \\ \~\~x\~\~ \~y <z>"#), ("<p>&lt;b&gt;</p>", #"\<b>"#),
    ("<h2>A  B</h2><p>one<br>two</p><p><br></p><h3>C</h3>", "## A B\n\none\ntwo\n\n### C"),
    ("<ul><li>a<ul><li><b>b</b></li></ul></li><li><br></li></ul><ol><li>c</li><li>d</li></ol>", "- a\n- **b**\n\n1. c\n2. d"),
    // text with no block of its own, and blocks inside a div
    ("<ul><li>a</li></ul>loose <b>text</b><br><ul><li>b</li></ul>", "- a\n\nloose **text**\n\n- b"),
    ("<div><h2>A</h2><div>b</div></div>", "## A\n\nb"),
    ("<h1>Mac &amp; <i>Cheese</i></h1>", "<h1 class=\"recipe-title\" style=\"color: \(RecipeFramework.bowls.htmlAccentHex)\">Mac &amp; Cheese</h1>")
] { expect(await save(html), markdown, html) }

// a recipe with a Layers line, a drawn section and every style saves as it was
let figure = RecipeFigure.html("Timing: Stage | Minutes; Prep | 5; Cook | 15")
let whole = formatted.replacingOccurrences(of: "***the***", with: "the") + "\n\n" + figure
expect(await save(RecipeMarkdownDocument.bodyHTML(markdown: whole, framework: .bowls)), whole, "a whole recipe")

// random styles on random words come back as they were, and a second save changes nothing
var seed: UInt64 = 7
func random(_ limit: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Int(seed >> 33) % limit
}
let words = ["salt", "5*3", "~", "~~", "\\", "a", "(hot)", "**", "1/2", "<b>", "oil,", "&"]
let lines = (0..<600).map { _ in
    "<p>x " + (0...random(7)).map { _ in
        let word = MarkdownToHTML.escapeHTML(words[random(words.count)])
        let style = random(8)
        let open = (style & 1 > 0 ? "<b>" : "") + (style & 2 > 0 ? "<i>" : "") + (style & 4 > 0 ? "<s>" : "")
        let close = (style & 4 > 0 ? "</s>" : "") + (style & 2 > 0 ? "</i>" : "") + (style & 1 > 0 ? "</b>" : "")
        return open + word + close
    }.joined(separator: " ") + "</p>"
}
let letters = """
    return Array.from(document.querySelectorAll('#claudia-content p')).map(function(p) {
        var out = '';
        (function walk(node, style) {
            if (node.nodeType === 3) {
                node.data.replace(/\\s/g, '').split('').forEach(function(letter) { out += letter + style; });
                return;
            }
            var tag = node.tagName;
            style |= /^(B|STRONG)$/.test(tag) ? 1 : /^(I|EM)$/.test(tag) ? 2 : tag === 'S' ? 4 : 0;
            node.childNodes.forEach(function(child) { walk(child, style); });
        })(p, 0);
        return out;
    });
    """
let saved = await save(lines.joined())
let typed = await run(letters) as! [String]
let again = await save(RecipeMarkdownDocument.bodyHTML(markdown: saved, framework: .bowls))
let read = await run(letters) as! [String]
expect(typed.count, 600, "random lines")
for (line, (before, after)) in zip(saved.components(separatedBy: "\n\n"), zip(typed, read)) { expect(after, before, line) }
expect(again, saved, "a second save")

print("Markdown, parsing, the bar's place, the buttons, saving and 600 random lines pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Views/FrameworkBuildScreenLayout.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
