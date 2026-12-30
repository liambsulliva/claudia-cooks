#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import WebKit

func expect<Value: Equatable>(_ value: Value, _ expected: Value, _ what: String) {
    precondition(value == expected, "\(what) gave \(value), not \(expected)")
}
func count(_ needle: String, in text: String) -> Int { text.components(separatedBy: needle).count - 1 }

_ = NSApplication.shared
let images = ["chicken", "rice", "olive oil", "garlic", "house blend"].map(IngredientIcon.name).reduce(into: Set<String>()) { $0.insert($1) }.map { asset in
    let image = NSImage(contentsOfFile: "Assets.xcassets/FoodIcons/\(asset).imageset/\(asset).svg")!
    precondition(image.setName(asset))
    return image
}

// MARK: - The body's HTML

let nutrition = "## Nutrition\n\n- Servings: 4\n- Calories: 520 kcal\n- Protein: 38 g\n- Carbs: 42 g\n- Fat: 22 g"
func paper(
    ingredients: [String] = ["1 lb boneless chicken thighs", "2 cups rice", "2 tbsp olive oil", "3 cloves garlic, minced", "1 tsp house blend"],
    steps: [String] = ["Heat the oil for 2 minutes.", "Cook to 165°F.", "Serve."],
    nutrition: String = nutrition
) -> String {
    """
    <p class="framework-label">BOWLS</p>

    <h1 class="recipe-title" style="color: \(RecipeFramework.bowls.htmlAccentHex)">Chicken Bowl</h1>

    Dinner in 30 minutes.

    ## Ingredients

    \(ingredients.map { "- \($0)" }.joined(separator: "\n"))

    ## Steps

    \(steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"))
    """ + (nutrition.isEmpty ? "" : "\n\n" + nutrition)
}
func body(_ markdown: String) -> String { RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: .bowls) }

let plain = paper()
let html = body(plain)
precondition(!html.contains("<h2>Nutrition") && !html.contains("<li>Calories") && !html.contains("macro-anchor"), html)
precondition(html.range(of: "<figure class=\"macro-chart\"")!.lowerBound < html.range(of: "<h2>Ingredients")!.lowerBound)
precondition(html.contains("data-nutrition=\"\(nutrition.replacingOccurrences(of: "\n", with: "&#10;"))\""), html)
// 152, 168 and 198 kcal of 518
for part in [">520</b>", ">38 g</b>", ">42 g</b>", ">22 g</b>", ">29%<", ">33%<", ">38%<", ">Per serving<", ">Estimated<"] { precondition(html.contains(part), part) }
for (category, share) in [(IngredientCategory.protein, 29.344), (.carbs, 32.432), (.fats, 38.224)] {
    precondition(html.contains("stroke=\"\(category.htmlAccentHex)\"") && html.contains("--share: \(share)\""), html)
}

// any one number draws a chart, and a section without one or a recipe without ingredients keeps its text
func chart(_ lines: String...) -> String { body(paper(nutrition: "## Nutrition\n\n" + lines.joined(separator: "\n"))) }
precondition(chart("- Calories: 1,200 kcal").contains(">1200</b>") && !chart("- Calories: 1,200 kcal").contains("macro-slice\""))
precondition(chart("- *Protein*: **32.4 g** (28%)").contains("--share: 100.0") && chart("- Protein: 32.4 g").contains(">32 g</b>"))
precondition(chart("- Protein: 10 g", "- Fiber: 8 g <b>").contains("<div class=\"macro-note\">Fiber: 8 g &lt;b&gt;</div>"))
precondition(chart("- Fat: 0 g").contains(">0 g</b>") && !chart("- Fat: 0 g").contains("%<"))
let onlyCount = chart("- Servings: 4")
precondition(onlyCount.contains("class=\"macro-chart\" hidden") && !onlyCount.contains("<h2>Nutrition"), onlyCount)
precondition(!html.lowercased().contains("serves") && !onlyCount.lowercased().contains("serves"), onlyCount)
precondition(chart("- Servings: 4", "- Fiber: 8 g").contains("<h2>Nutrition") && chart("Not worked out yet.").contains("<h2>Nutrition"))
precondition(body(nutrition).contains("<h2>Nutrition") && !body(nutrition).contains("macro-chart"))

// each ingredient line starts with its food's icon, and no other list does
expect(count("class=\"ingredient-bullet-icon\"", in: html), 5, "icons")
expect(count("background-image: url(&quot;data:image/png;base64,", in: html), 5, "icon images")
precondition(html.contains("data-name=\"Boneless chicken thighs\" data-category=\"protein\""), html)
precondition(html.contains("data-name=\"Garlic\" data-category=\"aromatics\"") && html.contains("data-name=\"House blend\" contenteditable"), html)
let chickenIcon = html.components(separatedBy: "Boneless chicken thighs\" style=\"")[1].prefix(400)
precondition(body(paper(ingredients: ["1 lb chicken"])).contains(chickenIcon), "the thighs lost the chicken icon")
precondition(body("## *Ingredients*\n\n- **1 cup** rice\n\n## Tips\n\n- Rice").components(separatedBy: "ingredient-bullet-icon").count == 2)

// italic, bold and struck ingredients read as plain names
expect(RecipeMarkdownIngredientsParser.ingredients(from: "## *Ingredients*\n\n- *1 cup* **white** ~~rice~~\n- ***5\\*3*** oats\n"),
       ["1 cup white rice", "5*3 oats"], "formatted ingredients")

// MARK: - The page

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 90) { fatalError("the page took too long") }
var posts: [String] = []
var inspected: [(name: String, category: IngredientCategory?)] = []
let coordinator = MarkdownRecipePreview.Coordinator(
    onMarkdownChange: { posts.append($0) }, onAcceptPendingChange: nil, onDenyPendingChange: nil,
    onInspectIngredient: { inspected.append(($0, $1)) }
)
let view = RecipePreviewWebView(messageHandler: coordinator)
view.frame = CGRect(x: 0, y: 0, width: 400, height: 560)
view.navigationDelegate = coordinator

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}
func literal(_ text: String) -> String {
    String(data: try! JSONSerialization.data(withJSONObject: [text]), encoding: .utf8)!.dropFirst().dropLast().description
}
func check(_ script: String, _ what: String) async {
    let result = try? await view.evaluateJavaScript("(function() { \(script) })()")
    precondition(result as? Bool == true, "\(what): \(String(describing: result))")
}
func swap(_ markdown: String, isInteractive: Bool = true, drawChart: Bool = false) -> String {
    "window.claudiaUpdateBody(\(literal(body(markdown))), \(isInteractive), 'top', \(drawChart));"
}
func show(_ markdown: String) async {
    await check(swap(markdown) + swap(markdown) + "return true;", "showing a recipe")
    posts = []
}
func saved(_ what: String, after script: String = "") async -> String {
    posts = []
    await check("\(script); document.body.dispatchEvent(new Event('input')); return true;", what)
    await until("\(what) saves") { !posts.isEmpty }
    return posts.last!
}
let moving = "document.querySelectorAll('.is-entering, .is-updating').length"

view.loadHTMLString(RecipeMarkdownDocument.html(markdown: plain, framework: .bowls), baseURL: nil)
await until("the page loads") { coordinator.isDocumentLoaded }
await check("document.body.spellcheck = false; return \(moving) === 0 && document.getAnimations().length === 0;", "a saved recipe opens still")
await check("\(swap(plain)) return \(moving) === 0;", "the same recipe again moves nothing")

// the chart stays beside the list, and the icons between the bullets and the text, at every width
for width in [155, 320, 452, 820] {
    await check("""
        document.body.style.width = '\(width)px';
        var box = function(target) { return target.getBoundingClientRect(); };
        var chart = document.querySelector('.macro-chart'), page = box(document.getElementById('claudia-content'));
        var heading = document.querySelector('h2'), items = Array.from(document.querySelectorAll('ul li'));
        var frame = box(chart);
        if (frame.right > page.right + .5 || frame.left < page.left - .5 || chart.scrollWidth > chart.clientWidth) return 'the chart leaves the page';
        if (\(width) > 300 && (Math.abs(frame.right - page.right) > 1 || Math.abs(frame.top - box(heading).top) > 8)) return 'the chart is not at the top right';
        if (document.body.scrollWidth > document.body.clientWidth) return 'the page scrolls sideways';
        var range = document.createRange();
        var texts = [heading].concat(Array.from(document.querySelectorAll('li')));
        for (var line of texts) {
            range.selectNodeContents(line);
            for (var rect of range.getClientRects()) {
                if (rect.width && rect.right > frame.left + .5 && rect.left < frame.right - .5 && rect.bottom > frame.top + .5 && rect.top < frame.bottom - .5)
                    return line.textContent + ' runs under the chart';
            }
        }
        for (var item of items) {
            var icon = box(item.firstChild);
            range.selectNodeContents(item);
            range.setStartAfter(item.firstChild);
            var text = range.getClientRects()[0], rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
            if (Math.abs(icon.width - 1.2 * rem) > .5 || icon.width !== icon.height || icon.width > 17.7) return 'icon is ' + icon.width;
            if (icon.left < box(item).left - .5 || (icon.right > text.left && icon.bottom > text.top && icon.top < text.bottom)) return 'icon is out of place';
            if (item.textContent !== item.innerText.trim()) return 'icon adds text';
        }
        return true;
        """, "\(width) px")
}
await check("""
    document.body.style.width = '';
    var item = document.querySelectorAll('ul li')[4], tall = item.getBoundingClientRect().height;
    item.firstChild.style.display = 'none';
    var short = item.getBoundingClientRect().height;
    item.firstChild.style.display = '';
    return Math.abs(tall - short) < .6 || tall + ' over ' + short;
    """, "an icon keeps its line's height")
// the dash of each slice is its share, less the gap
await check("""
    var dashes = Array.from(document.querySelectorAll('.macro-slice'), function(slice) { return parseFloat(getComputedStyle(slice).strokeDasharray); });
    return [28.544, 31.632, 37.424].every(function(dash, index) { return Math.abs(dashes[index] - dash) < .01; }) || dashes.join();
    """, "slices")

// a click on an icon opens its ingredient
await check("document.querySelectorAll('.ingredient-bullet-icon').forEach(function(icon) { icon.click(); }); return true;", "clicking icons")
await until("the icons answer") { inspected.count == 5 }
precondition(inspected[0] == ("Boneless chicken thighs", .protein) && inspected[4].name == "House blend" && inspected[4].category == nil, "\(inspected)")

// MARK: - Saving

// the section comes back as it was and where it was
let odd = "## Macros\n\n* Calories:  520 kcal\n- **Protein**: 38 g\n- Fiber: 8 g \"raw\" & <b>"
for markdown in [
    plain, paper(nutrition: ""), paper(nutrition: odd), paper(nutrition: nutrition + "\n\n## Notes\n\nKeep it warm."),
    plain.replacingOccurrences(of: "## Ingredients", with: "\(nutrition)\n\n## Ingredients").replacingOccurrences(of: "Serve.\n\n\(nutrition)", with: "Serve.")
] {
    await show(markdown)
    expect(await saved("a recipe"), markdown, "saving")
}

func caret(_ selector: String, atEnd: Bool) -> String {
    """
    var range = document.createRange();
    range.selectNodeContents(document.querySelector('\(selector)'));
    range.collapse(\(!atEnd));
    document.body.focus();
    getSelection().removeAllRanges();
    getSelection().addRange(range);
    """
}
await show(plain)
expect(await saved("typing", after: caret("ul li:nth-child(2)", atEnd: true) + "document.execCommand('insertText', false, ', rinsed')"),
       plain.replacingOccurrences(of: "2 cups rice", with: "2 cups rice, rinsed"), "typing after an icon")
expect(await saved("a new line", after: "document.execCommand('insertParagraph'); document.execCommand('insertText', false, '1 lime')"),
       plain.replacingOccurrences(of: "2 cups rice", with: "2 cups rice, rinsed\n- 1 lime"), "a new line")
await show(plain)
let deleted = await saved("deleting", after: caret("h2", atEnd: false) + "document.execCommand('delete'); document.execCommand('delete')")
precondition(deleted.contains(nutrition), "backspace at the heading lost the numbers: \(deleted)")

// MARK: - Motion

// the page's clock only moves when told to from here on, so every delay is exact
await check("window.clock = performance.now(); performance.now = function() { return clock; }; return true;", "the clock")
func motion(_ what: String, from old: String, to new: String, streaming: Bool = false, _ script: String) async {
    await check("\(swap(plain, isInteractive: !streaming)) return true;", "a first page")
    await check("""
        var update = window.claudiaUpdateBody;
        function show(html) { update(html, \(!streaming), 'top'); }
        function names(list) { return Array.from(document.querySelectorAll(list), function(item) { return item.textContent || item.dataset.name || item.className; }).join('|'); }
        function delays(list) { return Array.from(document.querySelectorAll(list), function(item) { return item.style.getPropertyValue('--chip-delay'); }).join(); }
        var before = \(literal(body(old))), after = \(literal(body(new)));
        // a minute passes between two swaps, so nothing from the first page is still moving
        show(before); clock += 60000; show(before); clock += 60000;
        if (\(moving)) return 'moves before the change';
        if (matchMedia('(prefers-reduced-motion: reduce)').matches) { show(after); return \(moving) === 0; }
        \(script)
        """, what)
}
let short = paper(ingredients: ["1 lb chicken"], steps: ["Heat"], nutrition: "")
let grown = paper(ingredients: ["1 lb chicken", "2 cups rice"], steps: ["Heat"], nutrition: "")
await motion("a streamed line", from: short, to: grown, streaming: true, """
    show(after);
    if (names('.is-entering') !== 'Rice|2 cups' || \(moving) !== 2) return names('.is-entering, .is-updating');
    if (delays('.is-entering') !== '0ms,0ms') return delays('.is-entering');
    var chips = Array.from(document.querySelectorAll('.is-entering'));
    var started = document.getAnimations().filter(function(a) { return a.animationName === 'rich-chip-enter'; });
    clock += 110;
    show(after);
    if (!chips.every(function(chip) { return chip.isConnected; })) return 'rebuilds a line that is the same';
    if (delays('.is-entering') !== '0ms,0ms') return 'restarts ' + delays('.is-entering');
    var running = document.getAnimations().filter(function(a) { return a.animationName === 'rich-chip-enter'; });
    if (started.length !== 2 || running.length !== 2 || !running.every(function(a) { return started.includes(a); })) return 'starts the animation again';
    return true;
    """)
try await Task.sleep(for: .milliseconds(500))
await check("return \(moving) === 0 || 'goes on too long';", "a streamed line comes to rest")
await motion("an amount that grows as it streams", from: grown, to: grown.replacingOccurrences(of: "1 lb ", with: "1 lbs "), streaming: true,
             "show(after); return \(moving) === 0 || names('.is-updating');")
await motion("a unit switch", from: plain, to: plain.replacingOccurrences(of: "2 cups rice", with: "470 ml rice").replacingOccurrences(of: "165°F", with: "74°C"), """
    show(after);
    if (names('.is-updating') !== '470 ml|74°C' || \(moving) !== 2) return names('.is-entering, .is-updating');
    var chip = document.querySelector('.is-updating');
    if (getComputedStyle(chip).color !== 'rgba(0, 0, 0, 0)' || getComputedStyle(chip, '::after').opacity !== '1') return 'no skeleton';
    clock += 90;
    show(after);
    return delays('.is-updating') === '-90ms,-90ms' || delays('.is-updating');
    """)
// a line put first moves the others down without flashing them
await motion("an added line", from: grown, to: paper(ingredients: ["3 cloves garlic", "1 lb chicken", "2 cups rice"], steps: ["Heat"], nutrition: ""),
             "show(after); return names('.is-entering') === 'Garlic|3 cloves' && \(moving) === 2 || names('.is-entering, .is-updating');")

await motion("typing nutrition", from: paper(nutrition: ""), to: plain, """
    show(after);
    return !document.querySelector('.macro-chart.is-entering');
    """)
let changed = plain.replacingOccurrences(of: "Protein: 38 g", with: "Protein: 60 g").replacingOccurrences(of: "520", with: "610")
await motion("the first chart", from: paper(nutrition: ""), to: plain, streaming: true, """
    update(after, false, 'top', true);
    var chart = document.querySelector('.macro-chart.is-entering');
    if (!chart || \(moving) !== 1) return names('.is-entering, .is-updating');
    var dash = function(index) { return parseFloat(getComputedStyle(document.querySelectorAll('.macro-slice')[index]).strokeDasharray); };
    if (dash(0) !== 0 || dash(2) !== 0) return 'slices start at ' + dash(0);
    clock += 300;
    show(after);
    if (delays('.is-entering') !== '-300ms') return delays('.is-entering');
    return dash(0) > 0 && dash(2) < 37 || 'no sweep ' + dash(0) + ' ' + dash(2);
    """)
await motion("new numbers in the chart", from: plain, to: changed, """
    show(after);
    if (names('.macro-value.is-updating') !== '610|60 g|39%|28%|33%') return names('.macro-value.is-updating');
    if (names('.rich-chip.is-updating, .is-entering')) return 'moves the rest';
    var slice = document.querySelector('.macro-chart.is-updating .macro-slice');
    var share = function() { return parseFloat(getComputedStyle(slice).getPropertyValue('--share')); };
    if (Math.abs(share() - 29.344) > .01) return 'starts at ' + share();
    clock += 200;
    show(after);
    slice = document.querySelector('.macro-chart.is-updating .macro-slice');
    return document.querySelector('.macro-chart').style.getPropertyValue('--chip-delay') === '-200ms' && share() > 29.4 && share() < 39 || 'resumes at ' + share();
    """)

var review = RecipeEditPendingDiff(recipe: RecipeMarkdownRecipeParser.parse(plain, framework: .bowls)!)
review.merge(RecipeEditToolCallApplier.apply(
    [RecipeEditToolCall(name: "replace_step", arguments: RecipeEditToolArguments(index: 2, to: "Cook to 170°F."))], to: review.acceptedRecipe
).changes)
let diff = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true)
await motion("a review", from: plain, to: plain.replacingOccurrences(of: "165°F", with: "170°F"), """
    show(\(literal(diff)));
    if (!document.querySelector('del .rich-chip') || !document.querySelector('ins .rich-chip')
        || !document.querySelector('.ingredient-bullet-icon') || !document.querySelector('.macro-ring')) return 'missing review markup';
    if (\(moving)) return 'a review moves';
    show(after);
    return names('.is-updating') === '170°F' && \(moving) === 1 || names('.is-entering, .is-updating');
    """)

review.merge(RecipeEditToolCallApplier.apply([
    RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(
        macros: RecipeMacros(servings: 4, calories: 610, proteinGrams: 60, carbsGrams: 42, fatGrams: 22)
    ))
], to: review.proposedRecipe).changes)
let marked = RecipeMarkdownDiffRenderer.body(
    pendingDiff: review, framework: .bowls, isReviewEnabled: true,
    markdown: plain.replacingOccurrences(of: "2 cups rice", with: "2 cups **rice**")
)
precondition(marked.contains("</span> <strong>rice</strong>"))
await check("""
    window.claudiaUpdateBody(\(literal(marked)), false, 'top');
    var row = document.querySelectorAll('.macro-row')[2], slice = document.querySelectorAll('.macro-slice')[2];
    for (var item of [row.lastChild, slice]) {
        item.dispatchEvent(new PointerEvent('pointerover', { bubbles: true }));
        if (!row.matches('.is-focused') || !slice.matches('.is-focused') || document.querySelectorAll('.macro-row.is-dimmed').length !== 2) return 'isolation';
        item.dispatchEvent(new PointerEvent('pointerout', { bubbles: true }));
        if (document.querySelector('.is-dimmed, .is-focused')) return 'hover stuck';
    }
    return document.querySelector('.macro-energy del').textContent === '520'
        && document.querySelector('.macro-energy ins').textContent === '610'
        && document.querySelector('.macro-chart [data-review=accept]') !== null;
    """, "reviewing the chart")
if ProcessInfo.processInfo.environment["PAPER_SNAPSHOTS"] != nil {
    for dark in [false, true] {
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for hover in [false, true] {
            await check("""
                document.querySelectorAll('.macro-row')[2].dispatchEvent(new PointerEvent('\(hover ? "pointerover" : "pointerout")', { bubbles: true }));
                document.getAnimations().forEach(animation => animation.finish());
                var opacity = \(hover ? "0.55" : "1");
                return ['.macro-row', '.macro-slice'].every(selector => {
                    var parts = document.querySelectorAll(selector);
                    return Number(getComputedStyle(parts[0]).opacity) === opacity && getComputedStyle(parts[2]).opacity === '1';
                });
                """, "hover")
            try await Task.sleep(for: .milliseconds(700))
            let image = try await view.takeSnapshot(configuration: nil)
            let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            try png.write(to: URL(fileURLWithPath: "../paper-\(dark)-\(hover).png"))
        }
    }
}

// a recipe with only a serving count saves it back, and a redraw keeps it
let counted = paper(nutrition: "## Nutrition\n\n- Servings: 4")
await show(counted)
await check("var chart = document.querySelector('.macro-chart'); return chart.textContent === '' && chart.getClientRects().length === 0;", "only a serving count")
expect(await saved("a page with only a serving count"), counted, "saving only a serving count")
expect(RecipeMarkdownRecipeParser.parse(posts.last!, framework: .bowls)!.macros, RecipeMacros(servings: 4), "the saved serving count")
await show(posts.last!)
await check("return document.querySelector('.macro-chart').getClientRects().length === 0;", "the count after a redraw")

// the classes come off once the motion is over, and saving meanwhile adds nothing
await check("\(swap(paper(nutrition: ""))) \(swap(changed, drawChart: true)) return \(moving) > 0 || matchMedia('(prefers-reduced-motion: reduce)').matches;", "a chart to settle")
expect(await saved("a moving page"), changed, "saving a moving page")
for _ in 0..<200 where (try? await view.evaluateJavaScript(moving)) as? Int != 0 { try? await Task.sleep(for: .milliseconds(10)) }
await check("return \(moving) === 0 && !document.querySelector('[style*=\"--chip-delay\"]');", "settling")
coordinator.isDocumentLoaded = false
let generated = RecipeMarkdownDocument.html(markdown: plain, framework: .bowls, drawChart: true)
view.loadHTMLString(generated, baseURL: nil)
await until("the generated recipe loads") { coordinator.isDocumentLoaded }
await check("""
    var chart = document.querySelector('.macro-chart');
    return matchMedia('(prefers-reduced-motion: reduce)').matches
        ? !chart.claudiaMotion
        : chart.claudiaMotion?.mode === 'entering';
    """, "a generated recipe in a fresh web view")
let styles = RecipeMarkdownDocument.html(markdown: plain, framework: .bowls)
precondition(count("@media (prefers-reduced-motion: reduce)", in: styles) >= 4 && !styles.contains("http"))

print("The chart sits beside the ingredients at four widths, and Nutrition saves back as it was and where it was")
print("Each ingredient has an icon that opens it, and typing, new lines and deletes save no extra text")
print("New chips, icons and the chart enter once, resume part way, and flash only the numbers that changed")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
