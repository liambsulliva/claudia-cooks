#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import WebKit

_ = NSApplication.shared

//* shows each chip in an annotated text as kind[text]
func marked(_ html: String) -> String {
    html.replacingOccurrences(
        of: #"<span class="rich-chip rich-chip--(\w+)" data-chip-kind="\1">([^<]*)</span>"#, with: "$1[$2]", options: .regularExpression
    )
}
func text(_ input: String, _ expected: String) {
    let result = marked(RecipeMarkdownRichChips.annotate("<p>\(input)</p>"))
    precondition(result == "<p>\(expected)</p>", "\(input) gave \(result)")
}
func whole(_ kind: String, _ samples: [String]) {
    for sample in samples {
        text(sample, "\(kind)[\(sample)]")
        text("Use \(sample), then (\(sample)) more.", "Use \(kind)[\(sample)], then (\(kind)[\(sample)]) more.")
    }
}
func untouched(_ html: String) {
    let result = RecipeMarkdownRichChips.annotate(html)
    precondition(result == html, "\(html) became \(result)")
}

whole("time", [
    "3 minutes", "15-20 min", "15–20 min", "15 - 20 min", "15 to 20 mins", "1 hour", "1.5 hours", "30 seconds", "45 sec",
    "2 hrs", "1 1/2 hours", "1½ hours", "1 to 1 1/2 hours", "30-minute", "2 or 3 minutes", "1 hour 30 minutes",
    "1 hr and 15 min", "2 minutes 30 seconds", "3 days", "15&ndash;20 minutes", "20&nbsp;minutes"
])
whole("temp", [
    "400°F", "180°C", "350-375°F", "350–375 °F", "165 F", "200 degrees C", "350 degrees F", "200 C", "63°C", "4°C", "-18°C",
    "350°F-375°F", "350°F to 375°F", "350 F to 375 F", "180-200 C", "350 degrees Fahrenheit", "90 Celsius", "400ºF", "200℃",
    "400&deg;F", "400&#176;F", "400&#xB0;F"
])
whole("measure", [
    "1 lb", "1/2 tsp", "1 1/2 cups", "1½ cups", "1 ½ cups", "½ cup", "2 tbsp", "250 g", "250g", "30 ml", "8 fl oz", "8 fl. oz",
    "12-inch", "1-inch", "2.5 cm", "3 cloves", "2 cans", "1 bunch", "1-1/2 cups", "1 to 1 1/2 cups", "1/4-1/2 tsp",
    "2 to 3 tbsp", "1,200 g", "9x13-inch", "9 x 13 inch", "2 x 400 g", "1 lb 4 oz", "1&frac12; cups", "1 L", "2 C", "1 1/2 c"
])

// neighbours stay apart and ingredient words stay outside
text("Bake at 400°F (200°C) for 20-25 minutes.", "Bake at temp[400°F] (temp[200°C]) for time[20-25 minutes].")
text("Bake at 400°F/200°C", "Bake at temp[400°F]/temp[200°C]")
text("2 cups flour", "measure[2 cups] flour")
text("1 (14 oz) can tomatoes", "1 (measure[14 oz]) can tomatoes")
text("2 15-ounce cans", "2 measure[15-ounce] cans")
text("Cut into 1-inch-thick slices", "Cut into measure[1-inch]-thick slices")
text("Protein: 32 g", "Protein: measure[32 g]")
text("2 cups rice &amp; 3 cloves garlic", "measure[2 cups] rice &amp; measure[3 cloves] garlic")

// a low number before C is cups, and one that could be either gets no chip
text("2 C flour", "measure[2 C] flour")
text("2 c flour", "measure[2 c] flour")
text("2-3 C stock", "measure[2-3 C] stock")
for plain in [
    "40 C water", "35-40 C water", "5 F", "Serves 4", "3 eggs", "2 large onions", "Step 2", "Calories: 520", "10 minced shallots",
    "2 canned plums", "3 gratings", "4 cupcakes", "2 dashi sheets", "1 in the pan", "350 degrees for a while", "350 for 20",
    "version 1.2.3 g", "abc12 g", "1,5 cups", "12 A&ntilde;ejo", "&#49; &#x32;", "5 &lt; 6", "minutes", "a few cups", ""
] {
    untouched("<p>\(plain)</p>")
}

// only paragraphs and lists get chips
let line = "Bake 2 cups at 400°F for 20 minutes"
for html in [
    line, "<h1>\(line)</h1>", "<h2>\(line)</h2>", "<h3>\(line)</h3>", "<div>\(line)</div>",
    "<p class=\"framework-label\">\(line)</p>", "<p><button>\(line)</button></p>",
    "<script>var a = '<p>\(line)</p>';</script>", "<style>/* <p>\(line)</p> */</style>", "<!-- <p>\(line)</p> -->",
    "<div class=\"scene\" data-mode=\"settled\"><p>\(line)</p><button data-name=\"2 cups\">\(line)</button></div>",
    "<div class='wide macro-chart'><ul><li>\(line)</li></ul></div>", RecipeFigure.html("Storage: \(line)"),
    "<figure><div><p>\(line)</p></div><ul><li>\(line)</li></ul></figure>",
    "<p title=\"2 cups > 1 cup\" data-x='20 minutes'>Plain</p>", "<p>Cut <img alt=\"2 cups\"> here</p>"
] {
    untouched(html)
}
let review = RecipeMarkdownDiffRenderer.markedHTML(from: "2 cups rice", to: "3 cups rice")
precondition(marked(review) == "<del>measure[2 cups]</del> <ins>measure[3 cups]</ins> rice", review)
let wrapped = "<li data-diff=\"replaced\" data-change-id=\"A\">\(review)</li>"
precondition(RecipeMarkdownRichChips.annotate(wrapped) == wrapped)
let chips = "Bake measure[2 cups] at temp[400°F] for time[20 minutes]"
precondition(marked(RecipeMarkdownRichChips.annotate("<h2>\(line)</h2>\n<ol>\n<li>\(line)</li>\n</ol><figure>\(line)</figure><p>\(line)</p>"))
    == "<h2>\(line)</h2>\n<ol>\n<li>\(chips)</li>\n</ol><figure>\(line)</figure><p>\(chips)</p>")
// an attribute's value is not its name, and a diff list's unchanged lines still count
text("<em title=\"data-diff\">2 cups</em>", "<em title=\"data-diff\">measure[2 cups]</em>")
precondition(marked(RecipeMarkdownRichChips.annotate(
    "<ol class=\"diff-list\"><li><span class=\"diff-marker\">1.</span>2 cups flour</li></ol>"
)) == "<ol class=\"diff-list\"><li><span class=\"diff-marker\">1.</span>measure[2 cups] flour</li></ol>")

// inline tags stay whole, so a match that crosses one is left alone
text("<strong>2 cups</strong> of <em>hot</em> stock", "<strong>measure[2 cups]</strong> of <em>hot</em> stock")
text("<s>3 cloves</s> <em><strong>15-20 min</strong></em>", "<s>measure[3 cloves]</s> <em><strong>time[15-20 min]</strong></em>")
untouched("<p><strong>15</strong> minutes</p>")
untouched("<p><strong>1</strong> 1/2 cups</p>")
untouched("<p>15-<em>20 min</em></p>")
text("Cook 5 min<br>2 cups", "Cook time[5 min]<br>measure[2 cups]")

// a page cut off mid-stream, a second pass and text outside ASCII all survive
for cut in ["<p>Stir <strong", "<p>Stir <em class=\"a", "<p>2 < 3 and", "<", "</", "<!--", "<script>2 cups", "</p></li>x", "&", "<p>&#"] {
    untouched(cut)
}
text("Jalapeño 🌶️ 2 cups crème 🍲", "Jalapeño 🌶️ measure[2 cups] crème 🍲")

let markdown = """
<p class="framework-label">SHEET PAN</p>

<h1 class="recipe-title" style="color: #336699">20-Minute Salmon at 400°F</h1>

Ready in 25 minutes, with 32 g protein & 1 "big" <3 squeeze.

Layers: Rice > Salmon > Lime

## Ingredients

- 1 1/2 cups rice
- 12 oz salmon, in 1-inch pieces
- 2 C stock
- 3 cloves garlic
- 1 lime

## Steps

1. Heat the oven to 400°F (200°C).
2. Roast 12-15 minutes, until it reaches 145°F inside.
3. Rest for 2 minutes 30 seconds.

\(RecipeFigure.html("Storage: Chill at 4°C for 3 days"))

"""
let plain = RecipeMarkdownDocument.bodyHTML(markdown: markdown, framework: .bowls, scene: .settled)
let rich = RecipeMarkdownRichChips.annotate(plain)
precondition(rich.components(separatedBy: "rich-chip ").count - 1 == 12, rich)
precondition(RecipeMarkdownRichChips.annotate(rich) == rich)
let clock = ContinuousClock()
let spent = clock.measure { for _ in 0..<20 { _ = RecipeMarkdownRichChips.annotate(plain) } } / 20

let css = RecipeMarkdownRichChips.stylesheet
precondition(css.components(separatedBy: "url(\"data:image/svg+xml;base64,").count == 4 && !css.contains("http") && !css.contains("</"))
precondition(css.components(separatedBy: "content: \"\";").count == css.components(separatedBy: "content:").count)

final class Inbox: NSObject, WKScriptMessageHandler {
    var saved: String?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        saved = message.body as? String
    }
}
let inbox = Inbox()
let configuration = WKWebViewConfiguration()
configuration.userContentController.add(inbox, name: "markdownChange")
let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 452, height: 620), configuration: configuration)
let page = RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, scene: .settled)
view.loadHTMLString(page.replacingOccurrences(of: "</style>", with: css + "</style>"), baseURL: nil)
for _ in 0..<500 {
    if try await view.evaluateJavaScript("!!window.claudiaUpdateBody && document.readyState === 'complete'") as? Bool == true { break }
    try await Task.sleep(for: .milliseconds(20))
}

func show(_ body: String) async throws {
    let shown = try await view.evaluateJavaScript(
        RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: body, isInteractive: true, scroll: .top)!
    )
    precondition(shown as? Bool == true)
}
//* returns the markdown the page saves after an edit
func saved(after script: String = "") async throws -> String {
    inbox.saved = nil
    _ = try await view.evaluateJavaScript("\(script); document.body.dispatchEvent(new Event('input')); true")
    for _ in 0..<200 where inbox.saved == nil { try await Task.sleep(for: .milliseconds(10)) }
    return inbox.saved!
}
func pageText() async throws -> String {
    let text = try await view.evaluateJavaScript("document.getElementById('claudia-content').innerText")
    return text as? String ?? String(describing: text)
}
func check(_ script: String) async throws {
    let result = try await view.evaluateJavaScript(script)
    precondition(result as? Bool == true, String(describing: result))
}

try await show(plain)
let before = try await saved()
let shownText = try await pageText()
for width in [155, 320, 452] {
    try await check("document.body.style.width = '\(width)px'; true")
    try await show(rich)
    let after = try await saved()
    precondition(after == before, "\(width)px saved\n\(after)\nnot\n\(before)")
    try await check("""
        (() => {
            const chips = Array.from(document.querySelectorAll('.rich-chip'));
            if (chips.length !== 12 || document.querySelector('.rich-chip .rich-chip, .rich-chip *')) return 'wrong chips';
            for (const chip of chips) {
                const box = chip.getBoundingClientRect(), style = getComputedStyle(chip), icon = getComputedStyle(chip, '::before');
                if (chip.innerText !== chip.textContent) return 'extra text in ' + chip.innerText;
                if (icon.content !== '""' || !icon.backgroundImage.startsWith('url("data:') || !parseFloat(icon.width)) return 'no icon';
                if (!chip.isContentEditable || style.fontVariantNumeric !== 'tabular-nums') return 'wrong style';
                if (box.right > chip.closest('p, li').getBoundingClientRect().right + 1) return 'overflows ' + chip.innerText;
            }
            return true;
        })()
        """)
}
let richText = try await pageText()
precondition(richText == shownText, richText)
try await check("""
    (() => {
        const target = document.querySelector('.rich-chip--time');
        let clicks = 0;
        function count() { clicks++; }
        target.addEventListener('click', count);
        function touch(type, x = 10) {
            const event = new Event(type, { bubbles: true, cancelable: true });
            const point = { identifier: 1, clientX: x, clientY: 10 };
            event.touches = type === 'touchend' ? [] : [point];
            event.changedTouches = [point];
            return target.dispatchEvent(event);
        }
        touch('touchstart');
        if (touch('touchend', 11) || clicks !== 1) return 'a tap must replace the delayed click';
        touch('touchstart');
        touch('touchmove', 30);
        if (!touch('touchend') || clicks !== 1) return 'a drag opened the chip';
        touch('touchstart');
        touch('touchcancel');
        if (!touch('touchend') || clicks !== 1) return 'a cancelled touch opened the chip';
        target.removeEventListener('click', count);
        return true;
    })()
    """)
try await check("""
    (() => {
        const lines = Array.from(document.querySelectorAll('li'));
        const height = item => item.getBoundingClientRect().height;
        const bare = lines.find(item => item.innerText === '1 lime');
        const chip = lines.find(item => item.innerText === '1 1/2 cups rice');
        return Math.abs(height(chip) - height(bare)) < 1 || 'a chip makes its line taller, ' + height(chip) + ' over ' + height(bare);
    })()
    """)
try await check("new Set(Array.from(document.querySelectorAll('.rich-chip'), chip => getComputedStyle(chip).color)).size === 3")

// only a chip marked as new animates, it can resume part way, and its text saves as usual meanwhile
precondition(css.contains("@media (prefers-reduced-motion: reduce) {\n    .rich-chip:is(.is-entering, .is-updating), .rich-chip.is-updating::after { animation: none; }"), css)
try await check("""
    (() => {
        const chips = Array.from(document.querySelectorAll('.rich-chip[data-chip-kind]'));
        const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
        const running = () => document.getAnimations().filter(a => a.animationName === 'rich-chip-enter');
        if (chips.length !== 12 || running().length) return 'animates without the class';
        const last = chips.at(-1);
        last.style.setProperty('--chip-delay', '-110ms');
        last.classList.add('is-entering');
        const entering = running();
        if (reduced) return entering.length === 0 || 'ignores Reduce Motion';
        if (entering.length !== 1 || entering[0].effect.target !== last) return 'wrong chips animate';
        const opacity = parseFloat(getComputedStyle(last).opacity);
        if (!(opacity > 0 && opacity < 1)) return 'does not resume part way, ' + opacity;
        if (last.innerText !== last.textContent) return 'loses text while entering';
        entering[0].finish();
        const style = getComputedStyle(last);
        return style.opacity === '1' && style.transform === 'none' || 'does not settle';
    })()
    """)

// a chip marked as updated hides its number under a bar, then shows it, and nothing on the page moves
try await check("""
    (() => {
        const chips = Array.from(document.querySelectorAll('.rich-chip'));
        const boxes = () => JSON.stringify(Array.from(document.querySelectorAll('#claudia-content :is(p, li, h2, .rich-chip)'),
            item => { const box = item.getBoundingClientRect(); return [box.x, box.y, box.width, box.height]; }));
        chips.forEach(chip => chip.classList.remove('is-entering'));
        const settled = boxes();
        const chip = chips[2], color = getComputedStyle(chip).color;
        const look = delay => {
            chip.classList.remove('is-updating');
            chip.style.setProperty('--chip-delay', delay + 'ms');
            chip.getBoundingClientRect();
            chip.classList.add('is-updating');
            return { color: getComputedStyle(chip).color, bar: parseFloat(getComputedStyle(chip, '::after').opacity), boxes: boxes() };
        };
        const early = look(-60), late = look(-250), done = look(-400);
        const bar = getComputedStyle(chip, '::after');
        if ([early, late, done].some(state => state.boxes !== settled)) return 'moves the page';
        if (bar.position !== 'absolute' || bar.content !== '""' || chip.innerText !== chip.textContent) return 'bar takes room or adds text';
        if (done.color !== color || done.bar !== 0) return 'does not settle ' + JSON.stringify(done);
        if (matchMedia('(prefers-reduced-motion: reduce)').matches)
            return early.color === color && early.bar === 0 || 'ignores Reduce Motion';
        if (early.color !== 'rgba(0, 0, 0, 0)' || early.bar !== 1) return 'shows the number under the bar ' + early.color + early.bar;
        if (late.color === color || late.color === early.color || !(late.bar > 0 && late.bar < 1)) return 'does not fade ' + late.color + late.bar;
        chip.classList.remove('is-updating');
        return true;
    })()
    """)

// typing inside a chip and after one saves as plain text, and so does deleting one
func caret(_ text: String, _ offset: String) -> String {
    """
    document.body.focus();
    var node = Array.from(document.querySelectorAll('.rich-chip')).find(chip => chip.textContent === '\(text)').firstChild;
    getSelection().setBaseAndExtent(node, \(offset));
    """
}
let typed = try await saved(after: caret("3 cloves", "0, node, 1") + "document.execCommand('insertText', false, '4')")
precondition(typed == before.replacingOccurrences(of: "3 cloves", with: "4 cloves"), typed)
let extended = try await saved(after: caret("12 oz", "5, node, 5") + "document.execCommand('insertText', false, ' wild')")
precondition(extended.contains("- 12 oz wild salmon, in 1-inch pieces"), extended)
let deleted = try await saved(after: caret("2 C", "0, node, 3") + "document.execCommand('delete')")
precondition(deleted.contains("- stock\n"), deleted)

print("Times, temperatures and amounts each become one chip, and reviews keep their chips")
print("WebKit saves the same markdown with chips as without, at three paper widths and after typing in them")
print("One pass over a \(plain.utf8.count) byte body took \(spent) without optimization")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift Services/RecipeMarkdownRenderer.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
