#!/bin/sh
# scrolls a page while its recipe is being written, and checks that no update moves the page, rebuilds a finished line or holds up the main thread
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI
import WebKit

@Observable
final class Kitchen {
    var markdown = "# Lentil Soup"
    var isWriting = true
}

struct Paper: View {
    let kitchen: Kitchen
    let id = UUID()
    let pages = RecipePages(limit: 1)
    var body: some View {
        MarkdownRecipePreview(
            markdown: kitchen.markdown, framework: .soups, recipeID: id, isInteractive: !kitchen.isWriting,
            scene: .off
        )
        .environment(\.recipePages, pages)
    }
}

DispatchQueue.global().asyncAfter(deadline: .now() + 120) { fatalError("the page took too long") }
setbuf(stdout, nil)
_ = NSApplication.shared
let kitchen = Kitchen()
let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSHostingView(rootView: Paper(kitchen: kitchen))
window.orderFrontRegardless()

func pages(in view: NSView) -> [RecipePreviewWebView] {
    (view as? RecipePreviewWebView).map { [$0] } ?? view.subviews.flatMap(pages)
}
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
func run(_ script: String) async -> Any? { try? await pages(in: window.contentView!).first?.evaluateJavaScript(script) }

let ingredients = (1...12).map { "- \($0) cups red lentils, rinsed \($0) times" }.joined(separator: "\n")
let steps = (1...14).map { "\($0). Simmer the carrots and 2 cups of stock at 350°F for \($0 + 2) minutes, then stir in the garlic until it smells sweet and the lentils are soft." }.joined(separator: "\n")
let whole = "# Lentil Soup\n\nA thick soup for a cold day.\n\n## Ingredients\n\n\(ingredients)\n\n## Steps\n\n\(steps)"
let start = whole.count * 6 / 10

for _ in 0..<300 {
    if await run("document.querySelector('h1')?.textContent ?? ''") as? String == "Lentil Soup" { break }
    await wait(10)
}
kitchen.markdown = String(whole.prefix(start))
await wait(600)

// a finger that scrolls 3 points in every frame, and notes each time the page is not where it was left
_ = await run("""
    window.jumps = []; window.scripts = []; window.moved = 0;
    window.firstLine = document.querySelector('li');
    const update = window.claudiaUpdateBody;
    window.claudiaUpdateBody = function() {
        const from = performance.now(), before = document.body.scrollTop;
        const answer = update.apply(null, arguments);
        void document.body.offsetHeight;
        window.scripts.push(performance.now() - from);
        if (Math.abs(document.body.scrollTop - before) > 1) window.jumps.push(document.body.scrollTop - before);
        return answer;
    };
    let at = document.body.scrollTop;
    window.finger = setInterval(() => { document.body.scrollTop += 3; window.moved += 3; }, 16);
    null
    """)

var turns: [Double] = []
for step in 1...30 {
    let from = CACurrentMediaTime()
    kitchen.markdown = String(whole.prefix(start + (whole.count - start) * step / 30))
    window.contentView!.layoutSubtreeIfNeeded()
    turns.append((CACurrentMediaTime() - from) * 1000)
    await wait(120)
}
_ = await run("clearInterval(window.finger); null")
func line(_ name: String, _ values: [Double]) {
    let sorted = values.sorted()
    print(String(format: "%@: %d updates, median %.1f ms, longest %.1f ms", name, sorted.count, sorted[sorted.count / 2], sorted.last ?? 0))
}
let scripts = await run("window.scripts") as? [Double] ?? []
let jumps = await run("window.jumps") as? [Double] ?? []
line("main thread", turns)
line("page script", scripts.isEmpty ? [0] : scripts)
print("the page was moved \(jumps.count) times, by up to \(Int(jumps.map(abs).max() ?? 0)) points")
let keptLine = await run("window.firstLine.isConnected") as? Bool == true
print("the first line \(keptLine ? "stayed" : "was rebuilt")")

kitchen.isWriting = false
await wait(500)
let shown = (await run("document.getElementById('claudia-content').innerHTML") as? String) ?? ""
let isEditable = await run("document.querySelector('.recipe-body').isContentEditable") as? Bool == true
kitchen.markdown = "# Other"
await wait(300)
_ = await run("document.getElementById('claudia-content').replaceChildren(); null")
kitchen.markdown = whole
await wait(700)
let fresh = (await run("document.getElementById('claudia-content').innerHTML") as? String) ?? ""
func plain(_ html: String) -> String { html.replacingOccurrences(of: #" (style|class)="[^"]*""#, with: "", options: .regularExpression) }
if plain(shown) != plain(fresh) { print("DIFF\n\(plain(shown))\n----\n\(plain(fresh))") }
precondition(plain(shown) == plain(fresh), "the page written in parts is not the page made in one go")
precondition(isEditable, "the finished recipe can't be typed in")
precondition(scripts.count > 20, "only \(scripts.count) updates reached the page")
precondition(jumps.isEmpty, "an update moved the page under the finger")
precondition(keptLine, "an update rebuilt a line that hadn't changed")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -O -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Views/FrameworkBuildScreenLayout.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
