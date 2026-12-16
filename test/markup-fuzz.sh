#!/bin/sh
# usage: test/markup-fuzz.sh [seed] [steps], where the same two numbers repeat a run and "random" picks a new seed
set -eu
. "$(dirname "$0")/lib/webkit/run-page.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
@testable import ClaudiaCore

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
let seed = arguments.first == "random" ? UInt64.random(in: 1...999_999) : arguments.isEmpty ? 105 : UInt64(arguments[0])!
let steps = arguments.count > 1 ? Int(arguments[1])! : 4000
let roundLength = 20
let maximumFindings = 8
print("seed \(seed), \(steps) steps")

// a page that stops answering fails the test
var lastStep = Date()
DispatchQueue.global().async {
    while Date().timeIntervalSince(DispatchQueue.main.sync { lastStep }) < 60 { Thread.sleep(forTimeInterval: 5) }
    fatalError("the page stopped answering, seed \(seed)")
}

struct Dice {
    var state: UInt64
    mutating func roll(_ limit: Int) -> Int {
        state &+= 0x9E3779B97F4A7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58476D1CE4E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D049BB133111EB
        return Int((mixed ^ (mixed >> 31)) % UInt64(limit))
    }
    mutating func pick<Value>(_ values: [Value]) -> Value { values[roll(values.count)] }
}

// MARK: - Recipes

let head = "<p class=\"framework-label\">BOWLS</p>\n\n<h1 class=\"recipe-title\" style=\"color: \(RecipeFramework.bowls.htmlAccentHex)\">Chicken Bowl</h1>"
let recipes = [
    """
    \(head)

    A **quick** dinner for *two people*, ready in 20 minutes.

    Serve it warm.

    ## Ingredients

    - 2 cups rice
    - 1 lb chicken
    - some ~~salt~~ pepper

    ## Steps

    1. Heat the oven to 400°F.
    2. Cook the chicken for 10 minutes.
    3. Rest, then slice.
    """,
    """
    \(head)

    One line
    and another

    Layers: Rice > Chicken

    ## Ingredients

    - 2 cups rice
    - **1 lb** chicken

    ## Steps

    1. Roast at 350 for 1 hour 30 minutes
    2. Serve

    ### Later

    - Chill *overnight*

    \(RecipeFigure.html("Storage: Keeps 3 days"))

    ## Nutrition

    - Servings: 2
    - Calories: 500
    - Protein: 30 g
    """,
    #"""
    \#(head)

    2\. cups are enough, \<b> or \&amp; C:\\n

    Layers\: not a scene

    \- no list

    \=== rule

    - \<i>one\</i> & 2
    """#,
    "\(head)\n\n- one\n\n- two\n\n1. three\n\n5. four\n6. five\n\n***all* of** it 5\\*3",
    head,
    ""
]

// MARK: - Edits

enum Edit: CustomStringConvertible {
    //* a line and a letter for each end, counted round the page so every number is somewhere
    case select(Int, Int, Int, Int)
    case caretInTitle(Int)
    case format(RecipeTextFormat)
    case formatTwice(RecipeTextFormat)
    case type(String)
    case backspace
    case forwardDelete
    case pressReturn
    case lineBreak
    case pasteHTML(String)
    case undo
    case redo
    case redraw

    var description: String {
        switch self {
        case .select(let line, let offset, let endLine, let endOffset):
            line == endLine && offset == endOffset ? "caret line \(line) letter \(offset)"
                : "select line \(line) letter \(offset) to line \(endLine) letter \(endOffset)"
        case .caretInTitle(let offset): "caret in the title, letter \(offset)"
        case .format(let format): "\(format)"
        case .formatTwice(let format): "\(format) twice"
        case .type(let text): "type \(text.debugDescription)"
        case .backspace: "backspace"
        case .forwardDelete: "forward delete"
        case .pressReturn: "Return"
        case .lineBreak: "line break"
        case .pasteHTML(let html): "paste \(html)"
        case .undo: "undo"
        case .redo: "redo"
        case .redraw: "draw again"
        }
    }
}

let words = [
    "a", " ", "salt", " and ", "5 minutes", " 2 cups", "1", "0", "°F", "350°F", " for 10 min", "*", "**", "~~", "\\", "<b>", "&", ".", ", ", "- ", "1. ", "3. ",
    "## ", "# ", "Layers: ", "---", "===", "2) ", "&amp;", "</i>", "<br>", "one\ntwo", "a line\n\n- b", "½ cup", "é", "🍋", "(", "  ", "bake at 350", " C"
]
let pastes = [
    "<b>bold</b> x", "<p>one</p><p>two 3 cups</p>", "<ul><li>a</li><li>b<ul><li>c</li></ul></li></ul>", "<ol><li><p>one</p></li></ol>", "<h1>News</h1>", "<h2>Part</h2><p>x</p>",
    "a<br>b", "<div>a<div>b</div>c</div>", "<table><tr><td>1 cup</td><td><i>b</i></td></tr></table>", "<span style='font-weight:700;color:red'>red</span>",
    "<blockquote>q<p>r</p></blockquote>", "<span class='rich-chip rich-chip--time' data-chip-kind='time'>9 minutes</span>", "<s>x <b>y</b></s>"
]

func randomEdit(_ dice: inout Dice) -> Edit {
    func spot() -> (Int, Int) { (dice.roll(12), dice.pick([0, dice.roll(40), dice.roll(40), 9999])) }
    switch dice.roll(100) {
    case 0..<18:
        let (line, offset) = spot()
        return .select(line, offset, line, offset)
    case 18..<36:
        let (line, offset) = spot()
        let reach = dice.pick([0, 0, 0, 1, 2, 5])
        return .select(line, offset, line + reach, dice.pick([dice.roll(40), dice.roll(40), 9999]))
    case 36..<39: return .caretInTitle(dice.roll(13))
    case 39..<52: return .format(dice.pick(RecipeTextFormat.allCases))
    case 52..<60: return .formatTwice(dice.pick(RecipeTextFormat.allCases))
    case 60..<74: return .type(dice.pick(words))
    case 74..<80: return .backspace
    case 80..<83: return .forwardDelete
    case 83..<87: return .pressReturn
    case 87..<89: return .lineBreak
    case 89..<93: return .pasteHTML(dice.pick(pastes))
    case 93..<96: return .undo
    case 96..<98: return .redo
    default: return .redraw
    }
}

// MARK: - The properties

let page = PaperPage()
let mirror = PaperPage()
await page.load()
await mirror.load()
var stepCount = 0

struct Problem {
    //* the property that broke, which shrinking has to keep
    var kind: String
    var detail: String
    var markup = ""
}

//* the saved text under the title, and everything when there is none
func body(_ markdown: String) -> String { markdown.components(separatedBy: "</h1>\n\n").dropFirst().joined(separator: "</h1>\n\n") }

func run(_ edit: Edit, excused: inout Set<String>) async -> Problem? {
    stepCount += 1
    lastStep = Date()
    let before = await page.read()
    let old = page.markdown
    let isInTitle = await page.isTrue("document.activeElement.matches('h1')")
    let hasFocus = await page.isTrue("document.activeElement !== document.body")
    var isHistory = false
    var isDeletion = false
    var problem: Problem?

    switch edit {
    case .select(let line, let offset, let endLine, let endOffset):
        await page.run("window.paperTest.selectAt(\(line), \(offset), \(endLine), \(endOffset));")
        await page.settle()
    case .caretInTitle(let offset):
        guard await page.isTrue("document.querySelector('h1') && document.querySelector('h1').textContent") else { return nil }
        await page.run("window.paperTest.select('h1', 0, 'h1', 0); window.getSelection().collapse(document.querySelector('h1').firstChild, Math.min(\(offset), document.querySelector('h1').firstChild.length));")
        await page.settle()
    case .format(let format), .formatTwice(let format):
        guard hasFocus else { return nil }
        let formats = await page.strings("window.paperTest.selectedFormats(true)")
        let tags = await page.strings("window.paperTest.selectedTags()")
        let isCaret = await page.isTrue("window.getSelection().isCollapsed")
        let letters = "window.getSelection().toString().replace(/\\s+/g, '')"
        let selected = await page.text(letters)
        await page.format(format)
        let after = await page.read()
        if after.letters != before.letters { problem = Problem(kind: "a command changed the letters", detail: lineChanges(after.letters, before.letters)) }
        let stillSelected = await page.text(letters)
        if stillSelected != selected { problem = problem ?? Problem(kind: "a command moved the selection", detail: lineChanges(stillSelected, selected)) }
        if case .formatTwice = edit {
            let isStyle = [.bold, .italic, .strikethrough].contains(format)
            let isPlain = isStyle ? formats.count == 1 || isCaret : tags == ["P"]
            await page.format(format)
            // a typed "- " becomes text once a button has made it a list and back
            if isPlain, !before.readsAsMarkup, problem == nil, page.markdown != old {
                problem = Problem(kind: "a command twice is not the text it started from", detail: lineChanges(page.markdown, old))
            }
        }
    case .type(let text):
        guard hasFocus else { return nil }
        await page.type(text)
    case .backspace, .forwardDelete:
        guard hasFocus else { return nil }
        let isForward = if case .forwardDelete = edit { true } else { false }
        isDeletion = true
        let takesChip = await page.isTrue("window.paperTest.isChipNext(\(isForward))")
        let length = "document.querySelector('.recipe-body').textContent.length"
        let count = Int(await page.text(length))!
        let chips = before.lines.flatMap(\.chips).count
        await page.command(isForward ? "forwardDelete" : "delete")
        if takesChip {
            let left = Int(await page.text(length))!
            if left != count - 1 { problem = Problem(kind: "a deletion on a chip took more than a letter", detail: "\(count) letters became \(left)") }
            let chipsLeft = await page.read().lines.flatMap(\.chips).count
            if chipsLeft >= chips { problem = problem ?? Problem(kind: "a deletion left the chip", detail: "\(chips) chips became \(chipsLeft)") }
        }
    case .pressReturn:
        guard hasFocus else { return nil }
        await page.pressReturn()
    case .lineBreak:
        guard hasFocus, !isInTitle else { return nil }
        await page.command("insertLineBreak")
    case .pasteHTML(let html):
        guard hasFocus else { return nil }
        await page.paste(html: html)
    case .undo:
        guard page.canUndo else { return nil }
        isHistory = true
        await page.undo()
    case .redo:
        guard page.canRedo else { return nil }
        isHistory = true
        await page.undo(isRedo: true)
    case .redraw:
        isHistory = true
        await page.redraw()
    }
    if let problem { return problem }

    let errors = await page.errors()
    if !errors.isEmpty { return Problem(kind: "the page threw", detail: errors.joined(separator: "\n")) }

    let shown = await page.read()
    let saved = page.markdown
    if isHistory {
        excused = []
    } else if isInTitle {
        if body(saved) != body(old) { return Problem(kind: "an edit in the title changed the text", detail: lineChanges(body(saved), body(old))) }
    } else if shown.title != before.title || shown.label != before.label {
        return Problem(kind: "an edit in the text changed the title", detail: "\(before.label) \(before.title) became \(shown.label) \(shown.title)")
    }
    if isDeletion { excused.formUnion(await page.strings("window.paperTest.caretLines()")) }

    await mirror.open(saved)
    var drawn = await mirror.read()
    let again = await mirror.resave()
    if again != saved { return Problem(kind: "drawn and saved again is another text", detail: lineChanges(again, saved)) }
    // an emptied title saves as the text it had, and a page with no title takes a typed one
    if shown.title.isEmpty { drawn.title = "" }
    // an Ingredients heading that goes takes the chart away only when the page is drawn again
    if !shown.readsAsMarkup, shown.hasChart == drawn.hasChart, let change = shown.difference(fromDrawn: drawn, ignoringChipsOn: excused, ignoresSplitWords: true) {
        return Problem(kind: "the page and its saved text drawn again differ", detail: change)
    }
    return nil
}

//* plays the edits on a fresh page, and returns the first problem with the number of edits it took
func play(_ edits: [Edit], on recipe: String) async -> (problem: Problem, count: Int)? {
    await page.open(recipe)
    var excused: Set<String> = []
    for (index, edit) in edits.enumerated() {
        if var problem = await run(edit, excused: &excused) {
            problem.markup = await page.markup()
            return (problem, index + 1)
        }
    }
    let end = page.markdown
    var undone = 0
    while page.canUndo {
        await page.undo()
        undone += 1
    }
    if page.markdown != recipe { return (Problem(kind: "undo to the start", detail: lineChanges(page.markdown, recipe)), edits.count) }
    for _ in 0..<undone { await page.undo(isRedo: true) }
    if page.markdown != end { return (Problem(kind: "redo to the end", detail: lineChanges(page.markdown, end)), edits.count) }
    return nil
}

//* leaves out every edit, in runs and then one by one, that the problem doesn't need
func shrink(_ edits: [Edit], on recipe: String, keeping kind: String) async -> (edits: [Edit], problem: Problem)? {
    guard let first = await play(edits, on: recipe), first.problem.kind == kind else { return nil }
    var shortest = Array(edits.prefix(first.count))
    var problem = first.problem
    var size = max(1, shortest.count / 2)
    while true {
        var start = 0
        var isShorter = false
        while start < shortest.count {
            var fewer = shortest
            fewer.removeSubrange(start..<min(start + size, fewer.count))
            if let found = await play(fewer, on: recipe), found.problem.kind == kind {
                shortest = Array(fewer.prefix(found.count))
                problem = found.problem
                isShorter = true
            } else {
                start += size
            }
        }
        if size == 1, !isShorter { return (shortest, problem) }
        size = max(1, size / 2)
    }
}

// MARK: - The run

var dice = Dice(state: seed)
var findings = 0
var round = 0
var wanted = 0
while wanted < steps, findings < maximumFindings {
    let recipe = recipes[round % recipes.count]
    let edits = (0..<min(roundLength, steps - wanted)).map { _ in randomEdit(&dice) }
    round += 1
    wanted += edits.count
    guard let found = await play(edits, on: recipe) else { continue }
    findings += 1
    print("\nFAIL  round \(round), recipe \((round - 1) % recipes.count): \(found.problem.kind)")
    if let short = await shrink(Array(edits.prefix(found.count)), on: recipe, keeping: found.problem.kind) {
        print("      the shortest failing edits:")
        for edit in short.edits { print("      - \(edit)") }
        print("      \(short.problem.detail)\n      the page is \(short.problem.markup.replacingOccurrences(of: "\n", with: "").prefix(700))")
    } else {
        print("      it did not fail again, after these edits:")
        for edit in edits.prefix(found.count) { print("      - \(edit)") }
        print("      \(found.problem.detail)")
    }
}
print(findings == 0 ? "the paper under random edits: \(wanted) edits in \(round) rounds pass, seed \(seed)"
    : "the paper under random edits: \(findings) of \(round) rounds fail, repeat with: test/markup-fuzz.sh \(seed) \(steps)")
exit(findings == 0 ? 0 : 1)
SWIFT
run_with_page "$out/main.swift" "$@"
