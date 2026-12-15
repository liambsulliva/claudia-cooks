#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func recipe(_ names: [String], layers: String? = nil) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: "Dinner", summary: "A quick dinner.", macros: nil,
        ingredients: [], steps: ["Cook it.", "Serve it."], tips: []
    )
    recipe.applyStructuredIngredientEntries(names.map { GeneratedIngredient(quantity: "1 cup", name: $0) })
    recipe.layersLine = layers
    return recipe
}

func names(_ recipe: GeneratedRecipe, _ framework: RecipeFramework = .bowls) -> [String] {
    RecipeLayers.parts(for: recipe, framework: framework).map(\.name)
}

func count(_ needle: String, in text: String) -> Int {
    text.components(separatedBy: needle).count - 1
}

// the label, with any case and spacing, and no other section
precondition(RecipeLayers.body(of: "Layers: Bun > Patty") == "Bun > Patty")
precondition(RecipeLayers.body(of: "  layers :Bun > Patty ") == "Bun > Patty")
precondition(RecipeLayers.body(of: "Storage: Chill overnight") == nil)
precondition(RecipeLayers.body(of: "Layers of flavour") == nil)

// one delimiter, arrows, pipes, a mix of both and a stray label or colon
precondition(RecipeLayers.slots(inBody: "Bun > Patty > Cheese > Bun")! == ["Bun", "Patty", "Cheese", "Bun"])
precondition(RecipeLayers.slots(inBody: "Bun → Patty -> Cheese")! == ["Bun", "Patty", "Cheese"])
precondition(RecipeLayers.slots(inBody: "bread | beef | cheddar | onion | lettuce | tomato | bread")!.count == 7)
precondition(RecipeLayers.slots(inBody: "stack | bread > beef | cheddar")! == ["stack", "bread", "beef", "cheddar"])
precondition(RecipeLayers.slots(inBody: "bake: potatoes > Swiss > potatoes > chicken broth > Swiss > Parmesan")!
    == ["potatoes", "Swiss", "potatoes", "chicken broth", "Swiss", "Parmesan"])
precondition(RecipeLayers.slots(inBody: ": rice > salmon: > avocado")! == ["rice", "salmon", "avocado"])
precondition(RecipeLayers.slots(inBody: "> rice >> salmon > ")! == ["rice", "salmon"])

// fewer than two parts, a chain that comes round again and a line that ran away are all unusable
precondition(RecipeLayers.slots(inBody: "Rice") == nil && RecipeLayers.slots(inBody: "") == nil)
let chain = "farro > kale > chickpeas > sweet potato > goat cheese > apple cider vinegar"
precondition(RecipeLayers.slots(inBody: "\(chain) | farro > \(chain)") == nil)
precondition(RecipeLayers.slots(inBody: "\(chain) > \(chain) > farro > kale") == nil)
precondition(RecipeLayers.slots(inBody: (1...17).map { "part \($0)" }.joined(separator: " > ")) == nil)
precondition(RecipeLayers.slots(inBody: String(repeating: "rice and beans > ", count: 30)) == nil)
// a layered bake repeats three parts and still reads
precondition(RecipeLayers.slots(inBody: "pasta > sauce > cheese > pasta > sauce > cheese")!.count == 6)

// a slot that groups ingredients splits into one piece each
precondition(RecipeLayers.pieces(inSlot: "garlic and ginger") == ["garlic", "ginger"])
precondition(RecipeLayers.pieces(inSlot: "cabbage, radish, jalapeño") == ["cabbage", "radish", "jalapeño"])
precondition(RecipeLayers.pieces(inSlot: "parsnips, sweet potato, and vegetable broth") == ["parsnips", "sweet potato", "vegetable broth"])
precondition(RecipeLayers.pieces(inSlot: "oil/butter & salt") == ["oil", "butter", "salt"])
precondition(RecipeLayers.pieces(inSlot: "Brandy") == ["Brandy"])

// parts match ingredient lines by their words, take the category colour and keep the line's order
let burger = recipe(["burger buns", "beef patty", "cheddar", "pickles"], layers: "Bun > Patty > Cheddar > Special sauce > Bun")
let stack = RecipeLayers.parts(for: burger, framework: .handhelds)
precondition(stack.map(\.name) == ["Bun", "Patty", "Cheddar", "Special sauce", "Bun"])
precondition(stack.map(\.ingredientIndex) == [0, 1, 2, nil, 0])
precondition(stack[1].category == .protein && stack[2].category == .dairy)
// a part that matches no ingredient has no category, which the scene draws in grey
precondition(stack[3].category == nil && stack[3].ingredientIndex == nil)

// only a handheld or a bake keeps its first part as its last
precondition(names(recipe(["rice", "salmon", "avocado"], layers: "rice > salmon > avocado > rice")) == ["Rice", "Salmon", "Avocado"])
precondition(names(recipe(["tortillas", "salmon"], layers: "tortillas > salmon > tortillas"), .handhelds).count == 3)
precondition(names(recipe(["potatoes", "cream"], layers: "potatoes > cream > potatoes"), .bakes).count == 3)

// grouped slots from real model output, where an ingredient named with and stays whole
let braise = recipe(
    ["turkey thighs", "onion", "garlic", "white wine", "chicken broth", "carrots", "half and half"],
    layers: "turkey thighs > onion, garlic, spices > white wine, chicken broth > carrots > half and half > turkey thighs"
)
let pot = RecipeLayers.parts(for: braise, framework: .braises)
precondition(pot.map(\.name) == ["Turkey thighs", "Onion", "Garlic", "Spices", "White wine", "Chicken broth", "Carrots", "Half and half"])
precondition(pot.map(\.ingredientIndex) == [0, 1, 2, nil, 3, 4, 5, 6])
let soup = recipe(["butter", "parsnips", "sweet potato", "vegetable broth", "apple cider vinegar"],
                  layers: "butter and aromatics > spices > parsnips, sweet potato, and vegetable broth > apple cider vinegar")
precondition(names(soup, .soups) == ["Butter", "Aromatics", "Spices", "Parsnips", "Sweet potato", "Vegetable broth", "Apple cider vinegar"])
precondition(RecipeLayers.parts(for: soup, framework: .soups).filter { $0.ingredientIndex == nil }.map(\.name) == ["Aromatics", "Spices"])
let tacos = recipe(["corn tortillas", "salmon", "cabbage", "radish", "jalapeño", "scallions"],
                   layers: "tortillas | salmon | cabbage, radish, jalapeño | scallions | tortillas")
precondition(RecipeLayers.parts(for: tacos, framework: .handhelds).map(\.ingredientIndex) == [0, 1, 2, 3, 4, 5, 0])

// the scene never draws more than its cap
let crowded = recipe((1...20).map { "ingredient \($0)" })
precondition(RecipeLayers.parts(for: crowded, framework: .soups).count == RecipeLayers.maximumParts)

// with no line, or one that will not parse, the ingredient list stands in, in the order listed
let plain = recipe(["rice", "chicken", "mystery powder"])
let fallback = RecipeLayers.parts(for: plain, framework: .bowls)
precondition(fallback.map(\.name) == ["Rice", "Chicken", "Mystery powder"])
precondition(fallback.map(\.ingredientIndex) == [0, 1, 2])
precondition(fallback[0].category == .carbs && fallback[1].category == .protein && fallback[2].category == nil)
precondition(names(recipe(["rice", "chicken"], layers: "just rice")) == ["Rice", "Chicken"])
precondition(names(recipe(["rice", "chicken"], layers: "\(chain) > \(chain)")) == ["Rice", "Chicken"])
precondition(RecipeLayers.parts(for: recipe([]), framework: .bowls).isEmpty)

// the markdown holds the plain line under the summary and reads it back, with no figure for it
var bowl = recipe(["rice", "salmon", "avocado"], layers: "Rice > Salmon > Avocado")
bowl.extras.append("Storage: Chill overnight")
let markdown = RecipeMarkdownRenderer.render(recipe: bowl, framework: .bowls)
let lines = markdown.components(separatedBy: "\n").filter { !$0.isEmpty }
precondition(lines[2] == "A quick dinner." && lines[3] == "Layers: Rice > Salmon > Avocado" && lines[4] == "## Ingredients")
precondition(count("<figure", in: markdown) == 1)
let parsed = RecipeMarkdownRecipeParser.parse(markdown, framework: .bowls)!
precondition(parsed.layersLine == "Rice > Salmon > Avocado" && parsed.summary == "A quick dinner.")
precondition(parsed.extras == ["Layers: Rice > Salmon > Avocado", "Storage: Chill overnight"])
precondition(RecipeMarkdownRenderer.render(recipe: parsed, framework: .bowls) == markdown)
// a recipe saved when the line was a figure still gives up its line
let old = markdown.replacingOccurrences(of: "Layers: Rice > Salmon > Avocado\n\n", with: "")
    + "\n\n<figure data-recipe=\"\(Data("Layers: Rice > Salmon".utf8).base64EncodedString())\" contenteditable=\"false\"><h2>Layers</h2></figure>"
precondition(RecipeMarkdownRecipeParser.parse(old, framework: .bowls)!.layersLine == "Rice > Salmon")

// the page swaps the line for a scene above the ingredients, with every asset inline
let page = RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, scene: .settled)
let body = page.components(separatedBy: "<body")[1]
precondition(body.contains("data-scene=\"bowls\" data-mode=\"settled\"") && !body.contains("<p>Layers"))
precondition(count("<i data-name", in: body) == 3 && body.contains("data-layers=\"Rice &gt; Salmon &gt; Avocado\""))
precondition(body.contains("data-name=\"Salmon\" data-line=\"1\" data-category=\"protein\""))
precondition(body.range(of: "class=\"scene\"")!.lowerBound < body.range(of: "<h2>Ingredients")!.lowerBound)
precondition(body.range(of: "A quick dinner.")!.lowerBound < body.range(of: "class=\"scene\"")!.lowerBound)
for outside in ["http", "src=", "href=", "url(", "@import"] {
    precondition(!page.contains(outside), "the page reaches outside with \(outside)")
}
precondition(RecipeMarkdownDocument.html(markdown: old, framework: .bowls, scene: .settled).contains("data-layers=\"Rice &gt; Salmon\""))

// the intro plays only when asked, a streaming recipe keeps the scene's room and off draws nothing
precondition(RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, scene: .intro).contains("data-mode=\"intro\""))
let streaming = RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, scene: .hidden)
precondition(streaming.contains("data-mode=\"hidden\"") && !streaming.contains("<i data-name"))
let off = RecipeMarkdownDocument.html(markdown: markdown, framework: .bowls, scene: .off)
precondition(!off.contains("<i data-name") && !off.contains("<p>Layers"))
precondition(off.contains("<div class=\"scene\" data-layers=\"Rice &gt; Salmon &gt; Avocado\" hidden>"))
// a recipe without the line still gets a scene, built from its ingredients
let bare = RecipeMarkdownDocument.html(
    markdown: RecipeMarkdownRenderer.render(recipe: recipe(["rice", "salmon"]), framework: .soups), framework: .soups, scene: .settled
)
precondition(bare.contains("data-scene=\"soups\"") && count("<i data-name", in: bare) == 2 && !bare.contains("data-layers"))

// a model edit to the line is a text change in the review, and the scene follows once it is accepted
let calls = RecipeLineFormatParser.parseEditLines("set X: Layers: Rice > Tofu > Avocado\nreplace I2: 1 cup | tofu")
precondition(calls.map(\.name) == ["set_layers", "replace_ingredient"])
precondition(RecipeLineFormatParser.parseEditLines("Layers: A > B").map(\.name) == ["set_layers"])
var review = RecipeEditPendingDiff(recipe: bowl)
let patch = RecipeEditToolCallApplier.apply(calls, to: review.proposedRecipe)
precondition(patch.recipe.layersLine == "Rice > Tofu > Avocado" && patch.recipe.extras.count == 2)
review.merge(patch.changes)
let change = review.changes.first { $0.section == .layers }!
precondition(change.before == "Rice > Salmon > Avocado" && change.after == "Rice > Tofu > Avocado")
let diff = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true, showsScene: true)
precondition(diff.contains("Layers: Rice <del>Salmon</del> <ins>Tofu</ins> Avocado") || diff.contains("<del>Salmon</del>"))
precondition(diff.contains("data-change-id=\"\(change.id.uuidString)\""))
precondition(diff.contains("data-name=\"Salmon\"") && !diff.contains("data-name=\"Tofu\""))
precondition(!RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true).contains("data-scene"))

var rejected = review
rejected.reject(change.id)
precondition(rejected.proposedRecipe.layersLine == "Rice > Salmon > Avocado")
review.accept(change.id)
precondition(review.acceptedRecipe.layersLine == "Rice > Tofu > Avocado")
precondition(RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true, showsScene: true)
    .contains("data-name=\"Tofu\""))
for id in review.changes.map(\.id) { review.accept(id) }
precondition(RecipeMarkdownRenderer.render(recipe: review.acceptedRecipe, framework: .bowls).contains("\nLayers: Rice > Tofu > Avocado\n"))

// the prompt asks for one delimiter and 4 to 7 parts, and speaks of a repeated bread only for handhelds
for framework in RecipeFramework.allCases {
    let guidance = RecipeFigure.guidance(for: framework)
    let example = RecipeLayers.slots(inBody: RecipeLayers.body(of: RecipeLayers.example(for: framework))!)!
    precondition(guidance.contains(RecipeLayers.example(for: framework)) && guidance.contains("4 to 7 parts"))
    precondition((4...7).contains(example.count))
    precondition(guidance.contains("first and last") == (framework == .handhelds))
    precondition((example.first == example.last) == (framework == .handhelds))
}

print("The line parser, grouped and runaway lines, the fallback, the page, the review and the guidance pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
