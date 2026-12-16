#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func plain(_ segments: [RecipeWordDiff.Segment], dropping kind: RecipeWordDiff.Segment.Kind) -> String {
    segments.filter { $0.kind != kind }.map(\.text).joined(separator: " ")
}
func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }
func count(_ needle: String, in text: String) -> Int { text.components(separatedBy: needle).count - 1 }
func marked(_ old: String, _ new: String) -> String { RecipeMarkdownDiffRenderer.markedHTML(from: old, to: new, rich: false) }

// every pair rebuilds both of its lines from the segments
let pairs = [
    ("2 cups rice", "3 cups rice"),
    ("Cook the chicken for 5 minutes.", "Sear the beef for 8 minutes, then rest."),
    ("1 lb chicken, diced", "1 lb chicken thighs, diced"),
    ("Chicken Bowl", "Tofu Stir Fry"),
    ("Protein: 24 g", "Protein: 30 g"),
    ("", "A new line"),
    ("Bake at 350°F for 1/2 hour", "Bake at 375°F for 1 1/2 hours"),
    ("don't over-mix", "don't under-mix the all-purpose flour")
]
for (old, new) in pairs {
    let segments = RecipeWordDiff.segments(from: old, to: new)
    precondition(squeezed(plain(segments, dropping: .added)) == squeezed(old), "lost text from \(old)")
    precondition(squeezed(plain(segments, dropping: .removed)) == squeezed(new), "lost text from \(new)")
    precondition(!segments.contains { $0.text.isEmpty })
}

// one line carries the struck words and the new ones, with no + or - prefix
precondition(marked("2 cups rice", "3 cups rice") == "<del>2</del> <ins>3</ins> cups rice")
precondition(marked("Cook the chicken for 5 minutes.", "Cook the chicken for 8 minutes.")
    == "Cook the chicken for <del>5</del> <ins>8</ins> minutes.")
precondition(marked("1 lb chicken, diced", "1 lb chicken thighs, diced") == "1 lb chicken <ins>thighs</ins>, diced")
precondition(marked("Fresh basil leaves", "basil leaves") == "<del>Fresh</del> basil leaves")
precondition(marked("salt", "salt, to taste") == "salt<ins>, to taste</ins>")
precondition(marked("Protein: 24g", "Protein: 30g") == "Protein: <del>24</del> <ins>30</ins>g")
precondition(marked("Chicken Bowl", "Tofu Stir Fry") == "<del>Chicken Bowl</del> <ins>Tofu Stir Fry</ins>")
precondition(marked("a < b", "a < c") == "a &lt; <del>b</del> <ins>c</ins>")

var recipe = GeneratedRecipe(
    title: "Chicken Bowl", summary: "A quick dinner.",
    macros: RecipeMacros(servings: 2, calories: 500, proteinGrams: 30, carbsGrams: 40, fatGrams: 20),
    ingredients: [],
    steps: ["Heat the oil.", "Cook the chicken for 5 minutes.", "Serve over the rice."],
    tips: ["Rest the chicken."]
)
recipe.applyStructuredIngredientEntries([
    GeneratedIngredient(quantity: "1 lb", name: "chicken"),
    GeneratedIngredient(quantity: "2 cups", name: "rice")
])

var review = RecipeEditPendingDiff(recipe: recipe)
review.merge(RecipeEditToolCallApplier.apply([
    RecipeEditToolCall(name: "replace_step", arguments: RecipeEditToolArguments(index: 2, to: "Cook the chicken for 8 minutes.")),
    RecipeEditToolCall(name: "remove_step", arguments: RecipeEditToolArguments(index: 1)),
    RecipeEditToolCall(name: "add_step", arguments: RecipeEditToolArguments(index: 3, text: "Squeeze a lime over it.")),
    RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(
        macros: RecipeMacros(servings: 2, calories: 520, proteinGrams: 30, carbsGrams: 40, fatGrams: 22)
    ))
], to: review.proposedRecipe).changes)
precondition(review.changes.count == 4)

let body = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true)
let lines = body.components(separatedBy: "\n")
func line(_ text: String) -> String { lines.first { $0.contains(text) } ?? "" }

// a replaced line stays one line, and added or removed lines get the full-line tint
precondition(body.contains(">5 minutes</span></del> <ins><span") && body.contains(">8 minutes</span></ins>.") && count("Cook the chicken", in: body) == 1)
precondition(line("Cook the chicken").contains("data-diff=\"replaced\""))
precondition(line("Heat the oil.").contains("data-diff=\"removed\"") && !line("Heat the oil.").contains("<del>"))
precondition(line("Squeeze a lime").contains("data-diff=\"added\"") && !line("Squeeze a lime").contains("<ins>"))
precondition(!body.contains("diff-prefix") && !body.contains(">+<") && !body.contains(">−<"))

// steps keep the numbers they will have once the changes are accepted
precondition(line("Heat the oil.").contains("<span class=\"diff-marker\"></span>"))
precondition(line("Cook the chicken").contains("<span class=\"diff-marker\">1.</span>"))
precondition(line("Squeeze a lime").contains("<span class=\"diff-marker\">3.</span>"))

// a macros change marks only the numbers that changed
let nutrition = line("macro-chart")
precondition(!body.contains("<h2>Nutrition</h2>") && nutrition.contains("macro-previous"))
precondition(nutrition.contains("<del>500</del><ins>520</ins>") && nutrition.contains("<del>20 g</del><ins>22 g</ins>"))
precondition(nutrition.contains(">30 g</b>") && nutrition.contains(">Estimated<"))

// each change has one accept and one reject button, and unchanged lines have none
precondition(count("data-change-id=", in: body) == 4)
precondition(count("data-review=\"accept\"", in: body) == 4 && count("data-review=\"reject\"", in: body) == 4)
precondition(!line("Serve over the rice.").contains("button") && line(">1 lb</span> chicken").contains("ingredient-bullet-icon"))
for change in review.changes { precondition(body.contains("data-change-id=\"\(change.id.uuidString)\"")) }

// the buttons are disabled while the queue runs, and the page is never editable in review
let locked = RecipeMarkdownDiffRenderer.html(pendingDiff: review, framework: .bowls, isReviewEnabled: false)
precondition(count(" disabled>", in: locked) == 8 && !body.contains(" disabled>"))
precondition(!locked.contains("contenteditable=\"true\"") && !locked.contains("claudiaArrange = "))
precondition(locked.contains("data-scroll=\"change\"") && !locked.contains("markdownChange"))
print("Word marks, line tints, numbering, macros and review buttons pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
