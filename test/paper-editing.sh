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

// a check whose condition waits on the page, which precondition can't take
func must(_ condition: Bool, _ what: String = "a check on the page failed", line: Int = #line) {
    precondition(condition, "line \(line): \(what)")
}

let title = "<h1 class=\"recipe-title\" style=\"color: \(RecipeFramework.bowls.htmlAccentHex)\">Chicken Bowl</h1>"
let paper = """
<p class="framework-label">BOWLS</p>

\(title)

A quick dinner.

## Ingredients

- 2 cups rice
- 1 lb chicken

## Steps

1. Heat the oil.
2. Cook the chicken.
"""

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 90) { fatalError("the page took too long") }
_ = NSApplication.shared
var posts: [String] = []
var chips: [InspectedChip] = []
let coordinator = MarkdownRecipePreview.Coordinator(
    onMarkdownChange: { posts.append($0) }, onAcceptPendingChange: nil, onDenyPendingChange: nil, onInspectIngredient: nil
)
coordinator.onInspectChip = { chips.append($0) }
let view = RecipePreviewWebView(messageHandler: coordinator)
coordinator.webView = view
view.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
view.navigationDelegate = coordinator
let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSView(frame: view.frame)
window.contentView!.addSubview(view)

func until(_ what: String, _ condition: () async -> Bool) async {
    for _ in 0..<300 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    preconditionFailure("\(what), with \(posts.last ?? "no post")")
}
@discardableResult
func run(_ script: String) async -> Any? {
    do { return try await view.evaluateJavaScript("(function() { \(script)\n return true; })()") } catch { fatalError("\(script) threw \(error)") }
}
func text(_ script: String) async -> String { await run("return String(\(script));") as? String ?? "" }
func isTrue(_ script: String) async -> Bool { await run("return !!(\(script));") as? Bool == true }
func show(_ markdown: String, isInteractive: Bool = true) async {
    let html = RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: .bowls)
    let script = RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: html, isInteractive: isInteractive, scroll: .top)!
    let applied = try? await view.evaluateJavaScript(script) as? Bool
    precondition(applied == true, "the page did not take the new body")
}
//* puts the caret at the end of the element, or at its start
func caret(_ selector: String, atEnd: Bool = true) async {
    await run("""
        var element = document.querySelector('\(selector)');
        element.closest('[contenteditable]').focus();
        var range = document.createRange();
        range.selectNodeContents(element);
        range.collapse(\(atEnd ? "false" : "true"));
        window.getSelection().removeAllRanges();
        window.getSelection().addRange(range);
        """)
}
func type(_ text: String) async { await run("document.execCommand('insertText', false, '\(text)');") }
func backspace() async { await run("document.execCommand('delete');") }
func saved() async -> String {
    let count = posts.count
    await until("a change saves") { posts.count > count }
    return posts.last!
}
func chipTexts() async -> String {
    await text("Array.from(document.querySelectorAll('.rich-chip')).map(chip => chip.dataset.chipKind + '[' + chip.textContent + ']').join(' ')")
}
let pageText = "document.getElementById('claudia-content').innerText"

view.loadHTMLString(RecipeMarkdownDocument.html(markdown: paper, framework: .bowls), baseURL: nil)
await until("the page loads") { coordinator.isDocumentLoaded }
await run("document.body.spellcheck = false;")

// MARK: - Text handed over early

// losing the keyboard or pressing Command sends typed text at once, so a prompt or Quit never misses it
for leave in ["document.querySelector('.recipe-body').blur();", "document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'Meta' }));"] {
    await caret(".recipe-body ol li:last-child")
    let count = posts.count
    await run("document.execCommand('insertText', false, ' Soon.'); \(leave)")
    for _ in 0..<10 where posts.count == count { try? await Task.sleep(for: .milliseconds(10)) }
    must(posts.count == count + 1 && posts.last!.contains("Soon."), "typed text waited")
    try? await Task.sleep(for: .milliseconds(400))
    must(posts.count == count + 1, "typed text was sent twice")
}
await show(paper)

// MARK: - The label, the title and the text

// the label can't be typed in, the title is plain text, and the rest is one editable block
expect(await text("Array.from(document.getElementById('claudia-content').children).map(child => child.className).join(' ')"),
       "framework-label recipe-title recipe-body", "the page's blocks")
must(await isTrue("!document.body.isContentEditable && !document.querySelector('.framework-label').isContentEditable"))
expect(await text("document.querySelector('h1').contentEditable + ' ' + document.querySelector('.recipe-body').contentEditable"),
       "plaintext-only true", "the editable blocks")
expect(await text("getComputedStyle(document.querySelector('.framework-label')).webkitUserSelect"), "none", "selecting the label")
await run("document.body.dispatchEvent(new Event('input'));")
expect(await saved(), paper, "the page as saved")

// a backspace at the top of the text leaves the title and the text alone
await caret(".recipe-body p", atEnd: false)
let before = await text(pageText)
await backspace()
expect(await text(pageText), before, "the page after a backspace at the top")

// the title takes letters and no formats, and Return leaves it for the text
await caret("h1")
await run("document.execCommand('bold'); document.execCommand('insertUnorderedList');")
await type(" Deluxe")
must(await isTrue("!document.querySelector('h1').firstElementChild"), "the title took markup")
// the title saves as it is typed, so a redraw or the keyboard leaving the paper can't lose it
expect(await saved(), paper.replacingOccurrences(of: "Chicken Bowl<", with: "Chicken Bowl Deluxe<"), "a typed title")
await show(posts.last!)
expect(await text("document.querySelector('h1').textContent"), "Chicken Bowl Deluxe", "the title after the page was drawn again")
await caret("h1")
func press(_ key: String, shift: Bool = false) async -> Bool {
    await isTrue("!document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: '\(key)', shiftKey: \(shift), bubbles: true, cancelable: true }))")
}
// a line break never splits the title, typed or pasted
must(await press("Enter", shift: true), "Shift and Return in the title were left to the page")
await caret("h1")
await type(" a\\nb")
try? await Task.sleep(for: .milliseconds(50))
expect(await text("document.querySelector('h1').textContent + document.querySelectorAll('h1 br').length"), "Chicken Bowl Deluxe a b0", "a pasted line break")
// a line break put into the middle leaves the caret by the new text, not at the title's end
await run("var node = document.querySelector('h1').firstChild; window.getSelection().collapse(node, 3);")
await type("x\\ny")
try? await Task.sleep(for: .milliseconds(50))
expect(await text("document.querySelector('h1').textContent"), "Chix ycken Bowl Deluxe a b", "the title after a break mid title")
let midCaret = await text("(function() { var s = window.getSelection(); return s.focusNode.data.slice(0, s.focusOffset); })()")
precondition(midCaret == "Chix " || midCaret == "Chix y", "the caret after a break mid title is after \(midCaret)")
await run("var node = document.querySelector('h1').firstChild; window.getSelection().collapse(node, 6);")
for _ in 0..<3 { await backspace() }
await caret("h1")
for _ in 0..<4 { await backspace() }
must(await press("Enter"), "Return in the title was left to the page")
// the caret moving between the title and the text can send the title before Return does
await until("the title after the breaks were taken out saves") { posts.last == paper.replacingOccurrences(of: "Chicken Bowl<", with: "Chicken Bowl Deluxe<") }
must(await isTrue("document.activeElement.matches('.recipe-body') && document.querySelector('.recipe-body').contains(window.getSelection().focusNode)"))
expect(await text("document.querySelector('h1').textContent"), "Chicken Bowl Deluxe", "the title after Return")
must(await press("ArrowUp"), "the up arrow on the first line stayed in the text")
must(await isTrue("document.activeElement.matches('h1')"))
must(await press("ArrowDown"), "the down arrow stayed in the title")
must(await isTrue("document.activeElement.matches('.recipe-body')"))
await caret("ol li:last-child")
must(!(await press("ArrowUp")), "the up arrow left the text from its last line")

// a title backspaced away one letter at a time ends as the title it was, not as its last letter
await caret("h1")
for letter in 0..<"Chicken Bowl Deluxe".count {
    await backspace()
    // a long pause part way doesn't make the letters left the title to go back to
    try? await Task.sleep(for: .milliseconds(letter == 15 ? 1200 : 300))
}
expect(await text("document.querySelector('h1').textContent"), "", "the emptied title")
try? await Task.sleep(for: .milliseconds(400))
must(posts.contains { $0.contains(">C</h1>") } && posts.last!.contains(">Chicken Bowl Deluxe</h1>"), posts.last!)
// the keyboard leaving the paper sends blur alone, and that puts the text back too
await run("document.querySelector('h1').dispatchEvent(new Event('blur'));")
expect(await text("document.querySelector('h1').textContent"), "Chicken Bowl Deluxe", "the title after the keyboard left")
// a title typed and then deleted in one go ends as the text typed, without the caret leaving it
await caret("h1")
await type(" Two")
_ = await saved()
await run("var title = document.querySelector('h1'); window.getSelection().selectAllChildren(title); document.execCommand('delete');")
expect(await text("document.querySelector('h1').textContent"), "", "the title deleted in one go")
try? await Task.sleep(for: .milliseconds(400))
must(posts.last!.contains(">Chicken Bowl Deluxe Two</h1>"), posts.last!)
// an undo there puts the text back in the title and takes no step from the recipe
must(await isTrue("window.claudiaRestoreTitle()"), "the emptied title took no undo")
expect(await text("document.querySelector('h1').textContent + '|' + window.getSelection().focusOffset"), "Chicken Bowl Deluxe Two|23", "the title after an undo")
must(!(await isTrue("window.claudiaRestoreTitle()")), "a title with text took an undo")
for _ in 0..<4 { await backspace() }
_ = await saved()
// a title deleted as a selection ends as the text it had then, not a name deleted before it
await type(" X")
for _ in 0..<3 { await backspace() }
must((await saved()).contains(">Chicken Bowl Delux</h1>"), posts.last!)
await run("var title = document.querySelector('h1'); window.getSelection().selectAllChildren(title); document.execCommand('delete');")
try? await Task.sleep(for: .milliseconds(400))
must(posts.last!.contains(">Chicken Bowl Delux</h1>"), posts.last!)
must(await isTrue("window.claudiaRestoreTitle()"))
await type("e")
_ = await saved()
await caret(".recipe-body p")

// a title under other text is still the title when the page saves
let notes = "Notes first.\n\n\(title)\n\n## Steps\n\n1. Heat the oil."
await show(notes)
await caret(".recipe-body p")
await type(" More.")
expect(await saved(), notes.replacingOccurrences(of: "first.", with: "first. More."), "a page with text above its title")
await show(paper.replacingOccurrences(of: "Chicken Bowl<", with: "Chicken Bowl Deluxe<"))

// a heading pasted into the text is a section, and the title stays the title
await caret(".recipe-body p")
await run("document.execCommand('insertHTML', false, '<h1>Big news</h1>');")
let pasted = await saved()
must(pasted.contains("## Big news") && pasted.components(separatedBy: "<h1").count == 2 && pasted.contains(">Chicken Bowl Deluxe</h1>"), pasted)
must(await isTrue("!document.querySelector('.recipe-body h1')"), "the pasted title stayed a title on the page")
await show(paper.replacingOccurrences(of: "Chicken Bowl<", with: "Chicken Bowl Deluxe<"))

// selecting everything in the text and deleting it leaves the label and the title
await run("document.querySelector('.recipe-body').focus(); document.execCommand('selectAll'); document.execCommand('delete');")
let emptied = await saved()
precondition(emptied.contains("BOWLS") && emptied.contains("Chicken Bowl Deluxe") && !emptied.contains("Heat"), emptied)

// MARK: - Chips from typing

await show(paper)
expect(await chipTexts(), "measure[2 cups] measure[1 lb]", "chips on a drawn page")
let chipStyle = "getComputedStyle(document.querySelector('.rich-chip'))"
expect(await text("\(chipStyle).borderTopWidth + ' ' + (\(chipStyle).backgroundColor !== 'rgba(0, 0, 0, 0)') + ' ' + \(chipStyle).cursor"),
       "0px true pointer", "a chip at rest, filled and with no border")

// typed text becomes a chip as soon as it reads as one, and the caret stays at the end of the line
await caret("ol li:last-child")
await type(" Rest 10 minutes")
await until("the typed time is a chip") { await chipTexts() == "measure[2 cups] measure[1 lb] time[10 minutes]" }
await type("!")
await until("the chip ends before the mark") { await text("document.querySelector('ol li:last-child').innerHTML").hasSuffix("</span>!") }
must((await saved()).hasSuffix("2. Cook the chicken. Rest 10 minutes!"), posts.last!)

// a backspace after the chip leaves it, and one on the chip takes one letter and the chip's look
await backspace()
try? await Task.sleep(for: .milliseconds(150))
expect(await chipTexts(), "measure[2 cups] measure[1 lb] time[10 minutes]", "chips after a backspace beside one")
await backspace()
await until("the shortened time is plain text") { await chipTexts() == "measure[2 cups] measure[1 lb]" }
expect(await text("document.querySelector('ol li:last-child').textContent"), "Cook the chicken. Rest 10 minute", "the line after one backspace")
// more backspaces never draw it again, and typing does
for _ in 0..<3 { await backspace() }
try? await Task.sleep(for: .milliseconds(150))
expect(await text("document.querySelector('ol li:last-child').innerHTML"), "Cook the chicken. Rest 10 min", "the line after four backspaces")
await type("s")
await until("typing draws the chip again") { await chipTexts() == "measure[2 cups] measure[1 lb] time[10 mins]" }
// a letter typed into a chip that ends it as an amount takes the chip away
await caret("ul li:first-child .rich-chip")
await type("board")
await until("a cupboard is no amount") { await chipTexts() == "measure[1 lb] time[10 mins]" }
must((await saved()).contains("- 2 cupsboard rice"), posts.last!)

// a line WebKit starts as a div gets chips too
await caret("ol li:last-child")
await run("""
    var line = document.createElement('div');
    line.textContent = 'Chill';
    document.querySelector('.recipe-body').appendChild(line);
    """)
await caret(".recipe-body > div")
await type(" 2 hours")
await until("a time in a div is a chip") { await chipTexts() == "measure[1 lb] time[10 mins] time[2 hours]" }
// letters typed where a whole chip was deleted look like the text around them
await run("window.getSelection().selectAllChildren(document.querySelector('.recipe-body > div .rich-chip')); document.execCommand('delete');")
await type("soon")
try? await Task.sleep(for: .milliseconds(150))
expect(await text("document.querySelector('.recipe-body > div').innerHTML.replace(/&nbsp;/g, ' ')"), "Chill soon", "the line after a deleted chip")
await run("document.querySelector('.recipe-body > div').remove(); document.body.dispatchEvent(new Event('input'));")

// a click on a chip opens it and leaves the caret alone
await run("document.querySelector('ol .rich-chip').click();")
await until("the click reaches the app") { chips.count == 1 }
expect(chips[0], InspectedChip(kind: .time, text: "10 mins", line: "Cook the chicken. Rest 10 mins"), "the clicked chip")

// MARK: - The caret across a swap

// text that changes under the caret, as it does on undo, leaves the caret at the end of the change
await show(paper)
await caret("ol li:first-child")
await show(paper.replacingOccurrences(of: "Heat the oil.", with: "Heat the oil well, then wait."))
must(await isTrue("document.activeElement.matches('.recipe-body')"), "the text lost the keyboard")
expect(await text("(function() { var s = window.getSelection(); return s.focusNode.data.slice(0, s.focusOffset); })()"),
       "Heat the oil well, then wait", "the text before the caret")
// the same text keeps the caret where it was
await show(paper.replacingOccurrences(of: "Heat the oil.", with: "Heat the oil well, then wait."))
expect(await text("(function() { var s = window.getSelection(); return s.focusNode.data.slice(0, s.focusOffset); })()"),
       "Heat the oil well, then wait", "the caret after the same page again")

// a caret at the start of a line stays there, and one at the top of the text stays out of the title
let caretLine = "(function() { var s = window.getSelection(); var n = s.focusNode; return (n.nodeType === 3 ? n.parentElement : n).closest('li, p, h1').textContent + '|' + (n.nodeType === 3 ? n.data.slice(0, s.focusOffset) : ''); })()"
await show(paper)
await caret("ol li:last-child", atEnd: false)
await show(paper)
expect(await text(caretLine), "Cook the chicken.|", "a caret at the start of a step")
await caret(".recipe-body p", atEnd: false)
await show(paper)
expect(await text(caretLine), "A quick dinner.|", "a caret at the top of the text")
// a non-breaking space further down, which typing after a chip leaves, doesn't pull the caret to its line
await caret("ol li:first-child")
await run("var node = document.querySelector('ol li:last-child').firstChild; node.data = node.data.replace(' the', '\\u00a0the');")
await show(paper.replacingOccurrences(of: "Heat the oil.", with: "Heat the oil well."))
expect(await text(caretLine), "Heat the oil well.|Heat the oil well", "the caret after text changed above a non-breaking space")

// a line break inside a step is a line of its own, so text taken back above it leaves the caret above
await show(paper)
await run("document.querySelector('.recipe-body p').append(' More'); document.querySelector('ol li').innerHTML = 'Heat the oil.<br>Then wait.';")
await caret(".recipe-body p")
await show(paper.replacingOccurrences(of: "1. Heat the oil.\n2. Cook", with: "1. Heat the oil.\n2. Then wait.\n3. Cook"))
expect(await text(caretLine), "A quick dinner.|A quick dinner.", "the caret after an undo above a line break")
await run("document.querySelector('ol').children[1].remove(); document.querySelector('ol li').innerHTML = 'Heat the oil.<br>Then wait.';")
await run("var line = document.querySelector('ol li').lastChild; window.getSelection().collapse(line, 0); document.querySelector('.recipe-body').focus(); window.getSelection().collapse(line, 0);")
await show(paper.replacingOccurrences(of: "1. Heat the oil.\n2. Cook", with: "1. Heat the oil.\n2. Then wait.\n3. Cook"))
expect(await text(caretLine), "Then wait.|", "a caret after a line break, on the same page drawn again")

// a whole line taken back or put back leaves the caret at the end of the line above the next one, not in front of it
let salted = paper.replacingOccurrences(of: "1. Heat the oil.\n", with: "1. Heat the oil.\n2. Add salt.\n")
await show(salted)
await caret("ol li:nth-child(2)")
await show(paper)
expect(await text(caretLine), "Heat the oil.|Heat the oil.", "the caret after an undo took a whole line")
await show(salted)
expect(await text(caretLine), "Add salt.|Add salt.", "the caret after a redo put a whole line back")
// a line that starts like the one under it still leaves the caret above
let peppered = paper.replacingOccurrences(of: "- 1 lb chicken", with: "- 1 lb chicken\n- 1 tsp pepper")
let salty = peppered.replacingOccurrences(of: "- 1 lb chicken", with: "- 1 lb chicken\n- 1 tsp salt")
await show(salty)
await caret("ul li:nth-child(3)")
await show(peppered)
expect(await text(caretLine), "1 lb chicken| chicken", "the caret after an undo took a line like the next one")
await show(salty)
expect(await text(caretLine), "1 tsp salt| salt", "the caret after a redo put that line back")
// a line typed above the first paragraph and taken back leaves the caret in the text, not in the title
let greeted = paper.replacingOccurrences(of: "A quick dinner.", with: "Hi.\n\nA quick dinner.")
await show(greeted)
await caret(".recipe-body p:nth-of-type(2)", atEnd: false)
await show(paper)
expect(await text(caretLine), "A quick dinner.|", "the caret after an undo took the line above it")
await show(greeted)
expect(await text(caretLine), "A quick dinner.|", "the caret after a redo put the line above it back")
// and so does a caret that was somewhere else
await caret("ol li:last-child")
await show(paper)
expect(await text(caretLine), "A quick dinner.|", "the caret after an undo took the first line from afar")
// a new first step taken back leaves the caret in the list
let prepped = paper.replacingOccurrences(of: "1. Heat the oil.", with: "1. Prep.\n2. Heat the oil.")
await show(prepped)
await caret("ol li:nth-child(2)", atEnd: false)
await show(paper)
expect(await text(caretLine), "Heat the oil.|", "the caret after an undo took the step above it")
// and so does a caret that was in the new step
await show(prepped)
await caret("ol li:first-child")
await show(paper)
expect(await text(caretLine), "Heat the oil.|", "the caret after an undo took a new first step it was in")
// a line emptied and brought back by undo gets the caret at the end of its text, not on the line under it
await run("var step = document.querySelector('ol li'); document.querySelector('.recipe-body').focus(); window.getSelection().selectAllChildren(step); document.execCommand('delete');")
try? await Task.sleep(for: .milliseconds(400))
must(await isTrue("document.querySelectorAll('ol li').length === 2 && !document.querySelector('ol li').textContent"), "the step was not left empty")
await show(paper)
expect(await text(caretLine), "Heat the oil.|Heat the oil.", "the caret after an undo filled an emptied step")
await run("var item = document.querySelector('ul li:last-child'); item.innerHTML = '<br>'; document.querySelector('.recipe-body').focus(); window.getSelection().collapse(item, 0);")
await show(paper)
expect(await text(caretLine), "1 lb chicken| chicken", "the caret after an undo filled an emptied ingredient")
await run("var first = document.querySelector('.recipe-body p'); first.innerHTML = ''; document.querySelector('.recipe-body').focus(); window.getSelection().collapse(first, 0);")
await show(paper)
expect(await text(caretLine), "A quick dinner.|A quick dinner.", "the caret after an undo filled an emptied paragraph")
// a title that comes back whole keeps the caret in the title
await show(paper)
await caret("h1")
await run("document.querySelector('h1').textContent = '';")
await show(paper)
expect(await text(caretLine), "Chicken Bowl|Chicken Bowl", "the caret after an undo put the title back")

// MARK: - Undo

// typing never reaches the recipe's undo steps on its own, and a step taken first takes in text not yet posted
let manager = UndoManager()
var steps = 0
var flushed: [String] = []
view.recipeEditUndoManager = manager
view.onTypedMarkdown = { flushed.append($0) }
await show(paper)
await caret("ol li:first-child")
await type(" Now.")
_ = await saved()
precondition(!manager.canUndo && view.undoManager?.canUndo == false, "the page's own typing became an undo step")
manager.registerUndo(withTarget: coordinator) { _ in steps += 1 }
precondition(view.undoManager?.canUndo == true && view.undoManager !== manager)
await type(" Go.")
let count = posts.count
// the Edit menu's Undo comes in through the manager the web view offers
view.undoManager?.undo()
await until("the step back runs") { steps == 1 }
precondition(flushed.count == 1 && flushed[0].contains("1. Heat the oil. Now. Go."), "\(flushed)")
try? await Task.sleep(for: .milliseconds(400))
expect(posts.count, count, "posts after the text was handed over")
expect(await text("window.claudiaFlushPendingEdit()"), "null", "a second hand-over")

print("The label, the title, typed chips, the caret across a swap and undo steps pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Views/FrameworkBuildScreenLayout.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
