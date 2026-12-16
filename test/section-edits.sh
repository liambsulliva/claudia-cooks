#!/bin/sh
# adds, changes and removes the optional sections of a recipe, such as Storage, and reviews each one on its own
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

let written = """
T: Potato Gratin
S: A creamy bake.
I:
1. 2 lb | potatoes
2. 1 cup | cream
P:
1. Slice the potatoes.
2. Bake until golden.
K:
1. Slice them thin.
N: 6 servings, 345 kcal, 5 P, 40 C, 18 F
X: Layers: Potatoes > Cream
X: Storage: Chill in an airtight container.
X: Serving ideas: Serve with a salad.
"""
let base = RecipeResponseParser.recipe(from: written)!
let storage = "Storage: Chill in an airtight container."
let serving = "Serving ideas: Serve with a salad."
func edits(_ text: String, of recipe: GeneratedRecipe = base) -> [RecipeEditToolCall] { RecipeResponseParser.edits(from: text, to: recipe) }
func result(_ text: String, of recipe: GeneratedRecipe = base) -> GeneratedRecipe { RecipeEditToolCallApplier.apply(edits(text, of: recipe), to: recipe).recipe }
Check.equal(base.figureLines, [storage, serving], "the sections of the base")

// MARK: - Edit lines

let frozen = ["Storage: Freeze it.", serving]
for line in [
    "set X: Storage: Freeze it.", "replace X: Storage: Freeze it.", "add X: Storage: Freeze it.", "update X: Storage: Freeze it.", "X: Storage: Freeze it.",
    "SET x: storage: Freeze it.", "- set X: Storage: Freeze it.", "1. set X: Storage: Freeze it.", "**set X:** Storage: Freeze it.", "set X: **Storage:** Freeze it.",
    "set X： Storage： Freeze it.", "replace X2: Storage: Freeze it.", "set X[2]: Storage: Freeze it.", "replace X2: Freeze it.", "replace X3: Storage: Freeze it.",
    "set section: Storage: Freeze it.", "replace section Storage: Freeze it.", "set the Storage section to: Freeze it.", "change Storage section to Freeze it.",
    "set Storage: Freeze it.", "Storage: Freeze it.", "set X: Storage -> Freeze it.", "set X: Storage - Freeze it.", "set extras: Storage: Freeze it.",
    "replace X: Storage: Chill in an airtight container. -> Storage: Freeze it.", "remove X: Storage\\nadd X: Storage: Freeze it."
] { Check.equal(result(line.replacingOccurrences(of: "\\n", with: "\n")).figureLines, frozen, line) }
for line in [
    "remove X: Storage", "remove X: storage", "delete X: Storage", "remove X2", "remove X 2", "- remove X: Storage", "remove X: Storage: Chill in an airtight container.",
    "remove Storage", "remove the Storage section", "remove section Storage", "delete section: Storage", "drop X: Storing", "remove X: **Storage**"
] { Check.equal(result(line).figureLines, [serving], line) }
for (line, sections) in [
    ("add X: Equipment: A baking dish.", [storage, serving, "Equipment: A baking dish."]), ("set X: Equipment: A baking dish.", [storage, serving, "Equipment: A baking dish."]),
    ("add X: Make ahead: Slice the day before.", [storage, serving, "Make ahead: Slice the day before."]), ("set X: Serving: Serve with bread.", [storage, "Serving: Serve with bread."]),
    ("add X: Serving: Serve with bread.", [storage, serving, "Serving: Serve with bread."]), ("remove X: Storage and Serving ideas", []), ("remove X: Equipment", [storage, serving]),
    ("add X: Equipment: A dish.\nadd X: Equipment: A pan.", [storage, serving, "Equipment: A pan."]), ("remove X: Storage\nremove X: Serving", []),
    ("set X: Timeline: mix -> bake", [storage, serving, "Timeline: mix -> bake"]), ("add X: Reheating: Warm at 5:30 to serve.", [storage, serving, "Reheating: Warm at 5:30 to serve."]),
    ("add X: Storage: ", [storage, serving]), ("remove X", [storage, serving]), ("set X: Storage", [storage, serving]), ("add extra salt", [storage, serving]),
    ("add X: 保存: 冷蔵庫で2日", [storage, serving, "保存: 冷蔵庫で2日"]), ("set X: Bake time table: cut | time; thick | 35", [storage, serving])
] as [(String, [String])] { Check.equal(result(line).figureLines, sections, line) }

// the Layers line keeps its own call, and a section edit never touches it
for line in ["set X: Layers: Cream > Potatoes", "X: Layers: Cream > Potatoes", "add X: Layers: Cream > Potatoes", "set layers: Cream > Potatoes", "replace X1: Cream > Potatoes", "set X: Cream > Potatoes"] {
    Check.equal(edits(line).map(\.name), ["set_layers"], line)
    Check.equal(result(line).extras, ["Layers: Cream > Potatoes", storage, serving], line)
}
Check.equal(result("remove X1").extras, base.extras, "a section edit that names the Layers line")
let mixed = result("set X: Storage: Freeze it.\nset X: Layers: Cream > Potatoes\nremove X3\nadd K1: Use a mandoline.")
Check.equal(mixed.extras, ["Layers: Cream > Potatoes", "Storage: Freeze it."], "sections, layers and a tip at once")
Check.equal(mixed.tips.count, 2, "the tip beside the sections")

// one section needs no name, and lines about the food are no sections
var single = base
single.figureLines = [storage]
Check.equal(result("set X: Freeze it.", of: single).figureLines, ["Storage: Freeze it."], "a section edit with no heading")
for line in ["replace wine with stock", "Add garnish and serve.", "Remove garnish", "add wine: 1 cup", "Tip: use less salt", "I changed the storage."] {
    Check.equal(result(line), base, line)
}
var wine = base
wine.figureLines.append("Wine: A dry white.")
Check.equal(result("remove X: Wine", of: wine).figureLines, [storage, serving], "a wine section")

// MARK: - Tool calls

for text in [
    #"{"name":"replace_section","arguments":{"heading":"Storage","to":"Freeze it."}}"#, #"{"name":"set_section","arguments":{"to":"Storage: Freeze it."}}"#,
    #"{"name":"replace_section","arguments":{"title":"Storage","body":"Freeze it."}}"#, #"{"name":"update_section","arguments":{"section":"Storage","text":"Freeze it."}}"#,
    #"{"name":"add_section","arguments":{"index":1,"heading":"Storage","to":"Storage: Freeze it."}}"#, #"{"name":"replaceSection","arguments":{"name":"Storage","content":"Freeze it."}}"#,
    #"{"name":"replace_section","arguments":{"section":{"heading":"Storage","body":"Freeze it."}}}"#, #"{"name":"set_extra","arguments":{"value":"Storage: Freeze it."}}"#,
    #"{"name":"replace_section","heading":"Storage","to":"Freeze it."}"#, #"{"action":"replace","section":"Storage","to":"Freeze it."}"#,
    #"{"action":"replace","target":"storage","value":"Freeze it."}"#, #"{"name":"set_storage","arguments":{"to":"Freeze it."}}"#, #"{"storage":"Freeze it."}"#,
    #"{"replace_section":{"heading":"Storage","to":"Freeze it."}}"#, #"[{"name":"replace_section","arguments":"{\"heading\":\"Storage\",\"to\":\"Freeze it.\"}"}]"#,
    #"{"name":"replace_section","arguments":{"from":"Storage: Chill in an airtight container.","to":"Storage: Freeze it."}}"#,
    #"{"name":"replace_section","arguments":{"heading":"Storage","lines":["Freeze","it."]}}"#
] { Check.equal(result(text).figureLines, frozen, text) }
for text in [
    #"{"name":"remove_section","arguments":{"heading":"Storage"}}"#, #"{"name":"remove_section","arguments":{"from":"Storage"}}"#, #"{"name":"delete_section","arguments":{"index":2}}"#,
    #"{"name":"remove_section","arguments":{"from":"Storage: Chill in an airtight container."}}"#, #"{"action":"remove","section":"Storage"}"#, #"{"name":"remove_storage"}"#
] { Check.equal(result(text).figureLines, [serving], text) }
Check.equal(result(#"{"name":"replace_section","arguments":{"heading":"Layers","to":"Cream > Potatoes"}}"#).layersLine, "Cream > Potatoes", "layers written as a section")
Check.equal(edits(#"{"name":"add_extra_ingredient","arguments":{"to":"1 tsp salt"}}"#).map(\.name), ["add_ingredient"], "an extra ingredient")

// MARK: - A recipe written again

let rewrite = written.replacingOccurrences(of: "Chill in an airtight container.", with: "Freeze it.")
Check.equal(outline(edits(rewrite)), ["replace_section 2 Storage: Freeze it."], "a changed section")
Check.equal(outline(edits(written + "\nX: Equipment: A dish.")), ["add_section 3 Equipment: A dish."], "a new section")
Check.equal(edits(written.replacingOccurrences(of: "\nX: \(serving)", with: "")).map(\.name), ["remove_section"], "a section left out")
Check.equal(edits(written), [], "the same recipe")
Check.equal(outline(edits(written.replacingOccurrences(of: "Potatoes > Cream", with: "Cream > Potatoes"))), ["set_layers Cream > Potatoes"], "changed layers")
let swapped = written.replacingOccurrences(of: "X: \(storage)\nX: \(serving)", with: "X: \(serving)\nX: \(storage)")
Check.equal(edits(swapped), [], "the sections in another order")
for part in ["\nN:", "\nK:", "\nP:"] {
    let cut = String(written[..<written.range(of: part)!.lowerBound])
    Check.that(!edits(cut).contains { $0.name.hasSuffix("section") }, "a rewrite cut before \(part) takes out sections")
}
Check.equal(result(written + "\n\nset X: Storage: Freeze it.\nremove X: Serving ideas").figureLines, ["Storage: Freeze it."], "section edits after a rewrite")
Check.equal(result(written + "\n\nremove X: Storage").figureLines, [serving], "a section removed after a rewrite")
let json = #"{"title":"Potato Gratin","summary":"A creamy bake.","ingredients":["2 lb potatoes","1 cup cream"],"steps":["Slice the potatoes.","Bake until golden."],"tips":["Slice them thin."],"extras":["Storage: Freeze it.","Serving ideas: Serve with a salad."]}"#
Check.equal(result(json).figureLines, frozen, "a rewrite as JSON")

// the model's own rewrite of the gratin brings its storage section to the page
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func reply(_ name: String) -> String { try! String(contentsOf: folder.appendingPathComponent("\(name).txt"), encoding: .utf8) }
var gratin = RecipeResponseParser.recipe(from: reply("bake-gratin"))!
for extras in [gratin.extras, [], ["Storage: Eat at once."]] {
    gratin.extras = extras
    let edited = result(reply("edit-steps"), of: gratin)
    Check.equal(edited.extras, ["Storage: Chill in airtight container"], "edit-steps over \(extras)")
    Check.that(RecipeMarkdownRenderer.render(recipe: edited, framework: .bakes).contains("<h2>Storage</h2><p>Chill in airtight container</p>"), "edit-steps: the page has no storage section")
}

// MARK: - The review

func edit(_ review: inout RecipeEditPendingDiff, _ text: String) {
    let patch = RecipeEditToolCallApplier.apply(edits(text, of: review.proposedRecipe), to: review.proposedRecipe)
    review.merge(patch.changes)
    Check.equal(review.proposedRecipe, patch.recipe, "the review after \(text)")
}
let start = RecipeEditPendingDiff(recipe: base)
Check.that(!start.hasChanges && start.acceptedRecipe == base && start.proposedRecipe == base, "a fresh review")
var review = start
edit(&review, "set X: Storage: Freeze it.\nremove X: Serving\nadd X: Equipment: A <deep> dish.\nset T: Best Gratin")
Check.equal(review.changes.map(\.section), [.title, .extras, .extras, .extras], "one change for each section")
Check.equal(review.changes.map(\.before), ["Potato Gratin", storage, serving, nil], "the old sections")
Check.equal(review.changes.map(\.after), ["Best Gratin", "Storage: Freeze it.", nil, "Equipment: A <deep> dish."], "the new sections")

let body = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bakes, isReviewEnabled: true)
for change in review.changes { Check.that(body.contains("data-change-id=\"\(change.id.uuidString)\""), "no buttons for \(change)") }
Check.that(body.contains("<h2>Storage</h2>\n<p data-diff=\"replaced\"") && body.contains("<del>Chill") && body.contains("<ins>Freeze"), "the changed section\n\(body)")
Check.that(body.contains("<h2>Serving ideas</h2>\n<p data-diff=\"removed\""), "the removed section")
Check.that(body.contains("<h2>Equipment</h2>\n<p data-diff=\"added\"") && body.contains("A &lt;deep&gt; dish."), "the added section")
Check.that(!body.contains("<figure data-recipe="), "an unchanged copy of a changed section")
Check.equal(RecipeMarkdownDiffRenderer.body(pendingDiff: start, framework: .bakes, isReviewEnabled: true).components(separatedBy: "<figure data-recipe=").count - 1, 2, "unchanged sections")

// each one is accepted or rejected alone
let ids = review.changes.map(\.id)
var one = review
Check.that(one.accept(ids[1]), "accepting the storage section")
Check.equal(one.acceptedRecipe.figureLines, ["Storage: Freeze it.", serving], "one accepted section")
Check.that(one.reject(ids[2]) && one.reject(ids[3]), "rejecting the others")
Check.equal(one.proposedRecipe.figureLines, ["Storage: Freeze it.", serving], "the others rejected")
Check.equal(one.changes.map(\.section), [.title], "what is left to review")
var all = review
for id in ids { all.accept(id) }
Check.equal(all.acceptedRecipe, review.proposedRecipe, "every change accepted")
Check.that(!all.hasChanges, "changes left after accepting all")
var none = review
for id in ids { none.reject(id) }
Check.equal(none.proposedRecipe, base, "every change rejected")

// a queued edit of a section in review stays one change, and one that puts it back leaves none
var queued = start
edit(&queued, "set X: Storage: Freeze it.")
let id = queued.changes[0].id
edit(&queued, "set X: Storage: Eat at once.")
Check.equal(queued.changes, [RecipeEditPendingChange(id: id, section: .extras, before: storage, after: "Storage: Eat at once.")], "two edits of one section")
edit(&queued, "add X: Equipment: A dish.")
edit(&queued, "set X: Equipment: A pan.\nset X: \(storage)")
Check.equal(queued.changes.map(\.after), ["Equipment: A pan."], "an edited addition")
edit(&queued, "remove X: Equipment")
Check.that(!queued.hasChanges, "an addition taken out again")
edit(&queued, "remove X: Storage")
edit(&queued, "add X: Storage: Back again.")
Check.equal(queued.proposedRecipe.figureLines, [serving, "Storage: Back again."], "a section removed, then added")
for change in queued.changes { queued.reject(change.id) }
Check.equal(queued.proposedRecipe, base, "a section removed, then added, both rejected")

Check.finish("Section edits")
SWIFT
run_with_core "$out/main.swift" "$core_root/test/fixtures/model-output"
