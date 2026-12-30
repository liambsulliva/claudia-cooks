#!/bin/sh
# switches one paper between recipes while text is typed on it, and checks whose recipe each text lands in
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI
import WebKit

struct Recipe { let id = UUID(); let title: String; var markdown: String; let framework: RecipeFramework }

@Observable
final class Kitchen {
    var recipes: [Recipe] = (0..<6).map { index in
        let steps = (1...12).map { "\($0). Cook part \($0) of dish \(index) for \($0 + 2) minutes." }.joined(separator: "\n")
        return Recipe(
            title: "Dish \(index)",
            markdown: "# Dish \(index)\n\n## Ingredients\n\n- 2 cups rice\n- 1 lb chicken\n\n## Steps\n\n\(steps)",
            framework: RecipeFramework.allCases[index % RecipeFramework.allCases.count]
        )
    }
    var open = 0
    func save(_ markdown: String, for id: UUID) { recipes[recipes.firstIndex { $0.id == id }!].markdown = markdown }
}

// the paper as the iPhone shows it: one view that every recipe goes through
struct Paper: View {
    let kitchen: Kitchen
    let pages: RecipePages
    var body: some View {
        let recipe = kitchen.recipes[kitchen.open]
        MarkdownRecipePreview(
            markdown: recipe.markdown, framework: recipe.framework, recipeID: recipe.id,
            onMarkdownChange: { kitchen.save($0, for: recipe.id) }
        )
        .environment(\.recipePages, pages)
    }
}

DispatchQueue.global().asyncAfter(deadline: .now() + 120) { fatalError("the page took too long") }
_ = NSApplication.shared
let kitchen = Kitchen()
let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSHostingView(rootView: Paper(kitchen: kitchen, pages: RecipePages(limit: 1)))
window.orderFrontRegardless()

func pages(in view: NSView) -> [RecipePreviewWebView] {
    (view as? RecipePreviewWebView).map { [$0] } ?? view.subviews.flatMap(pages)
}
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
func shownTitle() async -> String? {
    guard let page = pages(in: window.contentView!).first else { return nil }
    return try? await page.evaluateJavaScript("document.querySelector('h1')?.textContent ?? ''") as? String
}
func settle(_ what: String) async {
    for _ in 0..<500 {
        if await shownTitle() == kitchen.recipes[kitchen.open].title { return }
        await wait(10)
    }
    let title = await shownTitle() ?? "nothing"
    preconditionFailure("\(what): the page shows \(title), not \(kitchen.recipes[kitchen.open].title)")
}

await settle("the first recipe")
let page = pages(in: window.contentView!)[0], home = page.superview!
var moves = 0
let watch = page.observe(\.superview) { _, _ in moves += 1 }

// each text belongs to the recipe the page showed in the moment it was typed
var owners: [String: String] = [:]
for step in 0..<60 {
    let mark = "typed\(step)x"
    page.evaluateJavaScript("""
        (() => { const line = [...document.querySelectorAll('li')].find(e => e.isContentEditable); if (!line) return null;
          const r = document.createRange(); r.selectNodeContents(line); r.collapse(false);
          document.body.focus(); const s = getSelection(); s.removeAllRanges(); s.addRange(r);
          document.execCommand('insertText', false, ' \(mark)'); return document.querySelector('h1').textContent; })()
        """) { result, _ in if let title = result as? String { owners[mark] = title } }
    // the switch comes at any point from before the text is on the page to after it was posted
    await wait([0, 0, 4, 12, 30, 90, 400][step % 7])
    kitchen.open = (kitchen.open + 1 + step % 4) % kitchen.recipes.count
    if step % 5 == 0 { await wait(3); kitchen.open = (kitchen.open + 1) % kitchen.recipes.count }
    if step % 3 == 0 { await settle("step \(step)") }
}
await settle("the last recipe")
await wait(900)

precondition(owners.count > 50, "only \(owners.count) texts were typed")
for (mark, title) in owners {
    let holders = kitchen.recipes.filter { $0.markdown.contains(mark) }.map(\.title)
    precondition(holders == [title], "\(mark) was typed on \(title) and saved in \(holders)")
}
for recipe in kitchen.recipes {
    precondition(recipe.markdown.contains(recipe.title), "\(recipe.title) was replaced by another recipe")
    precondition(recipe.markdown.contains("of dish \(recipe.title.suffix(1))"), "\(recipe.title) has the steps of another recipe")
}
precondition(pages(in: window.contentView!).first === page && page.superview === home && moves == 0, "the web view moved")

// a web process that ends brings back the text as it is now, not as it was loaded
let last = kitchen.recipes[kitchen.open]
kitchen.save(last.markdown.replacingOccurrences(of: "Cook part 3 of", with: "Saved later, part 3 of"), for: last.id)
await settle("before the end")
page.navigationDelegate?.webViewWebContentProcessDidTerminate?(page)
func shownText() async -> String {
    let text = try? await page.evaluateJavaScript("document.body ? document.body.textContent : ''")
    return text as? String ?? "nothing"
}
for _ in 0..<300 {
    if await shownText().contains("Saved later") { break }
    await wait(10)
}
await settle("after the end")
let shown = await shownText()
precondition(shown.contains("Saved later"), "the page came back with old text: \(shown.suffix(900))")
print("\(owners.count) texts typed across switches are each in their own recipe, and the web view never moved")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Views/FrameworkBuildScreenLayout.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
