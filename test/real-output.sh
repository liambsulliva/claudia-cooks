#!/bin/sh
# reads replies saved from the app's own model, which scripts/sample-model writes, and needs no model itself
# SHOW=1 also lists the numbers in each reply that no chip covers
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

struct Prompts: Decodable {
    struct Recipe: Decodable {
        var name: String
        var language: String?
    }
    struct Edit: Decodable {
        var name: String
        var base: String
        var after: [String]?
    }
    var recipes: [Recipe]
    var edits: [Edit]
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let shows = ProcessInfo.processInfo.environment["SHOW"] != nil
let prompts = try JSONDecoder().decode(Prompts.self, from: Data(contentsOf: folder.appendingPathComponent("prompts.json")))
func reply(_ name: String) -> String { try! String(contentsOf: folder.appendingPathComponent("\(name).txt"), encoding: .utf8) }
func full(_ text: String) -> (recipe: GeneratedRecipe?, report: RecipeLineFormatParser.Report) { RecipeLineFormatParser.parse(text, isComplete: true) }
func trimmed(_ text: some StringProtocol) -> String { text.trimmingCharacters(in: .whitespaces) }

// MARK: - A strict reading of the format the prompt asks for

struct Reading {
    var title = ""
    var summary = ""
    var ingredients: [[String]] = []
    var steps: [String] = []
    var tips: [String] = []
    var extras: [String] = []
    var nutrition = ""
    //* what the strict format has no place for
    var strange: [String] = []
}

//* lines that stray from "amount | name | variant", with what a person reads in them
let strayIngredients: [String: [String]] = [
    "3 | cloves | garlic | minced": ["3 cloves", "garlic", "minced"],
    "2 | cloves | garlic | minced": ["2 cloves", "garlic", "minced"],
    "4 pork chops | bone-in or thick-cut": ["4", "pork chops", "bone-in or thick-cut"],
    "Salt and pepper | to taste": ["to taste", "Salt and pepper", ""],
    "Salt and pepper to taste": ["", "Salt and pepper to taste", ""],
    "400 g | rundvlees | vers | voor kroketten": ["400 g", "rundvlees", "vers, voor kroketten"]
]

func readings(_ text: String) -> [Reading] {
    var found: [Reading] = []
    var section = ""
    for raw in text.components(separatedBy: "\n") {
        let line = trimmed(raw)
        if line.isEmpty { continue }
        let mark = line.count > 1 && line.dropFirst().first == ":" ? String(line.prefix(1)) : ""
        let rest = trimmed(line.dropFirst(2))
        if mark == "T" { found.append(Reading()) }
        guard !found.isEmpty else { return [] }
        let last = found.count - 1
        switch mark {
        case "T": found[last].title = rest
        case "S": found[last].summary = rest
        case "X": found[last].extras.append(rest)
        case "N": found[last].nutrition = rest
        case "I", "P", "K": section = mark
        default:
            guard let dot = line.firstIndex(of: "."), Int(line[..<dot]) != nil, !section.isEmpty else {
                found[last].strange.append(line)
                continue
            }
            let item = trimmed(line[line.index(after: dot)...])
            if item.isEmpty { continue }
            if section == "P" { found[last].steps.append(item) }
            if section == "K" { found[last].tips.append(item) }
            if section == "I" {
                let cells = item.components(separatedBy: "|").map(trimmed)
                let plain = cells.count == 1 ? ["", cells[0], ""] : cells + (cells.count == 2 ? [""] : [])
                found[last].ingredients.append(strayIngredients[item] ?? plain)
            }
        }
        if !["", "I", "P", "K"].contains(mark) { section = "" }
    }
    return found
}

//* each number in the nutrition line with the word after it
func macros(in line: String) -> RecipeMacros? {
    guard !line.isEmpty else { return nil }
    var macros = RecipeMacros()
    for part in line.components(separatedBy: ",") {
        guard let number = Int(trimmed(part).prefix(while: \.isNumber)) else { continue }
        let label = part.components(separatedBy: " ").last ?? ""
        switch label {
        case "kcal": macros.calories = number
        case "P": macros.proteinGrams = number
        case "C": macros.carbsGrams = number
        case "F": macros.fatGrams = number
        default: macros.servings = number
        }
    }
    return macros
}

func cells(_ entry: GeneratedIngredient) -> [String] { [entry.quantity ?? "", entry.name, entry.variant ?? ""].map(trimmed) }
func words(_ text: String) -> Set<String> {
    Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 })
}

func compare(_ name: String, _ recipe: GeneratedRecipe?, _ reading: Reading) {
    guard let recipe else { return Check.that(false, "\(name) gave no recipe") }
    Check.equal(recipe.title, reading.title, "\(name): the title")
    Check.equal(recipe.summary, reading.summary, "\(name): the summary")
    Check.equal(recipe.ingredientEntries.map(cells), reading.ingredients, "\(name): the ingredients")
    Check.equal(recipe.steps, reading.steps, "\(name): the steps")
    Check.equal(recipe.tips, reading.tips, "\(name): the tips")
    Check.equal(recipe.extras, reading.extras, "\(name): the extra sections")
    Check.equal(recipe.macros, macros(in: reading.nutrition), "\(name): the nutrition")
    for (line, read) in zip(recipe.ingredients, reading.ingredients) {
        // a cut of meat reads as a plural on the page, as in "chicken breasts"
        let lost = words(read.joined(separator: " ")).filter { word in !words(line).contains { $0 == word || $0 == word + "s" } }
        Check.equal(lost, [], "\(name): words of \(read) that \"\(line)\" lost")
        Check.that(read[0].isEmpty || line.contains(read[0]), "\(name): \"\(line)\" lost the amount \(read[0])")
    }
}

// MARK: - Amounts and chips

let figure = ModelPattern(
    #"(?<![\d/.])(\d+(?:[./]\d+)?(?:\s\d/\d)?(?:\s?(?:-|–|to)\s?\d+(?:[./]\d+)?)?)(?:\s?(°[CF]|[CF](?![\p{L}]))|[\s-](seconds?|sec|minutes?|min|hours?|days?|months?)(?![\p{L}])|[\s-]?(g|kg|ml|l|cm|mm|tbsp|tsp|cups?|lbs?|oz|inch|in(?=\s(?:skillet|cubes|slices)))(?![\p{L}]))"#,
    options: []
)

func checkChips(_ name: String, _ text: String, page: String) {
    let chips = RecipeMarkdownRichChips.chips(in: text, page: page)
    for match in figure.allGroups(in: text) {
        let range = NSRange(match.range, in: text)
        let kind = match.texts[2] != nil ? "temp" : match.texts[3] != nil ? "time" : "measure"
        Check.that(
            chips.contains { $0.kind == kind && $0.start <= range.location && $0.end >= range.location + range.length },
            "\(name): \"\(text[match.range])\" has no \(kind) chip in \"\(text)\", which has \(chips.map { "\($0.kind) \((text as NSString).substring(with: NSRange(location: $0.start, length: $0.end - $0.start)))" })"
        )
    }
    guard shows else { return }
    let source = text as NSString
    for number in ModelPattern(#"\d[\d./]*\s*\S{0,10}"#).ranges(in: text) {
        let place = NSRange(number, in: text).location
        if !chips.contains(where: { $0.start <= place && $0.end > place }) { print("no chip   \(name): \(text[number]) in \(source.substring(with: source.sentence(at: place)))") }
    }
}

extension NSString {
    func sentence(at place: Int) -> NSRange {
        let start = max(place - 25, 0)
        return NSRange(location: start, length: min(60, length - start))
    }
}

func checkAmounts(_ name: String, _ recipe: GeneratedRecipe) {
    for entry in recipe.ingredientEntries {
        guard let quantity = entry.quantity, quantity.contains(where: \.isNumber) else { continue }
        Check.that(RecipeAmount.leading(quantity[...]) != nil, "\(name): \(quantity) reads as no amount")
        // the "large" in "2 large" eggs reads back as part of the name
        let amount = ModelPattern(#" (?:small|medium|large)$"#).replacing(in: quantity, with: "")
        Check.that(IngredientLineParser.isAmount(amount), "\(name): \"\(quantity)\" for \(entry.name) is not read as an amount")
        Check.equal(IngredientLineParser.parse(entry.displayLine).amount ?? "", amount, "\(name): the amount read back from \"\(entry.displayLine)\"")
    }
}

// MARK: - The reply as it streams in

func isStart<Value: Equatable>(_ items: [Value], of whole: [Value]) -> Bool {
    items.count <= whole.count && zip(items, whole).allSatisfy { $0 == $1 }
}

func stream(_ name: String, _ text: String, whole: GeneratedRecipe) {
    var failures: [String: String] = [:]
    func expect(_ holds: Bool, _ what: String, _ detail: @autoclosure () -> String) {
        // one line per kind of failure, from the first cut that shows it
        if !holds, failures[what] == nil { failures[what] = detail() }
    }
    let characters = Array(text)
    let cuts = characters.indices.filter { $0 % 3 == 0 || characters[$0] == "\n" || characters[$0 - 1] == "\n" }.dropFirst()
    for cut in cuts {
        let start = String(characters[..<cut])
        let end = "cut after \"\(start.suffix(24).replacingOccurrences(of: "\n", with: "⏎"))\""
        let (partial, report) = RecipeLineFormatParser.parse(start, isComplete: false)
        expect(report.unplaced.isEmpty, "unplaced lines", "\(report.unplaced) \(end)")
        guard let partial else { continue }
        expect(!partial.hasRealTitle || whole.title.hasPrefix(partial.title), "the title", "\(partial.title) \(end)")
        expect(whole.summary.hasPrefix(partial.summary), "the summary", "\(partial.summary) \(end)")
        let entries = partial.ingredientEntries
        expect(isStart(Array(entries.dropLast()), of: whole.ingredientEntries), "a finished ingredient", "\(entries.map(cells)) \(end)")
        if let last = entries.last, entries.count <= whole.ingredientEntries.count {
            let written = whole.ingredientEntries[entries.count - 1]
            expect(
                (last.quantity ?? "") == (written.quantity ?? "") && written.name.hasPrefix(last.name), "the ingredient being written",
                "\(cells(last)) for \(cells(written)) \(end)"
            )
        }
        for (what, items, all) in [("step", partial.steps, whole.steps), ("tip", partial.tips, whole.tips)] {
            expect(isStart(Array(items.dropLast()), of: all), "a finished \(what)", "\(items) \(end)")
            if let last = items.last { expect(items.count <= all.count && all[items.count - 1].hasPrefix(last), "the \(what) being written", "\(last) \(end)") }
        }
        expect(partial.extras.dropLast().allSatisfy(whole.extras.contains), "an extra section", "\(partial.extras) \(end)")
        if let macros = partial.macros, let all = whole.macros {
            let pairs = [(macros.servings, all.servings), (macros.calories, all.calories), (macros.proteinGrams, all.proteinGrams), (macros.carbsGrams, all.carbsGrams)]
            expect(pairs.allSatisfy { $0 == nil || $0 == $1 }, "the nutrition", "\(macros) \(end)")
        }
    }
    for what in ["unplaced lines", "the title", "the summary", "a finished ingredient", "the ingredient being written", "a finished step", "the step being written",
                 "a finished tip", "the tip being written", "an extra section", "the nutrition"] {
        Check.that(failures[what] == nil, "\(name), streaming: \(what), \(failures[what] ?? "")")
    }
}

// MARK: - Recipes

let refusals: Set<String> = ["bake-cake-metric"]

for prompt in prompts.recipes {
    let (name, text) = (prompt.name, reply(prompt.name))
    let (recipe, report) = full(text)
    if refusals.contains(name) {
        Check.that(RecipeResponseParser.recipe(from: text)?.hasMinimumRecipeContent != true, "\(name) read a refusal as a recipe")
        continue
    }
    let read = readings(text)
    Check.equal(read.count, 1, "\(name): recipes in the reply")
    guard let reading = read.first, let recipe else { Check.that(false, "\(name) gave no recipe"); continue }
    Check.equal(reading.strange, [], "\(name): lines outside the format, which this script has to learn")
    Check.equal(report.unplaced, [], "\(name): unplaced lines")
    compare(name, recipe, reading)
    Check.equal(RecipeResponseParser.recipe(from: text), recipe, "\(name): the reader and the app's own entry point")
    checkAmounts(name, recipe)
    for line in recipe.ingredients + recipe.steps + recipe.tips + recipe.extras { checkChips(name, line, page: text) }
    stream(name, text, whole: recipe)
}

// MARK: - Edits

let editLine = ModelPattern(#"^(set|replace|add|remove) ([TSIPKX])(\d*)(?:: (.*))?$"#, options: [])
let targets = ["T": "title", "S": "summary", "I": "ingredient", "P": "step", "K": "tip", "X": "layers"]

//* what a person reads in the edit lines, as name, number and text
func written(_ text: String) -> [String] {
    text.components(separatedBy: "\n").compactMap { line in
        if line.hasPrefix("N: ") { return "set_macros \(macros(in: String(line.dropFirst(3))).map(RecipeLineFormatParser.formatMacrosSummary) ?? "")" }
        guard let groups = editLine.groups(in: line), let verb = groups[1], let target = groups[2].flatMap({ targets[$0] }) else { return nil }
        let isWhole = target == "title" || target == "summary"
        // the app leaves out a variant that only says "optional"
        let body = groups[4].map { $0.components(separatedBy: "|").map(trimmed).filter { $0 != "optional" }.joined(separator: " | ") }
        return ["\(isWhole ? "set" : verb)_\(target)", groups[3], verb == "remove" ? nil : body].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
func given(_ calls: [RecipeEditToolCall]) -> [String] {
    calls.map { call in
        let entry = call.arguments.ingredientEntry.map { cells($0).filter { !$0.isEmpty }.joined(separator: " | ") }
        return [call.name, call.arguments.index.map(String.init), entry ?? call.arguments.to].compactMap { $0 }.joined(separator: " ")
    }
}

func edited(_ edit: Prompts.Edit) -> GeneratedRecipe {
    let base = RecipeResponseParser.recipe(from: reply(edit.base))!
    return (edit.after ?? []).reduce(base) { recipe, name in
        RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: reply(name), to: recipe), to: recipe).recipe
    }
}

for edit in prompts.edits {
    let (name, text) = (edit.name, reply(edit.name))
    let base = edited(edit)
    let calls = RecipeResponseParser.edits(from: text, to: base)
    let patch = RecipeEditToolCallApplier.apply(calls, to: base)
    Check.that(!patch.changes.isEmpty, "\(name) changed nothing")

    let rewrites = readings(text)
    let lines = written(text)
    guard let rewrite = rewrites.last else {
        Check.equal(given(calls), lines, "\(name): the edits")
        // a reply shows its edits one finished line at a time
        let parts = text.components(separatedBy: "\n")
        for end in 1...parts.count {
            let some = RecipeResponseParser.edits(from: parts[..<end].joined(separator: "\n"), to: base)
            Check.that(isStart(given(some), of: given(calls)), "\(name), streaming: \(given(some)) after line \(end)")
        }
        continue
    }
    // the model wrote the recipe again, so the paper has to end up with that recipe
    Check.equal(patch.recipe.title, rewrite.title, "\(name): the title")
    Check.equal(patch.recipe.summary, rewrite.summary, "\(name): the summary")
    let hasEdits = !lines.filter { !$0.hasPrefix("set_macros") }.isEmpty
    if !hasEdits {
        Check.equal(patch.recipe.ingredientEntries.map(cells), rewrite.ingredients, "\(name): the ingredients")
        Check.equal(patch.recipe.steps, rewrite.steps, "\(name): the steps")
        Check.equal(patch.recipe.tips, rewrite.tips, "\(name): the tips")
        Check.equal(patch.recipe.macros, macros(in: rewrite.nutrition), "\(name): the nutrition")
        Check.equal(full(text).report.unplaced, [], "\(name): unplaced lines")
    }
    let page = [patch.recipe.title, patch.recipe.summary] + patch.recipe.ingredients + patch.recipe.steps + patch.recipe.tips + patch.recipe.extras
    for line in page { Check.that(!editLine.matches(line) && !line.contains("set T:"), "\(name): the edit line \"\(line)\" is on the page") }
}

// edit-steps rewrites the recipe without its nutmeg, then puts the nutmeg and the tip that was asked for in edit lines
if let edit = prompts.edits.first(where: { $0.name == "edit-steps" }) {
    let base = edited(edit)
    let patch = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: reply(edit.name), to: base), to: base)
    Check.equal(patch.recipe.ingredientEntries.filter { $0.name == "nutmeg" }.count, 1, "edit-steps: lines with nutmeg")
    Check.that(patch.recipe.tips.contains { $0.hasPrefix("Leftovers can be reheated") }, "edit-steps: the new tip is missing from \(patch.recipe.tips)")
}

// the recipe an edit prompt shows reads back as the same recipe, with every row under its own label
for edit in prompts.edits {
    let base = edited(edit)
    let shown = RecipeEditReply.labelled(base).components(separatedBy: "\n")
    for (letter, count) in [("I", base.ingredientEntries.count), ("P", base.steps.count), ("K", base.tips.count)] {
        let rows = shown.filter { $0.range(of: "^\(letter)\\d+: ", options: .regularExpression) != nil }
        Check.equal(rows.map { $0.components(separatedBy: ":")[0] }, (0..<count).map { "\(letter)\($0 + 1)" }, "\(edit.name): the labels of \(letter)")
    }
}

// a reply cut off anywhere keeps each list as it was or takes every change the whole reply makes to it
for edit in prompts.edits {
    let base = edited(edit)
    let text = reply(edit.name)
    let whole = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: text, to: base), to: base).recipe
    guard readings(text).count + (written(text).isEmpty ? 0 : 1) == 1 else { continue }
    for length in 1..<text.count {
        let kept = RecipeEditReply.finishedPart(of: String(text.prefix(length)))
        let recipe = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: kept, to: base), to: base).recipe
        let parts: [(String, (GeneratedRecipe) -> [String])] = [("ingredients", \.ingredients), ("steps", \.steps), ("tips", \.tips), ("title", { [$0.title] })]
        for (part, lines) in parts {
            Check.that([lines(base), lines(whole)].contains(lines(recipe)), "\(edit.name), cut off after \(length) characters: half of the \(part) changed")
        }
    }
}

// MARK: - Replies to the prompt that asks for edit lines

struct EditLines: Decodable {
    var base: String
    var request: String
    var before: String
    var reply: String
}
let editLines = try JSONDecoder().decode([EditLines].self, from: Data(contentsOf: folder.appendingPathComponent("edit-lines.json")))
func applied(_ reply: String, to recipe: GeneratedRecipe) -> RecipeEditPatchResult {
    RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: reply, to: recipe), to: recipe)
}
for edit in editLines {
    let name = "\(edit.base), \"\(edit.request)\""
    let base = RecipeResponseParser.recipe(from: edit.before)!
    let whole = applied(edit.reply, to: base)
    Check.that(!whole.changes.isEmpty, "\(name): changed nothing")
    let page = [whole.recipe.title, whole.recipe.summary] + whole.recipe.ingredients + whole.recipe.steps + whole.recipe.tips + whole.recipe.extras
    for line in page {
        Check.that(line.range(of: #"^(set|replace|add|remove) |^[IPK]\d+:|^\d+\. "#, options: .regularExpression) == nil, "\(name): \"\(line)\" is on the page")
    }

    // cut off, each list is as it was, or has every change, or has only what a new serving count or unit system does to it
    let settings = edit.reply.components(separatedBy: "\n").filter { $0.hasPrefix("set servings:") || $0.hasPrefix("set units:") }.joined(separator: "\n")
    let valid = [base, whole.recipe, applied(settings, to: base).recipe]
    for length in 1..<edit.reply.count {
        let recipe = applied(RecipeEditReply.finishedPart(of: String(edit.reply.prefix(length))), to: base).recipe
        for (part, lines) in [("ingredients", valid.map(\.ingredients)), ("steps", valid.map(\.steps)), ("tips", valid.map(\.tips))] {
            let now = part == "ingredients" ? recipe.ingredients : part == "steps" ? recipe.steps : recipe.tips
            Check.that(lines.contains(now), "\(name), cut off after \(length) characters: half of the \(part) changed")
        }
    }
}
func edit(_ base: String, _ request: String) -> GeneratedRecipe {
    let edit = editLines.last { $0.base == base && $0.request.hasPrefix(request) }!
    return applied(edit.reply, to: RecipeResponseParser.recipe(from: edit.before)!).recipe
}
Check.equal(edit("handheld-tacos", "make it for 8").ingredients.first?.hasPrefix("2 lb"), true, "the tacos for 8 people have twice the shrimp")
Check.equal(edit("saute-stir-fry", "scale it to 2").macros?.servings, 2, "the stir-fry serves 2")
Check.that(!edit("bowl-grain-metric", "use US").ingredients.joined().contains("0 g"), "the farro bowl still has grams")
// the model wrote "remove P4" and then "replace P4", and "P7: Serve warm." in a recipe with 6 steps
Check.that(edit("bowl-poke", "I don't have radish").steps.last?.contains("radish") == false, "the poke bowl's last step still has radish")
Check.equal(edit("bake-gratin", "split the last").steps.count, 7, "the gratin's steps")

Check.finish("Real model output")
SWIFT
run_with_core "$out/main.swift" "$core_root/test/fixtures/model-output"
