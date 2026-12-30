#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# streams a recipe into the page, where each step's tile has to share the layer its text is painted in
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import WebKit

_ = NSApplication.shared
let framework = RecipeFramework.sautes
let steps = [
    "Pat the shrimp dry and season with salt. Heat 2 tbsp vegetable oil in a skillet for 2 minutes until it shimmers.",
    "Sear the shrimp for 90 seconds per side until pink, then move them to a plate. Add the garlic and cook for 30 seconds.",
    "Add the broccoli with 1/4 cup water and cover for 3 minutes. Return the shrimp and toss for 1 minute.",
]
let handler = Handler()
let web = RecipePreviewWebView(messageHandler: handler)
web.navigationDelegate = handler
web.frame = CGRect(x: 0, y: 0, width: 420, height: 640)
let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = web
window.orderFront(nil)

final class Handler: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var isLoaded = false
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoaded = true }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}
}

//! called without a handler, WebKit's own method returns nothing instead of the script's result
func js(_ script: String) async throws -> Any? {
    try await withCheckedThrowingContinuation { done in
        web.evaluateJavaScript(script) { result, error in
            if let error { done.resume(throwing: error) } else { done.resume(returning: result) }
        }
    }
}

func page(_ words: Int) -> String {
    var recipe = GeneratedRecipe(title: "Garlic Shrimp", summary: "A fast skillet dinner.", ingredients: ["1 lb shrimp", "2 tbsp vegetable oil", "1 head broccoli"], steps: [], tips: [])
    var left = words
    for step in steps where left > 0 {
        let all = step.split(separator: " ")
        recipe.steps.append(all.prefix(left).joined(separator: " "))
        left -= all.count
    }
    return RecipeMarkdownDocument.bodyHTML(markdown: RecipeMarkdownRenderer.render(recipe: recipe, framework: framework), framework: framework, scene: .hidden)
}

func places() async throws -> [[Double]] {
    try await js("""
        [...document.querySelectorAll('ol > li')].map(li => { const o = li.parentElement.getBoundingClientRect(), r = li.getBoundingClientRect(); return [o.left + 3, r.top + 10]; })
        """) as? [[Double]] ?? []
}

func isTile(_ image: NSBitmapImageRep, _ place: [Double]) -> Bool {
    let scale = Double(image.pixelsWide) / web.bounds.width
    guard let color = image.colorAt(x: Int(place[0] * scale), y: Int(place[1] * scale))?.usingColorSpace(.sRGB) else { return false }
    return color.alphaComponent > 0.9 && color.redComponent > 0.85 && color.blueComponent < 0.65
}

web.loadHTMLString(RecipeMarkdownDocument.html(body: page(0), framework: framework, isInteractive: false, scroll: .top, drawChart: false), baseURL: nil)
for _ in 0..<1000 where !handler.isLoaded { try await Task.sleep(for: .milliseconds(10)) }
precondition(handler.isLoaded, "the page did not load")
var missing: [String] = []
let total = steps.joined(separator: " ").split(separator: " ").count
for words in 1...total {
    let script = RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: page(words), isInteractive: false, scroll: .offset(0))!
    let isApplied = try await js(script) as? Bool
    precondition(isApplied == true, "word \(words) didn't reach the page")
    guard words % 6 == 1 || words == total else { continue }
    let shot = try await web.takeSnapshot(configuration: nil)
    let image = NSBitmapImageRep(data: shot.tiffRepresentation!)!
    let styles = try await js("""
        [...document.querySelectorAll('ol > li')].flatMap(li => [getComputedStyle(li), getComputedStyle(li, '::before')])
            .map(style => [style.position, style.transform, style.opacity].join(' '))
        """) as? [String] ?? []
    precondition(!styles.isEmpty && styles.allSatisfy { $0 == "static none 1" }, "word \(words) has a step on a layer of its own: \(styles)")
    for (index, place) in try await places().enumerated() where place[1] > 12 && place[1] < 620 && !isTile(image, place) {
        missing.append("word \(words) step \(index + 1)")
    }
    if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
        try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/tiles-\(words).png"))
    }
}
if !missing.isEmpty { print(missing.count, "missing tiles:", missing.prefix(12).joined(separator: ", ")); exit(1) }
// a step emptied while editing stays in the list, with its number, and takes new text
_ = try await js(RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: page(total), isInteractive: true, scroll: .offset(0))!)
let edited = try await js("""
    (() => {
        const items = () => [...document.querySelectorAll('ol > li')], count = items().length;
        const root = items()[1].closest('[contenteditable]') || document.body;
        if (!root.isContentEditable) root.contentEditable = 'true';
        root.focus();
        window.getSelection().selectAllChildren(items()[1]);
        document.execCommand('delete');
        const emptied = items().length;
        document.execCommand('insertText', false, 'Stir well');
        return [count, emptied, items().length, items()[1].textContent, getComputedStyle(items()[1], '::before').content].join('|');
    })()
    """) as? String
precondition(edited == "3|3|3|Stir well|counter(list-item)", "an emptied step came back as \(edited ?? "nothing")")
let readable = try await js("""
    (() => {
        document.documentElement.style.fontSize = '32pt';
        const item = document.querySelector('ol > li');
        const tile = getComputedStyle(item, '::before');
        const indent = parseFloat(getComputedStyle(item.parentElement).paddingLeft);
        const list = document.body.appendChild(document.createElement('ul'));
        const bullets = getComputedStyle(list);
        const isInside = parseFloat(bullets.paddingLeft) >= parseFloat(bullets.fontSize);
        list.remove();
        return isInside && parseFloat(tile.height) >= parseFloat(tile.fontSize)
            && indent > parseFloat(tile.width)
            && Math.abs(parseFloat(tile.lineHeight) - parseFloat(tile.height)) < 1
            && document.body.scrollWidth <= document.body.clientWidth;
    })()
    """) as? Bool
precondition(readable == true, "step numbers and bullets must fit at large text sizes")
print("Step tiles are painted with their steps through", total, "updates")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
