#!/bin/sh
# clicks the formatting buttons under the paper the way a mouse does, in a clear window off every screen
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI
import WebKit

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 180) { fatalError("the buttons took too long") }

//* tells the app's event monitors which window a click is for, since an app in the background doesn't say
final class ClickApp: NSApplication {
    static var event: NSEvent?
    override var currentEvent: NSEvent? { Self.event ?? super.currentEvent }
}

//* a click that says which window it is for, which an app in the background leaves out
final class ClickEvent: NSEvent {
    static weak var target: NSWindow?
    override var window: NSWindow? { Self.target }
}

final class ClickWindow: NSWindow {
    var delivered = false
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        delivered = true
        super.sendEvent(event)
    }
}

@Observable final class Recipe {
    var markdown: String
    init(_ markdown: String) { self.markdown = markdown }
}

struct Paper: View {
    let recipe: Recipe
    let id: UUID
    var body: some View {
        StackedPaperPreview(
            sheets: [
                PaperSheet(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, markdown: "# Other", isBlank: false, framework: .soups),
                PaperSheet(id: id, markdown: recipe.markdown, isBlank: false, framework: .bowls)
            ],
            selectedSheetID: id, isGenerating: false, onMarkdownChange: { _, markdown in recipe.markdown = markdown }
        )
        .frame(width: 700, height: 800)
        .padding(.bottom, 150)
    }
}

let plain = """
<p class="framework-label">BOWLS</p>

<h1 class="recipe-title" style="color: \(RecipeFramework.bowls.htmlAccentHex)">Roasted Chicken Grain Bowls</h1>

A balanced bowl featuring roasted chicken, seasoned grains, and crisp vegetables.

## Ingredients

- 1 cup white rice
- 1 lb chicken breast

## Steps

1. Preheat oven to 425°F.
2. Roast the chicken for 20 minutes.

## Nutrition

- Servings: 4
"""
let app = ClickApp.shared
app.setActivationPolicy(.accessory)
ClickAwayFocus.install()
let recipe = Recipe(plain)
let hosting = NSHostingView(rootView: Paper(recipe: recipe, id: UUID()))
// SwiftUI runs no button in a window that was never ordered in, so this one is clear and off every screen
let window = ClickWindow(contentRect: CGRect(x: -9000, y: 0, width: 700, height: 950), styleMask: [.borderless], backing: .buffered, defer: false)
window.contentView = hosting
window.alphaValue = 0
window.ignoresMouseEvents = true
window.orderFrontRegardless()
ClickEvent.target = window

func settle(_ milliseconds: Int = 60) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
func pages(in view: NSView) -> [RecipePreviewWebView] { (view as? RecipePreviewWebView).map { [$0] } ?? view.subviews.flatMap(pages) }
func run(_ code: String, in page: RecipePreviewWebView) async -> String {
    await withCheckedContinuation { done in
        page.evaluateJavaScript("String((function() { \(code) })())") { result, error in
            done.resume(returning: result as? String ?? "threw \(String(describing: error))")
        }
    }
}

var found: RecipePreviewWebView?
for _ in 0..<100 where found == nil {
    await settle(100)
    for page in pages(in: hosting) where await run("return document.body ? document.body.innerText : '';", in: page).contains("white rice") { found = page }
}
guard let page = found else { fatalError("the page did not load") }
app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
await settle(600)

func center(_ label: String) -> CGPoint {
    func find(_ node: NSObject) -> NSObject? {
        func read(_ name: String) -> Any? {
            node.responds(to: NSSelectorFromString(name)) ? node.perform(NSSelectorFromString(name))?.takeUnretainedValue() : nil
        }
        if read("accessibilityLabel") as? String == label { return node }
        return (read("accessibilityChildren") as? [NSObject] ?? []).lazy.compactMap(find).first
    }
    guard let node = find(hosting) else { fatalError("no \(label) button") }
    typealias Frame = @convention(c) (NSObject, Selector) -> CGRect
    let selector = NSSelectorFromString("accessibilityFrame")
    let frame = window.convertFromScreen(unsafeBitCast(node.method(for: selector), to: Frame.self)(node, selector))
    return CGPoint(x: frame.midX, y: frame.midY)
}

//* presses and lets go of a button, and waits for the page to save
func click(_ label: String) async {
    let point = center(label)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
        object_setClass(event, ClickEvent.self)
        ClickApp.event = event
        window.delivered = false
        // the app runs its event monitors, and passes nothing on while it is in the background
        app.sendEvent(event)
        if !window.delivered { window.sendEvent(event) }
        ClickApp.event = nil
        await settle(120)
    }
    await settle(400)
}

//* selects text on the page, or puts the caret in its middle
func select(_ text: String, caret: Bool = false) async {
    window.makeFirstResponder(page)
    await settle()
    let length = caret ? 0 : text.utf16.count
    let shown = await run("""
        var walker = document.createTreeWalker(document.getElementById('claudia-content'), NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            var node = walker.currentNode;
            var at = node.data.indexOf('\(text)');
            if (at < 0) continue;
            at += \(caret ? text.utf16.count / 2 : 0);
            node.parentElement.closest('[contenteditable]').focus();
            window.getSelection().setBaseAndExtent(node, at, node, at + \(length));
            return window.getSelection().toString();
        }
        return 'nothing';
        """, in: page)
    Check.equal(shown, caret ? "" : text, "the selection of \(text)")
    await settle()
}
func selected() async -> String { await run("return window.getSelection().toString();", in: page) }
func changed(_ old: String, _ new: String, in markdown: String = plain) -> String {
    precondition(markdown.components(separatedBy: old).count == 2, "\(old) is not in the recipe once")
    return markdown.replacingOccurrences(of: old, with: new)
}
func reset() async {
    recipe.markdown = plain
    await settle(200)
}

//* names only the lines that differ from the expected recipe
func saved(_ expected: String, _ what: String) {
    let (lines, wanted) = (recipe.markdown.components(separatedBy: "\n"), expected.components(separatedBy: "\n"))
    Check.equal(lines.filter { !wanted.contains($0) } + (recipe.markdown == expected ? [] : ["and"]), wanted.filter { !lines.contains($0) }, what)
}

let styles = [("Bold", "**"), ("Italic", "*"), ("Strikethrough", "~~")]

// MARK: - Styles on a selection

for text in ["e rice", "nced bowl featuring roast", "white", "1 cup", "cup whi", "Roast the chicken for 20 minutes."] {
    for (label, mark) in styles {
        await reset()
        // a chip is its own run of text, so a selection that crosses one is dragged from letter to letter
        if text == "cup whi" {
            await select("white", caret: true)
            _ = await run("""
                var chip = document.querySelector('li .rich-chip').firstChild;
                window.getSelection().setBaseAndExtent(chip, 2, document.querySelector('li .rich-chip').nextSibling, 4);
                """, in: page)
            await settle()
        } else if text.hasPrefix("Roast the") {
            await select("Roast the")
            _ = await run("window.getSelection().selectAllChildren(document.querySelectorAll('ol li')[1]);", in: page)
            await settle()
        } else {
            await select(text)
        }
        await click(label)
        saved(changed(text, "\(mark)\(text)\(mark)"), "\(label) on \(text)")
        Check.equal(await selected(), text, "the selection after \(label) on \(text)")
        Check.that((window.firstResponder as? NSView)?.isDescendant(of: page) == true, "the page has no keyboard after \(label) on \(text)")
        await click(label)
        saved(plain, "\(label) off \(text)")
        Check.equal(await selected(), text, "the selection after \(label) off \(text)")
    }
}

await reset()
await select("balanced")
await click("Bold")
await click("Italic")
saved(changed("balanced", "***balanced***"), "bold, then italic")
await click("Bold")
saved(changed("balanced", "*balanced*"), "bold off, with italic left")

// the keyboard can be gone long before the click, as after typing a prompt
await reset()
await select("crisp")
window.makeFirstResponder(nil)
await settle(400)
await click("Bold")
saved(changed("crisp", "**crisp**"), "bold after the page lost the keyboard")

// a selection made later wins over the one the page held
await select("seasoned")
await click("Italic")
saved(changed("crisp", "**crisp**", in: changed("seasoned", "*seasoned*")), "italic on a later selection")

// MARK: - A caret

for (labels, mark) in [(["Bold"], "**"), (["Bold", "Italic"], "***"), (["Bold", "Italic", "Bold"], "*"), (["Strikethrough", "Strikethrough"], "")] {
    await reset()
    await select("Preheat", caret: true)
    for label in labels { await click(label) }
    _ = await run("document.execCommand('insertText', false, 'XY');", in: page)
    await settle(500)
    saved(changed("Preheat", "Pre\(mark)XY\(mark)heat"), "typing after \(labels)")
}

await reset()
await select("Roast the", caret: true)
await click("Heading")
saved(changed("2. Roast the chicken for 20 minutes.", "\n## Roast the chicken for 20 minutes."), "a heading where the caret is")
await click("Numbered list")
saved(plain, "the heading back as a step")

Check.finish("the formatting buttons under a click")
SWIFT
# the views compile into the test itself, so there is no library to import
sed '/^@testable import/d' ../test/lib/Harness.swift > "$out/Harness.swift"
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Utilities/ClickAwayFocus.swift \
    Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Utilities/ThemeStore.swift Services/RecipeAnimationsPreferenceStore.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Views/FrameworkBuildScreenLayout.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift Views/StackedPaperPreview.swift Views/ServingsPicker.swift \
    Views/MeasurementUnitToggle.swift Views/PromptErrorPageView.swift Views/RecipeOriginalView.swift Views/BlankPageView.swift Views/GhostButtonStyle.swift \
    Views/ClickablePointer.swift Views/SolarIcon.swift Views/PopupMenuButton.swift Views/PopupMenuPlacement.swift \
    Views/RecipeFramework+Style.swift Views/IngredientCategory+Style.swift \
    "$out/Harness.swift" "$out/main.swift" -o "$out/test"
"$out/test"
