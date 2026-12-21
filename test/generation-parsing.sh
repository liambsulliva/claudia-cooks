#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

func recipe(_ text: String) -> GeneratedRecipe? { RecipeResponseParser.recipe(from: text) }

// MARK: - One recipe, written every way a model writes one

let whole = """
title: Lemon Chicken
        summary: A bright weeknight dinner.
        ingredients: ["1 lb|chicken|breast", "2 tbsp|olive oil|"]
        steps: ["Heat the oil.", "Cook the chicken until golden."]
        tips: ["Rest the chicken."]
        extras: ["Storage: Chill overnight"]
        macros: 4/520/38/42/22
"""
let plain = """
T: Lemon Chicken
S: A bright weeknight dinner.
I:
1. 1 lb | chicken | breast
2. 2 tbsp | olive oil
P:
1. Heat the oil.
2. Cook the chicken until golden.
K:
1. Rest the chicken.
X: Storage: Chill overnight
N: 4 servings, 520 kcal, 38 P, 42 C, 22 F
"""
func swapped(_ pairs: [(String, String)]) -> String {
    pairs.reduce(plain) { text, pair in
        Check.that(text.contains(pair.0), "the sample has no \(pair.0)")
        return text.replacingOccurrences(of: pair.0, with: pair.1)
    }
}
func labels(_ title: String, _ summary: String, _ ingredients: String, _ steps: String, _ tips: String, _ extra: String = "X:", _ nutrition: String = "N:") -> String {
    plain.components(separatedBy: "\n").map { line in
        if line.hasPrefix("T:") { return title + line.dropFirst(2) }
        if line.hasPrefix("S:") { return summary + line.dropFirst(2) }
        if line == "I:" { return ingredients }
        if line == "P:" { return steps }
        if line == "K:" { return tips }
        if line.hasPrefix("X:") { return extra + line.dropFirst(2) }
        if line.hasPrefix("N:") { return nutrition + line.dropFirst(2) }
        return line
    }.joined(separator: "\n")
}
let bullets = plain.replacingOccurrences(of: #"(?m)^\d\. "#, with: "- ", options: .regularExpression)
let variants: [(String, String)] = [
    ("as asked", plain),
    ("bold markers", labels("**T:**", "**S:**", "**I:**", "**P:**", "**K:**", "**X:**", "**N:**")),
    ("bold letters", labels("**T**:", "**S**:", "**I**:", "**P**:", "**K**:", "**X**:", "**N**:")),
    ("code marks", labels("`T:`", "`S:`", "`I:`", "`P:`", "`K:`", "`X:`", "`N:`")),
    ("heading markers", labels("# T:", "## S:", "## I:", "## P:", "## K:", "X:", "## N:")),
    ("quoted", plain.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")),
    ("lowercase markers", labels("t:", "s:", "i:", "p:", "k:", "x:", "n:")),
    ("space before the colon", labels("T :", "S :", "I :", "P :", "K :", "X :", "N :")),
    ("wide colons", labels("T：", "S：", "I：", "P：", "K：", "X：", "N：")),
    ("dashes", labels("T -", "S -", "I", "P", "K")),
    ("dots", labels("T.", "S.", "I.", "P.", "K.")),
    ("words", labels("Title:", "Summary:", "Ingredients:", "Steps:", "Tips:", "Extras:", "Nutrition:")),
    ("shouting", labels("TITLE:", "SUMMARY:", "INGREDIENTS", "INSTRUCTIONS", "TIPS")),
    ("bold words", labels("**Title:**", "**Description:**", "**Ingredients**", "**Directions**", "**Notes**", "X:", "**Nutrition:**")),
    ("other words", labels("Recipe Name:", "About this dish\nSummary:", "What you'll need:", "Method:", "Chef's tips:", "Extra:", "Nutrition (per serving):")),
    ("notes on labels", labels("Title:", "Summary:", "Ingredients (serves 4):", "Instructions (25 minutes):", "Tips & Notes:", "X:", "Macros:")),
    ("sentences as labels", labels("Title:", "Summary:", "Here are the ingredients:", "Follow these steps:", "Some helpful tips:")),
    ("bullets", bullets),
    ("starred bullets", bullets.replacingOccurrences(of: "- ", with: "* ")),
    ("dotted bullets", bullets.replacingOccurrences(of: "- ", with: "• ")),
    ("plus bullets", bullets.replacingOccurrences(of: "- ", with: "+ ")),
    ("checkboxes", bullets.replacingOccurrences(of: "- ", with: "- [ ] ")),
    ("brackets", plain.replacingOccurrences(of: #"(?m)^(\d)\. "#, with: "$1) ", options: .regularExpression)),
    ("round brackets", plain.replacingOccurrences(of: #"(?m)^(\d)\. "#, with: "($1) ", options: .regularExpression)),
    ("no space after numbers", plain.replacingOccurrences(of: #"(?m)^(\d)\. (?=\D)"#, with: "$1.", options: .regularExpression)),
    ("bold numbers", plain.replacingOccurrences(of: #"(?m)^(\d)\. "#, with: "**$1.** ", options: .regularExpression)),
    ("step words", swapped([("1. Heat", "Step 1: Heat"), ("2. Cook", "Step 2: Cook")])),
    ("bold step words", swapped([("1. Heat", "**Step 1:** Heat"), ("2. Cook", "**Step 2:** Cook")])),
    ("step headings", swapped([("1. Heat", "### Step 1\nHeat"), ("2. Cook", "### Step 2\nCook")])),
    ("circled numbers", swapped([("1. Heat", "① Heat"), ("2. Cook", "② Cook")])),
    ("wrapped lines", swapped([("until golden", "\n   until golden")])),
    ("blank lines", plain.replacingOccurrences(of: "\n", with: "\n\n")),
    ("windows line breaks", plain.replacingOccurrences(of: "\n", with: "\r\n")),
    ("escaped line breaks", plain.replacingOccurrences(of: "\n", with: "\\n")),
    ("a fence", "```\n\(plain)\n```"),
    ("a fence with a name", "```text\n\(plain)\n```"),
    ("chatter", "Sure! Here's your recipe:\n\n\(plain)\n\nEnjoy your meal!"),
    ("chatter around a fence", "Here is the recipe:\n\n```\n\(plain)\n```\n\nEnjoy! Let me know if you'd like changes."),
    ("chatter after a tip", swapped([("1. Rest the chicken.", "1. Rest the chicken.\n\nEnjoy your meal!")])),
    ("rules between parts", swapped([("\nI:", "\n---\nI:"), ("\nP:", "\n***\nP:"), ("\nK:", "\n===\nK:")])),
    ("emoji labels", labels("🍋 Title:", "📝 Summary:", "🛒 Ingredients:", "👩‍🍳 Instructions:", "💡 Tips:")),
    ("thinking", "<think>Maybe I: rice\nT: Nope\n</think>\n\(plain)"),
    ("thinking that never closed", "<think>\n\(plain)"),
    ("thinking that never opened", "T: Nope\nI:\n1. 1 cup | sand\n</think>\n\(plain)"),
    ("control tokens", "<bos><start_of_turn>model\n\(plain)<end_of_turn>"),
    ("invisible characters", "\u{FEFF}" + plain.replacingOccurrences(of: "T: ", with: "T:\u{00A0}\u{200B}")),
    ("a quoted title", swapped([("Lemon Chicken", "\"Lemon Chicken\"")])),
    ("a bold title", swapped([("T: Lemon Chicken", "T: **Lemon Chicken**")])),
    ("a repeated title", swapped([("\nP:", "\nT: Lemon Chicken\nP:")])),
    ("a label on its own line", labels("Title:\n", "Summary:\n", "Ingredients:", "Steps:", "Tips:")),
    ("a nutrition letter on its own line", swapped([("N: 4", "N\n4")])),
    ("a bold nutrition letter on its own line", swapped([("N: 4", "**N**\n4")])),
    ("a nutrition letter with no colon", swapped([("N: 4", "N 4")])),
    ("a nutrition letter in the list", swapped([("X: Storage: Chill overnight\nN: 4", "2. N\n4"), ("K:", "X: Storage: Chill overnight\nK:")])),
    ("nutrition as a tip", swapped([("X: Storage: Chill overnight\nN: 4", "2. N: 4"), ("K:", "X: Storage: Chill overnight\nK:")])),
    ("nutrition as a section", swapped([("N: 4", "X: N: 4")])),
    ("nutrition as a bold section", swapped([("N: 4", "X: **N:** 4")])),
    ("a section letter over the nutrition", swapped([("N: 4", "X: N\n4")])),
    ("nutrition in a list of sections", swapped([("X: Storage: Chill overnight\nN: 4", "X:\n1. Storage: Chill overnight\n2. N: 4")])),
    ("a second recipe", plain + "\n\n" + plain.replacingOccurrences(of: "Lemon Chicken", with: "Lime Chicken"))
]
for (name, text) in variants { Check.equal(outline(recipe(text)), whole, name) }

// a serving count and nothing else, as the prompt asks for while the app works out the nutrition
let start = "T: Bowl\nI:\n1. 1 cup | rice\nP:\n1. Cook.\nK:\n1. Rest it."
for count in ["N: 2 servings", "N\n2 servings", "N\n\n2 servings", "N 2 servings", "X: N: 2 servings", "X: N:\n2 servings", "X: N\n2 servings", "2. N\n2 servings", "2. N: 2 servings",
              "2 servings", "\n2 servings", "Serves 2", "X: Servings: 2", "X: Storage: Chill.\nN\n2 servings", "X: Storage: Chill.\nX: N: 2 servings", "X: Storage: Chill.\n2 servings"] {
    let name = count.debugDescription
    let found = recipe(start + "\n" + count)
    Check.equal(found?.macros, RecipeMacros(servings: 2), "the count in \(name)")
    Check.equal(found?.tips, ["Rest it."], "the tips before \(name)")
    Check.equal(found?.extras, count.contains("Chill") ? ["Storage: Chill."] : [], "the sections before \(name)")
    let text = start + "\n" + count
    for end in text.indices.dropFirst() where end > text.index(text.startIndex, offsetBy: start.count) {
        let partial = RecipeResponseParser.recipe(from: String(text[..<end]), isComplete: false)
        Check.equal(partial?.tips, ["Rest it."], "the tips at \(text[start.endIndex..<end].debugDescription)")
        Check.that(partial?.extras.contains { $0.hasPrefix("N") } != true, "a section at \(text[start.endIndex..<end].debugDescription)")
    }
}
Check.equal(recipe("T: Bowl\nI:\n1. 1 cup | rice\nP:\n1. Divide into\n4 portions.\n2. Serve.")?.steps, ["Divide into 4 portions.", "Serve."], "a count that ends a step")
Check.equal(recipe(start + "\nX: Nuts: Toast 2 handfuls\nX: Nutrition: High in fiber\nX: Serving: 2 lemon wedges")?.extras,
            ["Nuts: Toast 2 handfuls", "Nutrition: High in fiber", "Serving: 2 lemon wedges"], "sections that are no count")
Check.equal(RecipeResponseParser.recipe(from: #"{"title":"Bowl","ingredients":["1 cup rice"],"steps":["Cook."],"extras":["Storage: Chill","N: 2 servings"]}"#).map { [$0.extras, ["\($0.macros?.servings ?? 0)"]] },
            [["Storage: Chill"], ["2"]], "nutrition among the sections of a JSON reply")

// the parts in another order
let parts = [["T: Lemon Chicken"], ["S: A bright weeknight dinner."], Array(plain.components(separatedBy: "\n")[2...4]),
             Array(plain.components(separatedBy: "\n")[5...7]), Array(plain.components(separatedBy: "\n")[8...9]),
             ["X: Storage: Chill overnight"], ["N: 4 servings, 520 kcal, 38 P, 42 C, 22 F"]]
for order in [[1, 0, 2, 3, 4, 5, 6], [0, 6, 2, 3, 4, 5, 1], [2, 3, 4, 0, 1, 5, 6], [0, 1, 3, 2, 4, 6, 5], [6, 5, 4, 3, 2, 1, 0]] {
    Check.equal(outline(recipe(order.map { parts[$0].joined(separator: "\n") }.joined(separator: "\n\n"))), whole, "parts in the order \(order)")
}

// the app's other languages
let languages: [(String, String)] = [
    ("spanish", labels("Título:", "Descripción:", "Ingredientes:", "Preparación:", "Consejos:")),
    ("french", labels("Titre :", "Description :", "Ingrédients :", "Étapes :", "Astuces :")),
    ("german", labels("Titel:", "Beschreibung:", "Zutaten:", "Zubereitung:", "Tipps:", "X:", "Nährwerte:")),
    ("italian", labels("Titolo:", "Descrizione:", "Ingredienti:", "Procedimento:", "Consigli:")),
    ("portuguese", labels("Título:", "Descrição:", "Ingredientes:", "Modo de preparo:", "Dicas:")),
    ("japanese", labels("タイトル：", "概要：", "材料：", "作り方：", "コツ：")),
    ("korean", labels("제목:", "요약:", "재료:", "만드는 법:", "팁:")),
    ("chinese", labels("标题：", "简介：", "材料：", "步骤：", "小贴士：")),
    ("dutch", labels("Titel:", "Omschrijving:", "Ingrediënten:", "Bereidingswijze:", "Opmerkingen:"))
]
for (name, text) in languages { Check.equal(outline(recipe(text)), whole, "labels in \(name)") }

// MARK: - Plain markdown, and replies with less in them

let markdown = """
# Lemon Chicken

A bright weeknight dinner.

**Prep time:** 10 minutes

## Ingredients

- 1 lb chicken
- 2 tbsp olive oil

## Instructions

1. Heat the oil.
2. Cook the chicken until golden.

## Storage

Chill overnight.

## Tips

- Rest the chicken.
"""
let fromMarkdown = """
title: Lemon Chicken
        summary: A bright weeknight dinner.
        ingredients: ["1 lb|chicken|", "2 tbsp|olive oil|"]
        steps: ["Heat the oil.", "Cook the chicken until golden."]
        tips: ["Rest the chicken."]
        extras: ["Storage: Chill overnight."]
        macros: none
"""
Check.equal(outline(recipe(markdown)), fromMarkdown, "plain markdown")
Check.equal(outline(recipe(markdown.replacingOccurrences(of: "## ", with: "### "))), fromMarkdown, "deeper headings")
Check.equal(outline(recipe(markdown.replacingOccurrences(of: #"(?m)^## (.*)$"#, with: "**$1**", options: .regularExpression))), fromMarkdown, "bold headings")
Check.equal(outline(recipe(markdown.replacingOccurrences(of: #"(?m)^#+ "#, with: "", options: .regularExpression)
    .replacingOccurrences(of: "Storage\n\nChill", with: "Storage: Chill"))), fromMarkdown, "no heading marks at all")
Check.equal(outline(recipe("Absolutely! Here's a simple one.\n\n" + markdown)), fromMarkdown, "markdown after chatter")

let grouped = recipe("T: Bowl\nI:\n- 1 cup | rice\nFor the sauce:\n- 2 tbsp | soy sauce\n**For the topping**\n- 1 | lime\nP:\n1. Cook.")
Check.equal(grouped?.ingredientEntries.map(\.name), ["rice", "soy sauce", "lime"], "ingredients in groups")
Check.equal(recipe("T: Bowl\nI: 1 cup | rice\nP: Cook the rice.\nK: Rest it.").map(outline), outline(recipe("T: Bowl\nI:\n1. 1 cup | rice\nP:\n1. Cook the rice.\nK:\n1. Rest it.")), "a first item beside its label")
let unmarked = recipe("T: Bowl\nI:\n1 cup | rice\n2 | eggs\nP:\nHeat the oil.\nCook the rice\nuntil soft.\n\nServe.")
Check.equal(unmarked?.steps, ["Heat the oil.", "Cook the rice until soft.", "Serve."], "steps with no marks")
Check.equal(recipe("T: Bowl\nI:\n1. 1 cup | rice\nP:\n1. Cook.\nNote: watch the heat.\n2. Serve.").map { $0.steps + $0.tips }, ["Cook.", "Serve.", "watch the heat."], "a note between steps")
Check.equal(recipe("T: Bowl\nS: Good.\nI:\n1. 1 cup | rice\nP:\n1. Mix.\nS: no, really\n2. Cook.").map { [$0.summary] + $0.steps }, ["Good.", "Mix.", "Cook."], "a summary label among the steps")
Check.equal(recipe("T: Bowl\nI:\n1. 1 cup | rice\nP:\n1. Mix.\n2. Note: do not stir.").map(\.steps), ["Mix.", "Note: do not stir."], "a label word inside a step")
Check.equal(recipe("I:\n1. 1 cup | rice\nP:\n1. Cook.")?.title, "Rice", "a recipe with no name")
for text in ["", "   ", "I'm sorry, I can't help with that.", "Sure! What would you like to cook?"] {
    Check.that(recipe(text)?.hasMinimumRecipeContent != true, "\"\(text)\" read as a recipe")
}

// MARK: - JSON

let json = """
{"title": "Lemon Chicken", "summary": "A bright weeknight dinner.", "ingredients": [{"quantity": "1 lb", "name": "chicken", "variant": "breast"}, \
{"quantity": "2 tbsp", "name": "olive oil"}], "steps": ["Heat the oil.", "Cook the chicken until golden."], "tips": ["Rest the chicken."], \
"extras": ["Storage: Chill overnight"], "macros": {"servings": 4, "calories": 520, "protein_g": 38, "carbs_g": 42, "fat_g": 22}}
"""
func edited(_ pairs: (String, String)...) -> String {
    pairs.reduce(json) { text, pair in
        Check.that(text.contains(pair.0), "the JSON sample has no \(pair.0)")
        return text.replacingOccurrences(of: pair.0, with: pair.1)
    }
}
let jsonVariants: [(String, String)] = [
    ("as asked", json),
    ("a fence", "```json\n\(json)\n```"),
    ("a shouted fence", "```JSON\n\(json)\n```"),
    ("chatter with quotes", "Here is your \"Lemon Chicken\" recipe:\n```json\n\(json)\n```\nEnjoy!"),
    ("thinking", "<think>{\"title\": \"Nope\"}</think>\(json)"),
    ("trailing commas", edited(("\"olive oil\"}]", "\"olive oil\"},]"), ("golden.\"]", "golden.\",]"), ("chicken.\"]", "chicken.\",]"), ("22}}", "22,},}"))),
    ("single quotes", json.replacingOccurrences(of: "\"", with: "'")),
    ("curly quotes", json.replacingOccurrences(of: #""([^"]*)""#, with: "“$1”", options: .regularExpression)),
    ("bare keys", json.replacingOccurrences(of: #""(\w+)":"#, with: "$1:", options: .regularExpression)),
    ("comments", edited(("\"steps\":", "// the method\n\"steps\": /* two */"))),
    ("missing commas", edited(("\"Heat the oil.\", ", "\"Heat the oil.\"\n"))),
    ("a missing bracket", edited(("\"olive oil\"}]", "\"olive oil\"]"))),
    ("a missing end", String(json.dropLast(2))),
    ("no opening brace", String(json.dropFirst())),
    ("capital keys", edited(("\"title\"", "\"Title\""), ("\"ingredients\"", "\"Ingredients\""), ("\"steps\"", "\"Steps\""), ("\"quantity\"", "\"Quantity\""), ("\"name\"", "\"Name\""))),
    ("other keys", edited(("\"title\"", "\"recipe_name\""), ("\"summary\"", "\"description\""), ("\"steps\"", "\"instructions\""), ("\"tips\"", "\"notes\""), ("\"macros\"", "\"nutrition\""), ("\"quantity\"", "\"amount\""), ("\"name\"", "\"item\""))),
    ("a wrapper", "{\"recipe\": \(json)}"),
    ("a list of one", "[\(json)]"),
    ("separate units", edited(("\"1 lb\"", "\"1\", \"unit\": \"lb\""), ("\"2 tbsp\"", "2, \"unit\": \"tbsp\""))),
    ("step objects", edited(("\"Heat the oil.\"", "{\"step\": 1, \"text\": \"Heat the oil.\"}"), ("\"Cook the chicken until golden.\"", "{\"number\": 2, \"instruction\": \"Cook the chicken until golden.\"}"))),
    ("numbered steps", edited(("\"Heat", "\"1. Heat"), ("\"Cook", "\"Step 2: Cook"))),
    ("steps in one string", edited(("[\"Heat the oil.\", \"Cook the chicken until golden.\"]", "\"1. Heat the oil. 2. Cook the chicken until golden.\""))),
    ("steps by number", edited(("[\"Heat the oil.\", \"Cook the chicken until golden.\"]", "{\"1\": \"Heat the oil.\", \"2\": \"Cook the chicken until golden.\"}"))),
    ("extras as an object", edited(("[\"Storage: Chill overnight\"]", "{\"storage\": \"Chill overnight\"}"))),
    ("macros outside", edited(("\"macros\": {", ""), ("22}}", "22}"))),
    ("one object per part", "{\"title\": \"Lemon Chicken\", \"summary\": \"A bright weeknight dinner.\"}\n{" + json.components(separatedBy: "dinner.\", ")[1])
]
for (name, text) in jsonVariants { Check.equal(outline(recipe(text)), whole, "JSON with \(name)") }

Check.equal(recipe(#"{"title":"The "Best" Bowl","ingredients":["1 cup rice"],"steps":["Say "go", then stir."]}"#).map { [$0.title] + $0.steps },
            [#"The "Best" Bowl"#, #"Say "go", then stir."#], "quotes inside text")
Check.equal(recipe(#"{'title':'Chef's Bowl','ingredients':['1 cup rice'],'steps':['Don't stir.']}"#).map { [$0.title] + $0.steps }, ["Chef's Bowl", "Don't stir."], "apostrophes in single quotes")
Check.equal(recipe(#"{"title":"Bowl","ingredients":"2 cups rice, 1 lb chicken","steps":["Cook."]}"#)?.ingredientEntries.map(\.name), ["rice", "chicken"], "ingredients in one string")
Check.equal(recipe(#"{"title":"Bowl","ingredients":{"rice":"2 cups","chicken":"1 lb"},"steps":["Cook."]}"#)?.ingredients, ["2 cups rice", "1 lb chicken"], "ingredients by name")
Check.equal(recipe(#"{"title":"Bowl","ingredients":{"main":["2 cups rice"],"sauce":[{"quantity":"1 tbsp","name":"soy sauce"}]},"steps":["Cook."]}"#)?.ingredients, ["2 cups rice", "1 tbsp soy sauce"], "ingredients in groups")
Check.equal(recipe(#"{"title":"Caf\u00e9 \ud83c\udf4b","ingredients":["1 lime"],"steps":["a\/b"]}"#).map { [$0.title] + $0.steps }, ["Café 🍋", "a/b"], "escapes")
let cut = GeneratedRecipe.decodePartialAssistantResponse(#"{"steps":["Sear.","Simmer.",],"tips":["Rest."#)
Check.equal(cut.map { [$0.steps, $0.tips] }, [["Sear.", "Simmer."], ["Rest."]], "steps that end before the tips")

// MLX asks for one part at a time
Check.equal(RecipeResponseParser.recipe(from: #"[{"quantity":"2 cups","name":"rice"}]"#, expecting: .ingredients)?.ingredients, ["2 cups rice"], "a bare list of ingredients")
Check.equal(RecipeResponseParser.recipe(from: "- 2 cups rice\n- 1 lime", expecting: .ingredients)?.ingredients, ["2 cups rice", "1 lime"], "ingredients with no label")
Check.equal(RecipeResponseParser.recipe(from: "1. Heat.\n2. Cook.", expecting: .steps)?.steps, ["Heat.", "Cook."], "steps with no label")
Check.equal(RecipeResponseParser.recipe(from: "Title: Bowl\nSummary: Quick.", expecting: .title)?.title, "Bowl", "a title as text")

// MARK: - Every prefix of a reply, as it streams in

func stream(_ name: String, _ text: String) {
    var last: GeneratedRecipe?
    for end in text.indices.dropFirst() {
        let partial = RecipeResponseParser.recipe(from: String(text[..<end]), isComplete: false)
        guard let partial else {
            Check.that(last == nil, "\(name): the recipe went away at \(text[..<end].suffix(20))")
            continue
        }
        if let last {
            Check.that(partial.ingredientEntries.count >= last.ingredientEntries.count && partial.steps.count >= last.steps.count,
                       "\(name): a line went away at \(text[..<end].suffix(20))")
            if last.hasRealTitle { Check.that(partial.title.hasPrefix(last.title), "\(name): the title went from \(last.title) to \(partial.title)") }
        }
        for line in partial.ingredients + partial.steps + [partial.title] {
            Check.that(!line.contains("\"") && !line.contains("{") && !line.contains("```"), "\(name): \(line) holds leftover marks")
        }
        last = partial
    }
}
stream("lines", plain)
stream("markdown", markdown)
stream("JSON", json)
stream("a fenced reply", "```json\n\(json)\n```")

// MARK: - Nothing is dropped in silence

for (name, text) in variants + languages + [("markdown", markdown)] {
    let report = RecipeLineFormatParser.parse(text, isComplete: true).report
    if name != "a second recipe" { Check.equal(report.unplaced, [], "unplaced lines in \(name)") }
}
Check.equal(RecipeLineFormatParser.parse("T: Bowl\nI:\n1. 1 cup | rice\n\nThese are staples.\nP:\n1. Cook.").report.unplaced, ["These are staples."], "a stray line")

// what the app writes for a fresh edit reads back as the same recipe
Check.equal(outline(RecipeLineFormatParser.parseRecipe(RecipeLineFormatParser.formatRecipe(recipe(plain)!))), whole, "the app's own format")

// MARK: - Edits

let base = recipe(plain)!
func edits(_ text: String) -> [String] { outline(RecipeResponseParser.edits(from: text, to: base)) }
let stir = ["replace_step 2 Stir well."]
Check.equal(RecipeResponseParser.edits(from: "add X: N: 2 servings", to: base).map(\.name), ["set_macros"], "nutrition added as a section")
for line in [
    "replace P2: Stir well.", "REPLACE P2: Stir well.", "Replace p2 : Stir well.", "- replace P2: Stir well.", "* replace P2: Stir well.",
    "1. replace P2: Stir well.", "**replace P2:** Stir well.", "**replace P2**: Stir well.", "`replace P2: Stir well.`", "> replace P2: Stir well.",
    "replace P2： Stir well.", "replace P 2: Stir well.", "replace P#2: Stir well.", "replace P[2]: Stir well.", "replace step 2: Stir well.",
    "Replace Step #2: Stir well.", "replace the step 2 with: Stir well.", "replace P2 with Stir well.", "replace P2 -> Stir well.",
    "replace P2 - Stir well.", "replace P2 = Stir well.", "update P2: Stir well.", "change P2: Stir well.", "change step 2 to Stir well.",
    "set P2: Stir well.", "edit P2: Stir well.", "modify instruction 2: Stir well.", "P2: Stir well.", "Step 2: Stir well.",
    "replace P2: Cook the chicken until golden. -> Stir well.", "Sure, here are the edits:\nreplace P2: Stir well.\nLet me know!",
    "```\nreplace P2: Stir well.\n```", "<think>replace P1: No.</think>replace P2: Stir well."
] { Check.equal(edits(line), stir, line) }
let more: [(String, [String])] = [
    ("set T: Lime Bowl", ["set_title Lime Bowl"]), ("T: Lime Bowl", ["set_title Lime Bowl"]), ("set title: Lime Bowl", ["set_title Lime Bowl"]),
    ("Change the title to \"Lime Bowl\"", ["set_title Lime Bowl"]), ("Title: Lime Bowl", ["set_title Lime Bowl"]), ("rename title: Lime Bowl", ["set_title Lime Bowl"]),
    ("set S: Quick.", ["set_summary Quick."]), ("update summary: Quick.", ["set_summary Quick."]),
    ("replace I2: 1 cup | tofu", ["replace_ingredient 2 1 cup tofu"]), ("replace ingredient 2: 1 cup | tofu", ["replace_ingredient 2 1 cup tofu"]),
    ("set I2: 1 cup | tofu | firm", ["replace_ingredient 2 1 cup firm tofu"]), ("add I0: 1 tsp | salt", ["add_ingredient 0 1 tsp salt"]),
    ("add I: 1 | lime", ["add_ingredient 1 lime"]), ("add ingredient: 1 | lime", ["add_ingredient 1 lime"]), ("append step: Serve.", ["add_step Serve."]),
    ("add after P1: Stir.", ["add_step 1 Stir."]), ("insert before P1: Stir.", ["add_step 0 Stir."]), ("insert a new step after step 1: Stir.", ["add_step 1 Stir."]),
    ("remove I2", ["remove_ingredient 2"]), ("- remove I2", ["remove_ingredient 2"]), ("Delete ingredient 2", ["remove_ingredient 2"]),
    ("remove I2: 2 tbsp olive oil", ["remove_ingredient 2"]), ("remove P1 and P2", ["remove_step 1", "remove_step 2"]), ("remove I1, I2", ["remove_ingredient 1", "remove_ingredient 2"]),
    ("remove steps 1-2", ["remove_step 1", "remove_step 2"]), ("drop tip 1", ["remove_tip 1"]), ("replace K1: Rest it.", ["replace_tip 1 Rest it."]), ("update note 1: Rest it.", ["replace_tip 1 Rest it."]),
    ("Pat dry: it matters", []), ("Tip: use less salt", []), ("I changed the rice.", []), ("Pound the chicken to 1 inch.", [])
]
for (line, expected) in more { Check.equal(edits(line), expected, line) }

let call = #"{"name": "replace_step", "arguments": {"index": 2, "to": "Stir well."}}"#
for (name, text) in [
    ("one call", call), ("a list", "[\(call)]"), ("an envelope", "{\"tool_calls\": [\(call)]}"), ("another envelope", "{\"edits\": [\(call)]}"),
    ("a fence", "```json\n\(call)\n```"), ("a function", "{\"type\": \"function\", \"function\": \(call)}"),
    ("arguments as text", #"{"name": "replace_step", "arguments": "{\"index\": 2, \"to\": \"Stir well.\"}"}"#),
    ("no arguments object", #"{"tool": "edit_step", "step_number": "2", "replacement": "Stir well."}"#),
    ("camel case", #"{"name": "updateStep", "parameters": {"position": 2, "newText": "Stir well."}}"#),
    ("an action and a section", #"{"action": "replace", "section": "steps", "index": 2, "value": "Stir well."}"#),
    ("a marker for an index", #"{"name": "replace_instruction", "args": {"line": "P2", "content": "Stir well."}}"#),
    ("single quotes", call.replacingOccurrences(of: "\"", with: "'")), ("a cut end", String(call.dropLast(3))),
    ("the name as a key", #"{"replace_step": {"index": 2, "text": "Stir well."}}"#),
    ("a label in the text", #"{"name": "replace_step", "arguments": {"index": 2, "to": "P2: Stir well."}}"#)
] { Check.equal(edits(text), stir, "a tool call as \(name)") }
Check.equal(edits(#"{"name":"set_title","arguments":{"to":"Lime Bowl"}}"# + "\n" + #"{"name":"remove_step","arguments":{"index":2}}"#), ["set_title Lime Bowl", "remove_step 2"], "one call per line")
Check.equal(edits(#"{"name":"replace_ingredient","arguments":{"index":2,"ingredient":{"quantity":"1 cup","name":"tofu","variant":"firm"}}}"#), ["replace_ingredient 2 1 cup firm tofu"], "an ingredient as an object")
Check.equal(edits(#"{"name":"add_ingredient","arguments":{"quantity":"1","name":"lime"}}"#), ["add_ingredient 1 lime"], "an ingredient beside its call")
Check.equal(edits(#"{"name":"replace_ingredient","arguments":{"index":2,"to":"I2: 1 cup | tofu | firm"}}"#), ["replace_ingredient 2 1 cup firm tofu"], "an ingredient with its label")
Check.equal(RecipeResponseParser.edits(from: #"{"name":"set_macros","arguments":{"servings":2,"calories":300,"protein_g":20,"carbs_g":30,"fat_g":10}}"#, to: base).first?.arguments.macros,
            RecipeMacros(servings: 2, calories: 300, proteinGrams: 20, carbsGrams: 30, fatGrams: 10), "macros as an object")
Check.equal(edits(#"{"title": "Lime Bowl"}"#), ["set_title Lime Bowl"], "a title on its own")

// a reply that writes the whole recipe again becomes the changes in it
let rewritten = plain.replacingOccurrences(of: "Lemon Chicken", with: "Lime Chicken").replacingOccurrences(of: "1. Heat the oil.\n2. Cook", with: "1. Heat the oil.\n2. Stir well.\n3. Cook")
    .replacingOccurrences(of: "2. 2 tbsp | olive oil\n", with: "")
Check.equal(edits(rewritten), ["set_title Lime Chicken", "remove_ingredient 2", "add_step 1 Stir well."], "a whole recipe for an edit")
Check.equal(edits(json.replacingOccurrences(of: "Cook the chicken until golden.", with: "Stir well.")), stir, "a whole recipe as JSON for an edit")
Check.equal(edits(String(plain.prefix(upTo: plain.range(of: "\n2. Cook")!.lowerBound))), [], "a rewrite that stopped early removes nothing")

Check.finish("Generation parsing")
SWIFT
run_with_core "$out/main.swift"
