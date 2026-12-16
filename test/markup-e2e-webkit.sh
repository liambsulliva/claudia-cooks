#!/bin/sh
set -eu
. "$(dirname "$0")/lib/webkit/run-page.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
@testable import ClaudiaCore

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 600) { fatalError("the page took too long") }

let title = "<h1 class=\"recipe-title\" style=\"color: \(RecipeFramework.bowls.htmlAccentHex)\">Chicken Bowl</h1>"
let head = "<p class=\"framework-label\">BOWLS</p>\n\n\(title)"
let recipe = """
\(head)

A **quick** dinner for *two people*, ready in 20 minutes.

Serve it warm.

Plain words here.

## Ingredients

- 2 cups rice
- 1 lb chicken
- some ~~salt~~ pepper

## Steps

1. Heat the oven to 400°F.
2. Cook the chicken for 10 minutes.
3. Rest, then slice.

### Later

Chill overnight.
"""

let page = PaperPage()
let mirror = PaperPage()
await page.load()
await mirror.load()

func start(_ markdown: String = recipe) async { await page.open(markdown) }

//* the properties every edit keeps, whatever it did
func check(_ what: String, keepsTitle: Bool = true, keepsLetters: PageText? = nil, excuses: Set<String> = [], ignoresSplitWords: Bool = false) async {
    let shown = await page.read()
    let saved = page.markdown
    await mirror.open(saved)
    let drawn = await mirror.read()
    if let change = shown.difference(fromDrawn: drawn, ignoringChipsOn: excuses, ignoresSplitWords: ignoresSplitWords) {
        Check.that(false, "\(what): the page and the saved text drawn again differ\(change)")
    } else {
        Check.that(true, "")
    }
    let again = await mirror.resave()
    Check.that(again == saved, "\(what): drawn and saved again\(lineChanges(again, saved))")
    if keepsTitle {
        Check.equal(shown.title, "Chicken Bowl", "\(what): the title")
        Check.that(saved.hasPrefix(head), "\(what): the saved title and label in \(saved.prefix(200))")
    }
    if let keepsLetters { Check.equal(shown.letters, keepsLetters.letters, "\(what): the letters") }
    for error in await page.errors() + mirror.errors() { Check.that(false, "\(what): the page threw \(error)") }
}

//* steps back over the last edit and forward again
func checkUndo(_ what: String, from before: String, to after: String) async {
    guard before != after else { return Check.that(!page.canUndo, "\(what): an undo step for nothing") }
    let undone = await page.undo()
    Check.that(undone == before, "\(what): undo\(lineChanges(undone, before))")
    let drawn = await page.resave()
    Check.that(drawn == before, "\(what): the page after undo\(lineChanges(drawn, before))")
    if page.canRedo {
        let redone = await page.undo(isRedo: true)
        Check.that(redone == after, "\(what): redo\(lineChanges(redone, after))")
    } else {
        Check.that(false, "\(what): no redo")
    }
}

await start()
Check.equal(await page.resave(), recipe, "the recipe as first saved")
await check("the recipe as drawn")

// MARK: - Text that looks like markup

// a recipe's own text survives a save by the page and a redraw, whatever it looks like
for text in [
    "2. cups are enough", "2) cups", "2024. A year", "Layers: Rice > Chicken", "[x] done", "-", "=== a rule", "= one", "- a dash", "+ a plus", "# a hash", "## two", "---",
    "a <b>bold</b> word", "<b>bold</b> first", "salt &amp; pepper", "salt & pepper", "&deg; and &#176;", #"C:\n and \* too"#, "5 < 6 > 4", "a ~~b~~ **c**", "<!-- a note",
    "1.5 cups", ".5 cup", "<z> and </p>"
] {
    let written = GeneratedRecipe(
        title: "Chicken Bowl", summary: text, macros: nil, ingredients: ["2 cups rice", text], steps: [text, "Serve."], tips: [text]
    )
    let markdown = RecipeMarkdownRenderer.render(recipe: written, framework: .bowls)
    let read = RecipeMarkdownRecipeParser.parse(markdown, framework: .bowls)
    await start(markdown)
    let drawn = await page.read()
    Check.equal(drawn.lines.filter { $0.text == text }.map(\.tag), ["p", "ul", "ol", "ul"], "\(text): the lines that show it")
    let saved = await page.resave()
    await check("\(text) saved by the page", keepsLetters: drawn)
    Check.equal(outline(RecipeMarkdownRecipeParser.parse(saved, framework: .bowls)), outline(read), "\(text): the recipe read from the page's text")
}

// MARK: - Every command on every selection

let first = ".recipe-body p:nth-of-type(1)", second = ".recipe-body p:nth-of-type(2)", third = ".recipe-body p:nth-of-type(3)"
let last = ".recipe-body > p:last-of-type"
let shapes: [(name: String, start: Spot, end: Spot?)] = [
    ("a caret in a word", Spot(second, 2), nil),
    ("a caret at the start of a line", Spot(second, 0), nil),
    ("a caret at the end of a line", Spot(second, -1), nil),
    ("a caret in bold", Spot("\(first) strong", 2), nil),
    ("a caret at the start of the text", Spot(first, 0), nil),
    ("a caret at the end of the text", Spot(last, -1), nil),
    ("part of a word", Spot(second, 1), Spot(second, 3)),
    ("a word", Spot(second, 6), Spot(second, 8)),
    ("a word and its space", Spot(second, 6), Spot(second, 9)),
    ("a line", Spot(second, 0), Spot(second, -1)),
    ("a line and the start of the next", Spot(second, 0), Spot(third, 0)),
    ("the first line", Spot(first, 0), Spot(first, -1)),
    ("a whole bold word", Spot("\(first) strong", 0), Spot("\(first) strong", -1)),
    ("part of a bold word", Spot("\(first) strong", 1), Spot("\(first) strong", 3)),
    ("plain text into bold", Spot(first, 0), Spot("\(first) strong", 3)),
    ("bold into plain text", Spot("\(first) strong", 2), Spot(first, 14)),
    ("across bold and italic", Spot(first, 4), Spot(first, 26)),
    ("a chip", Spot("\(first) .rich-chip", 0), Spot("\(first) .rich-chip", -1)),
    ("part of a chip", Spot("\(first) .rich-chip", 0), Spot("\(first) .rich-chip", 2)),
    ("text into a chip", Spot(first, 30), Spot("\(first) .rich-chip", 4)),
    ("two paragraphs", Spot(second, 0), Spot(third, -1)),
    ("parts of two paragraphs", Spot(second, 6), Spot(third, 5)),
    ("a paragraph into a heading", Spot(third, 6), Spot("h2", 4)),
    ("a paragraph into a list", Spot(third, 6), Spot("ul li:nth-child(2)", 4)),
    ("a whole heading", Spot("h2", 0), Spot("h2", -1)),
    ("a caret in a heading", Spot("h2", 3), nil),
    ("a caret in a small heading", Spot("h3", 3), nil),
    ("a caret in the first item", Spot("ul li", 4), nil),
    ("a caret in a middle item", Spot("ul li:nth-child(2)", 6), nil),
    ("a caret at the start of the last item", Spot("ul li:last-child", 0), nil),
    ("a whole item", Spot("ul li:nth-child(2)", 0), Spot("ul li:nth-child(2)", -1)),
    ("two items", Spot("ul li:nth-child(1)", 0), Spot("ul li:nth-child(2)", -1)),
    ("a whole list", Spot("ul li:first-child", 0), Spot("ul li:last-child", -1)),
    ("struck text in an item", Spot("ul li s", 0), Spot("ul li s", -1)),
    ("a caret in the first step", Spot("ol li", 4), nil),
    ("a whole step", Spot("ol li:nth-child(3)", 0), Spot("ol li:nth-child(3)", -1)),
    ("all the steps", Spot("ol li:first-child", 0), Spot("ol li:last-child", -1)),
    ("a list into a paragraph", Spot("ol li:last-child", 5), Spot(last, 5)),
    ("both lists", Spot("ul li", 0), Spot("ol li:last-child", -1)),
    ("the whole text", Spot(first, 0), Spot(last, -1)),
    ("the title", Spot("h1", 0), Spot("h1", -1)),
    ("a caret in the title", Spot("h1", 4), nil)
]
let styles: [RecipeTextFormat] = [.bold, .italic, .strikethrough]

for shape in shapes {
    for format in RecipeTextFormat.allCases {
        let what = "\(format) on \(shape.name)"
        await start()
        let before = await page.read()
        await page.select(shape.start, shape.end)
        let isUniform = (await page.run("return window.paperTest.selectedFormats();") as? [String] ?? []).count <= 1
        let tags = await page.run("return window.paperTest.selectedTags();") as? [String] ?? []
        let selected = await page.text("window.getSelection().toString().replace(/\\s+/g, '')")

        let once = await page.format(format)
        // markdown has no way to end italics and go on in bold inside one word
        await check(what, keepsLetters: before, ignoresSplitWords: format == .italic && shape.name == "plain text into bold")
        let stillSelected = await page.text("window.getSelection().toString().replace(/\\s+/g, '')")
        Check.equal(stillSelected, selected, "\(what): the selected letters")
        if shape.name.contains("title") { Check.that(once == recipe, "\(what): changed the page\(lineChanges(once, recipe))") }

        let isStyle = styles.contains(format)
        if isStyle ? isUniform : tags == ["P"] {
            let twice = await page.format(format)
            Check.that(twice == recipe, "\(what), twice\(lineChanges(twice, recipe))")
            await check("\(what), twice", keepsLetters: before)
            await page.format(format)
        }
        if page.markdown == once, once != recipe {
            while page.canUndo { await page.undo() }
            Check.that(page.markdown == recipe, "\(what): undo to the start\(lineChanges(page.markdown, recipe))")
            await start()
            await page.select(shape.start, shape.end)
            let again = await page.format(format)
            await checkUndo(what, from: recipe, to: again)
        }
    }
}

// MARK: - An empty page

for format in RecipeTextFormat.allCases {
    for (name, empty) in [("an empty page", ""), ("a page with only a title", head)] {
        let what = "\(format) on \(name)"
        await start(empty)
        await page.run("document.querySelector('.recipe-body').focus();")
        await page.format(format)
        await check(what, keepsTitle: !empty.isEmpty)
        await page.type("Hi there")
        await check("\(what), then typing", keepsTitle: !empty.isEmpty)
        let shown = await page.read()
        Check.equal(shown.lines.map(\.text), ["Hi there"], "\(what), then typing")
        let mark: [RecipeTextFormat: String] = [.bold: "[b]", .italic: "[i]", .strikethrough: "[s]"]
        let tag: [RecipeTextFormat: String] = [.heading: "h2", .bulletList: "ul", .numberedList: "ol"]
        Check.equal(shown.lines.first?.styled, "\(mark[format] ?? "")Hi there", "\(what): the typed style")
        Check.equal(shown.lines.first?.tag, tag[format] ?? "p", "\(what): the typed block")
    }
}

// MARK: - Typing

let carets: [(name: String, spot: Spot)] = [
    ("the start of the text", Spot(first, 0)), ("the middle of a word", Spot(second, 2)), ("the end of a line", Spot(second, -1)),
    ("the start of a line", Spot(second, 0)), ("the end of bold", Spot("\(first) strong", -1)), ("a heading", Spot("h2", -1)),
    ("an item", Spot("ul li", -1)), ("the start of an item", Spot("ul li:nth-child(2)", 0)), ("a step", Spot("ol li:last-child", -1)),
    ("the end of the text", Spot(last, -1))
]
for caret in carets {
    for (name, edit) in [
        ("typing", { await page.type("new words") }), ("Return", { await page.pressReturn() }),
        ("Return twice", { await page.pressReturn(); return await page.pressReturn() }),
        ("Return and typing", { await page.pressReturn(); return await page.type("new words") }),
        ("a line break", { await page.command("insertLineBreak"); return await page.type("new words") }),
        ("backspace", { await page.backspace() }), ("forward delete", { await page.command("forwardDelete") }),
        ("a pasted line", { await page.paste(text: "pasted line") }),
        ("pasted lines", { await page.paste(text: "one line\nanother line\n\na third") })
    ] as [(String, () async -> String)] {
        let what = "\(name) at \(caret.name)"
        await start()
        await page.select(caret.spot)
        let after = await edit()
        await check(what)
        if caret.name == "the start of the text", name == "backspace" {
            Check.that(after == recipe, "\(what): changed the page\(lineChanges(after, recipe))")
        }
        while page.canUndo { await page.undo() }
        let undone = await page.resave()
        Check.that(undone == recipe, "\(what): undo\(lineChanges(undone, recipe))")
        while page.canRedo { await page.undo(isRedo: true) }
        Check.that(page.markdown == after, "\(what): redo\(lineChanges(page.markdown, after))")
    }
}

// text that reads as markup when it is typed on a line of its own stays the text it was
for text in [
    "- dash", "* star", "+ plus", "1. one", "3. three", "2024. A year", "## Two", "### Three", "# One", "#1 tip", "> quote", "---", "- ", "<b>hi</b>",
    "<!-- x", "**not bold**", "*not*", "~~no~~", "~5 min", "a\\b", "\\- x", "Layers: Rice > Beans", "5 * 3 * 2", "`code`", "[a](b)", "Nutrition", "&amp; & <"
] {
    for (name, spot) in [("a new line", Spot(second, -1)), ("a new item", Spot("ul li", -1)), ("a new first line", Spot(first, 0))] {
        let what = "typing \(text) on \(name)"
        await start()
        await page.select(spot)
        if name == "a new first line" {
            await page.pressReturn()
            await page.select(Spot(".recipe-body p, .recipe-body div", 0))
        } else {
            await page.pressReturn()
        }
        await page.type(text)
        let saved = page.markdown
        await mirror.open(saved)
        let again = await mirror.resave()
        Check.that(again == saved, "\(what): drawn and saved again\(lineChanges(again, saved))")
        Check.that(saved.hasPrefix(head) && saved.components(separatedBy: "<h1").count == 2, "\(what): the title in \(saved)")
        let lines = await page.read().lines.map(\.text)
        Check.that(lines.contains(text.trimmingCharacters(in: .whitespaces)), "\(what): the page shows \(lines)")
    }
}

// a rule typed first on an empty page doesn't open the file's own details
await start("")
await page.run("document.querySelector('.recipe-body').focus();")
await page.type("---")
await page.command("insertLineBreak")
await page.type("1 egg")
await check("a rule and a line break on an empty page", keepsTitle: false)
Check.equal(page.markdown, "\\---\n\n1 egg", "a rule and a line break on an empty page")

// MARK: - Pasting HTML

for (name, html) in [
    ("a paragraph", "<p>Some <b>bold</b> and <i>italic</i> text</p>"),
    ("words", "some <b>bold</b> words"),
    ("a title", "<h1>Big <i>news</i></h1>"),
    ("a title and text", "<h1>News</h1><p>Read it.</p>"),
    ("small headings", "<h4>Four</h4><p>a</p><h5>Five</h5><p>b</p>"),
    ("a list", "<ul><li>one</li><li>two</li></ul>"),
    ("a nested list", "<ul><li>one<ul><li>inner</li></ul></li><li>two</li></ul>"),
    ("a list with paragraphs", "<ol><li><p>one</p></li><li><p>two</p></li></ol>"),
    ("a table", "<table><tr><th>A</th><th>B</th></tr><tr><td>1 cup</td><td>2</td></tr></table>"),
    ("styled spans", "<span style='font-weight:700;color:red;font-size:30px'>red</span> <span style='font-style:italic'>slant</span>"),
    ("line breaks", "one<br>two<br><br>three"),
    ("divs", "<div>one</div><div>two <div>three</div></div>"),
    ("text around a div in a div", "<div>a<div>b<div>c</div></div>d</div>"),
    ("a quote and code", "<blockquote>said</blockquote><pre>a\n  b</pre>"),
    ("a link and an image", "<p>See <a href='https://example.com'>this</a> <img src='data:,'></p>"),
    ("amounts", "<p>Add 2 cups stock, then simmer for 15 minutes at 180°C.</p>"),
    ("a chip copied from the page", "Wait <span class='rich-chip rich-chip--time' data-chip-kind='time'>20 minutes</span> more"),
    ("a script", "<p>safe<script>window.claudiaPasted = true;</script></p><button onclick='1'>press</button>"),
    ("a figure copied from a page", "<figure><p>shown</p></figure>"),
    ("another recipe", "<p class='framework-label'>SOUPS</p><h1 class='recipe-title' style='color: red'>Soup</h1><p>Hot.</p>")
] {
    for (place, spot, end) in [
        ("the end of a line", Spot(second, -1), nil), ("the middle of a word", Spot(second, 2), nil), ("the start of the text", Spot(first, 0), nil),
        ("an item", Spot("ul li", -1), nil), ("a heading", Spot("h2", 4), nil), ("a whole line", Spot(third, 0), Spot(third, -1)),
        ("the whole text", Spot(first, 0), Spot(last, -1)), ("the title", Spot("h1", 7), nil)
    ] as [(String, Spot, Spot?)] {
        let what = "\(name) pasted over \(place)"
        await start()
        await page.select(spot, end)
        let after = await page.paste(html: html)
        await check(what, keepsTitle: place != "the title")
        Check.that(after != recipe, "\(what): nothing was pasted")
        Check.that(await page.isTrue("!document.querySelector('.recipe-body li :is(p, div, ul, ol, li)')"), "\(what): an item holds another line")
        if place == "the title" {
            let body = { (markdown: String) in markdown.components(separatedBy: "</h1>").dropFirst().joined(separator: "</h1>") }
            Check.that(body(after) == body(recipe), "\(what): the text under it\(lineChanges(body(after), body(recipe)))")
            Check.that(await page.isTrue("!document.querySelector('h1').firstElementChild"), "\(what): the title took markup")
        }
        while page.canUndo { await page.undo() }
        Check.that(page.markdown == recipe, "\(what): undo\(lineChanges(page.markdown, recipe))")
    }
}

// MARK: - Chips

// a chip typed a letter at a time is the one the saved text draws
for text in [
    "Bake at 400°F for 20-25 minutes.", "Bake at 400°F (200°C) or 400°F/200°C", "Add 1 1/2 cups stock and 2 tbsp oil", "Rest for an hour and a half, covered",
    "Cook 1 hour 30 minutes", "Use a 9x13-inch pan", "Add 1 lb 4 oz beef", "Roast at 350 for 20 minutes", "Step 2 cups", "2 cupcakes and 2 cups",
    "Simmer 10 to 15 minutes, 5 more if needed", "Chill at 4 C overnight", "½ cup milk", "Add 2 C flour", "1h30 in the oven"
] {
    for (name, spot) in [("a paragraph", Spot(second, -1)), ("an item", Spot("ul li", -1)), ("a step", Spot("ol li:nth-child(2)", -1))] {
        await start()
        await page.select(spot)
        await page.typeLetters(" " + text)
        await check("\(text) typed in \(name)")
        await start()
        await page.select(spot)
        await page.paste(text: " " + text)
        await check("\(text) pasted in \(name)")
    }
}

// a style that holds only spaces leaves a chip whole, and still goes on the next letters
for (format, tag) in [(RecipeTextFormat.bold, "b"), (.italic, "i"), (.strikethrough, "s")] {
    await start("\(head)\n\nRoast at 350 for 1 hour 30 minutes")
    await page.run("""
        var node = Array.from(document.querySelectorAll('.rich-chip')).pop().firstChild;
        node.parentElement.closest('[contenteditable]').focus();
        window.getSelection().setBaseAndExtent(node, 7, node, 8);
        """)
    await page.format(format)
    await page.type("  ")
    Check.equal(await page.read().lines.first?.chips ?? [], ["temp 350", "time 1 hour 0 minutes"], "spaces in \(format): the chips")
    await check("spaces in \(format)")
    let spaced = page.markdown
    await page.type("x")
    Check.equal(await page.read().lines.first?.styled ?? "", "Roast at 350 for 1 hour [\(tag)]x[]0 minutes", "a letter after spaces in \(format)")
    await check("a letter after spaces in \(format)", ignoresSplitWords: true)
    await page.undo()
    Check.equal(page.markdown, spaced, "a letter after spaces in \(format): undo")
}

// one backspace takes one letter and the look of the chip, and leaves the words around it
let chipped = """
\(head)

20 minutes of work, 2 cups **and 1 tbsp** oil at 400°F/200°C

- 2 cups rice
- **1 lb** chicken, *cut for 5 minutes or so*

1. Bake at 350°F for 10 minutes
"""
await start(chipped)
let chipCount = Int(await page.text("document.querySelectorAll('.rich-chip').length"))!
Check.equal(chipCount, 10, "the chips on the page")
for index in 0..<chipCount {
    for (key, isAtFarEdge, offset) in [
        ("delete", true, 0), ("delete", false, -1), ("forwardDelete", true, 0), ("forwardDelete", false, 0), ("delete", false, -2), ("forwardDelete", false, 1)
    ] {
        await start(chipped)
        // the far edge is the same place as the near one, held by the text beside the chip
        let found = await page.run("""
            var chip = document.querySelectorAll('.rich-chip')[\(index)];
            var text = chip.firstChild;
            var offset = \(offset) < 0 ? text.length + 1 + \(offset) : \(offset);
            chip.closest('[contenteditable]').focus();
            if (\(isAtFarEdge)) {
                var beside = '\(key)' === 'delete' ? chip.nextSibling : chip.previousSibling;
                if (!beside || beside.nodeType !== 3) return '';
                window.getSelection().collapse(beside, '\(key)' === 'delete' ? 0 : beside.length);
            } else {
                window.getSelection().collapse(text, offset);
            }
            return chip.textContent;
            """) as? String ?? ""
        if found.isEmpty { continue }
        let before = await page.read()
        let length = "document.querySelector('.recipe-body').textContent.length"
        let letters = Int(await page.text(length))!
        let what = "\(key) at \(isAtFarEdge ? "the edge" : "\(offset)") of chip \(index), \(found)"
        await page.command(key)
        let after = await page.read()
        Check.equal(Int(await page.text(length))!, letters - 1, "\(what): the letters left")
        Check.equal(after.lines.flatMap(\.chips).count, chipCount - 1, "\(what): the chips left")
        let touched = Set(zip(after.lines, before.lines).filter { $0.text != $1.text }.map(\.0.text))
        Check.equal(touched.count, 1, "\(what): the lines changed")
        await check(what, excuses: touched)
        await page.undo()
        Check.that(page.markdown == chipped, "\(what): undo\(lineChanges(page.markdown, chipped))")
    }
}

Check.finish("the paper, end to end")
SWIFT
run_with_page "$out/main.swift"
