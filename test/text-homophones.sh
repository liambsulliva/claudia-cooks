#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

let index = IngredientCatalogIndex.current
let bundled = IngredientFactsFile(url: URL(fileURLWithPath: CommandLine.arguments[1]))
Check.that(bundled.count > 100, "no bundled facts")
let library = IngredientFactsLibrary(sources: [bundled])

func name(_ line: String) -> String { RecipeMarkdownIngredientsParser.ingredientNames(inLine: line).first ?? "" }
func category(_ line: String) -> IngredientCategory? { RecipeMarkdownIngredientsParser.catalogCategory(for: name(line)) }

// MARK: - Pepper, the spice and the vegetable

for line in [
    "1 pepper", "2 peppers", "1 pepper, sliced", "1 pepper, diced", "2 peppers, sliced", "1 large pepper, cored and seeded", "half a pepper", "one pepper", "a pepper, chopped",
    "1 red pepper", "2 red peppers", "1 green pepper, cored and seeded", "1 yellow pepper", "1 roasted red pepper", "2 roasted peppers", "200 g peppers", "1 cup diced pepper", "pepper, sliced",
    "bell pepper", "2 bell peppers", "1 red bell pepper", "sweet peppers"
] { Check.equal(index.key(for: name(line)), "bell pepper", "the vegetable in \(line)"); Check.equal(category(line), .produce, "the category of \(line)") }
for line in [
    "pepper", "1 tsp pepper", "1/2 teaspoon pepper", "a pinch of pepper", "2 pinches pepper", "a dash of pepper", "a few grinds of pepper", "pepper to taste", "pepper, to taste",
    "ground pepper", "1 tsp ground pepper", "freshly cracked pepper", "freshly ground pepper", "black pepper", "1 tbsp cracked black pepper", "peppercorns", "1 tsp black peppercorns", "2 g pepper"
] { Check.equal(index.key(for: name(line)), "black pepper", "the spice in \(line)"); Check.equal(category(line), .spices, "the category of \(line)") }
for line in ["red pepper flakes", "1 tsp red pepper", "1/2 tsp crushed red pepper", "a pinch of red pepper"] {
    Check.equal(index.key(for: name(line)), "red pepper flake", "the flakes in \(line)")
}
for line in ["white pepper", "1 tsp white pepper", "cayenne pepper", "1 tsp cayenne", "1 tsp lemon pepper", "ground red pepper"] { Check.equal(category(line), .spices, "the category of \(line)") }
for line in ["2 chili peppers", "1 jalapeño pepper", "1 poblano pepper", "2 serrano peppers"] { Check.equal(category(line), .aromatics, "the category of \(line)") }
Check.equal(RecipeMarkdownIngredientsParser.ingredientNames(inLine: "Salt and pepper to taste"), ["Salt", "pepper"], "salt and pepper")
Check.that(!IngredientContextSubject.isSameIngredient("Black Pepper", "bell pepper"), "the two peppers count as one")

// MARK: - Words that sound alike

for (line, food) in [
    ("2 cups flower", "flour"), ("1 cup all purpose flower", "all purpose flour"), ("2 cups bread flower, sifted", "bread flour"), ("200 g flower", "flour"),
    ("2 sprigs time", "thyme"), ("1 tsp dried time", "dried thyme"), ("3 sprigs fresh time", "fresh thyme"), ("2 leaks, sliced", "leeks"), ("1 leak", "leek"),
    ("2 stakes", "steaks"), ("1 lb flank stake", "flank steak"), ("1/4 cup currents", "currants"), ("1/2 cup dried currents", "dried currants"), ("2 lb muscles", "mussels"),
    ("1 can black beens", "black beans"), ("1 cup been", "bean"), ("2 pairs, sliced", "pears"), ("1 ripe pair", "ripe pear"), ("4 slices bred", "bread"), ("3 beats, roasted", "beets")
] { Check.equal(name(line), food, line) }
// a word that is right as it is, or that isn't the food itself, stays
for (line, food) in [
    ("1 cup edible flowers", "edible flowers"), ("2 zucchini flowers", "zucchini flowers"), ("1 tbsp flower petals", "flower petals"), ("2 cups cauliflower", "cauliflower"), ("1 cup flour", "flour"),
    ("2 sprigs thyme", "thyme"), ("cooking time", "cooking time"), ("1 tbsp currant jelly", "currant jelly"), ("2 leeks", "leeks"), ("1 steak", "steak"), ("flower", "flower"),
    ("1 cup green beans", "green beans"), ("2 pears", "pears"), ("1 beet", "beet")
] { Check.equal(name(line), food, line) }
Check.equal(category("2 cups flower"), category("2 cups flour"), "flower and flour on one shelf")
Check.equal(category("1 cup black beens"), .protein, "beens on the shelf of beans")
Check.equal(category("2 sprigs time"), .spices, "time on the shelf of thyme")
Check.equal(index.key(for: "chilly"), index.key(for: "chili"), "chilly and chili")
// the recipe itself keeps the word the cook or the model wrote
Check.equal(GeneratedIngredient.fromIngredientLine("2 cups flower").displayLine, "2 cups flower", "a misheard word on the paper")

// MARK: - Foods made from another food

func facts(_ name: String) -> String { RecipeMacroCalculator.facts(for: name, in: library)?.name.lowercased() ?? "none" }
for (food, record) in [
    ("chicken thighs", "chicken"), ("boneless, skinless chicken breasts", "chicken"), ("garlic cloves", "garlic"), ("minced garlic", "garlic"), ("salmon fillets", "salmon"), ("jasmine rice", "rice"),
    ("ground beef", "beef"), ("black beans", "beans"), ("cherry tomatoes", "tomatoes"), ("red onion", "onion"), ("broccoli florets", "broccoli"), ("lemon juice", "lemon"), ("shredded cheddar cheese", "cheddar"),
    ("extra virgin olive oil", "olive oil"), ("coconut milk", "coconut milk"), ("peanut butter", "peanut butter"), ("unsalted butter", "butter"), ("chicken broth", "chicken broth"), ("baby spinach", "spinach"),
    // none of these are what one of their words names
    ("almond butter", "none"), ("green beans", "green beans"), ("celery root", "celery root"), ("snow peas", "none"), ("dried parsley", "none"), ("garlic oil", "none"), ("garlic powder", "none"), ("rice milk", "none"), ("rice flour", "none"), ("coconut water", "none"), ("chicken bouillon", "none"),
    ("onion powder", "none"), ("tomato sauce", "none"), ("butter lettuce", "lettuce"), ("egg noodles", "none"), ("cauliflower rice", "none"), ("vanilla beans", "none"), ("potato chips", "none"), ("lime leaves", "none"),
    ("ginger ale", "none"), ("bread crumbs", "none"), ("corn tortilla chips", "none"), ("butternut squash", "none"), ("sun-dried tomatoes", "none"), ("orange blossom water", "none")
] { Check.equal(facts(food), record, "facts of \(food)") }
func bowl(_ entries: [(String, String)]) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(title: "Bowl", summary: "", macros: nil, ingredients: [], steps: ["Cook."], tips: [])
    recipe.applyStructuredIngredientEntries(entries.map { GeneratedIngredient(quantity: $0.0, name: $0.1) })
    return recipe
}
Check.that(RecipeMacroCalculator.calculate(for: bowl([("2 tbsp", "almond butter")]), library: library) == nil, "almond butter counted as butter")
Check.equal(RecipeMacroCalculator.calculate(for: bowl([("200 g", "chicken thighs"), ("1", "pepper")]), library: library) == nil, true, "a whole pepper counted as a pinch of spice")
Check.that(RecipeMacroCalculator.calculate(for: bowl([("200 g", "chicken thighs"), ("1 tsp", "pepper")]), library: library) != nil, "a spoon of pepper kept the numbers away")

for (first, second) in [
    ("garlic", "garlic cloves"), ("Chicken", "chicken thighs"), ("Chicken (Thigh)", "boneless chicken thighs"), ("Tomatoes", "cherry tomatoes"), ("Beans", "black beans"), ("Lemon", "lemon juice"), ("Eggs", "egg yolks"),
    ("Onion", "red onion"), ("Olive Oil", "extra virgin olive oil"), ("Chicken Broth", "broth"), ("Thyme", "thyme sprigs"), ("Cheddar", "cheddar cheese"), ("Chicken Broth", "chicken stock"), ("Scallions", "green onions"),
    ("Nuts (Walnuts)", "chopped walnuts"), ("White Fish (Cod)", "cod fillets"), ("Parsley", "fresh parsley"), ("Honey", "raw honey"), ("Sour Cream", "light sour cream")
] { Check.that(IngredientContextSubject.isSameIngredient(first, second) && IngredientContextSubject.isSameIngredient(second, first), "\(first) is not \(second)") }
for (first, second) in [
    ("Chicken", "chicken broth"), ("Rice", "rice vinegar"), ("Rice", "rice noodles"), ("cloves", "garlic cloves"), ("ground cloves", "garlic cloves"), ("Tomatoes", "tomato paste"), ("Butter", "peanut butter"), ("Butter", "almond butter"),
    ("Potatoes", "sweet potato"), ("Beans", "green beans"), ("Coconut Milk", "coconut oil"), ("Garlic", "garlic powder"), ("Mushrooms", "mushroom powder"), ("Onion", "green onions"), ("Lemon", "lemongrass"), ("Egg", "eggplant"),
    ("Celery", "celery root"), ("Peas", "chickpeas"), ("Peas", "snow peas"), ("Parsley", "dried parsley"), ("Nuts", "peanut butter"), ("Milk", "oat milk"), ("Heavy Cream", "sour cream"), ("Honey", "honey mustard"), ("Red Wine", "red wine vinegar")
] { Check.that(!IngredientContextSubject.isSameIngredient(first, second), "\(first) counts as \(second)") }

// MARK: - Notes, choices and plurals

for (line, food) in [
    ("4 bone in chicken thighs", "bone in chicken thighs"), ("2 cups chicken or vegetable broth", "chicken broth"), ("2 tbsp light or dark soy sauce", "light soy sauce"), ("1 cup red or white wine", "red wine"),
    ("2 tbsp olive or vegetable oil", "olive oil"), ("2 tbsp butter or olive oil", "butter"), ("1 cup milk or water", "milk"), ("1 cup rice, cooked in broth", "rice"), ("1 red or yellow onion, diced", "red onion")
] { Check.equal(name(line), food, line) }
for (word, key) in [
    ("molasses", "molasses"), ("cookies", "cookie"), ("brownies", "brownie"), ("veggies", "veggie"), ("halves", "half"), ("loaves", "loaf"), ("bay leaves", "bay leaf"), ("cherries", "cherry"), ("berries", "berry"),
    ("tomatoes", "tomato"), ("radishes", "radish"), ("couscous", "couscous"), ("asparagus", "asparagus"), ("swiss", "swiss"), ("peas", "pea"), ("chives", "chive")
] { Check.equal(IngredientNameKey.key(word), key, "one of \(word)") }

// MARK: - Guidance, headings, layers, figures and temperatures

func guidance(_ step: String) -> Bool {
    var recipe = bowl([("200 g", "chicken")])
    recipe.steps = [step]
    return RecipeMarkdownRenderer.offlineGuidanceTips(for: recipe, library: library).contains { $0.contains(" storage: ") }
}
for step in ["Spread store bought pesto on top.", "Use store-bought broth.", "Season the store brand stock."] { Check.that(guidance(step), "\(step) reads as storage advice") }
for step in ["Store in the fridge.", "Refrigerate leftovers.", "It can be stored for two days."] { Check.that(!guidance(step), "\(step) doesn't read as storage advice") }

func paper(_ ingredients: String, _ steps: String, _ rest: String = "") -> GeneratedRecipe? {
    RecipeMarkdownRecipeParser.parse("# Soup\n\nA warm one.\n\n\(ingredients)\n\n- 1 leek\n- 2 cups stock\n\n\(steps)\n\n1. Chop.\n2. Simmer.\n\(rest)", framework: .soups)
}
for (ingredients, steps) in [
    ("## Ingredients", "## Steps"), ("## Ingredients:", "## Method:"), ("### Ingredients", "### Instructions"), ("## ingredients", "## Directions"), ("## **Ingredients**", "## **Steps**"), ("**Ingredients**", "**Steps**"),
    ("## Zutaten", "## Zubereitung"), ("## Ingrédients", "## Préparation"), ("## Ingredientes", "## Preparación"), ("## 材料", "## 作り方"), ("## Ingredients (serves 4)", "## Steps")
] {
    let recipe = paper(ingredients, steps)
    Check.equal(recipe?.ingredients, ["1 leek", "2 cups stock"], "ingredients under \(ingredients)")
    Check.equal(recipe?.steps, ["Chop.", "Simmer."], "steps under \(steps)")
}
Check.equal(paper("## Ingredients", "## Steps", "Method\n3. Serve.")?.steps, ["Chop.", "Simmer.", "Method", "Serve."], "a plain line that names a section")
Check.equal(paper("## Ingredients", "## Steps", "\n## Ingredients\n\n- 1 lemon\n\n## Steps\n\n1. Serve.")?.ingredients, ["1 leek", "2 cups stock", "1 lemon"], "a section written twice")
Check.equal(RecipeMarkdownIngredientsParser.ingredients(from: "# Soup\n\n## Zutaten:\n\n- 1 Lauch\n\n## Zubereitung\n\n1. Kochen."), ["1 Lauch"], "the paper's ingredients under another language's heading")

for line in ["Layers: Bun > Patty", "**Layers:** Bun > Patty", "Layers：Bun > Patty", "LAYERS: Bun > Patty", "Layer: Bun > Patty"] { Check.equal(RecipeLayers.body(of: line), "Bun > Patty", line) }
Check.equal(RecipeLayers.body(of: "Player: one"), nil, "a word that ends in layer")
var stack = bowl([("4", "jalapeños"), ("1 cup", "shredded cheese"), ("2", "peppers")])
stack.ingredientEntries[1].variant = "red"
stack.extras = ["Layers: Jalapeno > Cheese > Peppers"]
Check.equal(RecipeLayers.parts(for: stack, framework: .bowls).map(\.ingredientIndex), [0, 1, 2], "layers without their accents")

Check.equal(RecipeFigure.generated(["Serving table: cut | time; thigh | 35 min", "Storage: fridge | 2 days; freezer"]), ["Storage: fridge | 2 days; freezer"], "a table among the extras")
Check.equal(RecipeFigure.generated(["Pairing: red wine | white wine", "保存：冷蔵庫で2日", "Timing: 10 min"]), ["Pairing: red wine | white wine", "保存: 冷蔵庫で2日"], "extras that stay")

func heat(_ text: String, _ system: CookingMeasurementSystem, _ expected: String) { Check.equal(RecipeUnitConverter.convertTemperatures(in: text, to: system), expected, text) }
heat("Bake at 350°F (175°C), then cook to 165°F.", .metric, "Bake at 350°F (175°C), then cook to 74°C.")
heat("Bake at 350°F (175°C).", .metric, "Bake at 350°F (175°C).")
heat("Roast at 200°C / 400°F until 74°C inside.", .usCustomary, "Roast at 200°C / 400°F until 165°F inside.")

for (text, seconds) in [("5 minutes", 300), ("5 more minutes", 300), ("30 mins", 1800), ("1 hour 30 minutes", 5400), ("1 hr 15 min", 4500), ("2 days", 172_800), ("90 seconds", 90), ("10 full minutes", 600)] as [(String, TimeInterval)] {
    Check.equal(ChipDuration(text)?.low, seconds, "the length of \(text)")
}
for text in ["5 dollops", "2 medium", "3 halves", "4 sheets"] { Check.equal(ChipDuration(text), nil, "\(text) as a time") }

// MARK: - The model's notes on one ingredient

for reply in [
    "Flavour: Mild.\nStorage: Keep it cold.\nPrep: Slice it.", "**Flavor:** Mild.\n**Storage:** Keep it cold.\n**Prep:** Slice it.", "Flavour: Mild. Storage: Keep it cold. Prep: Slice it.",
    "1. Flavour: Mild.\n2. Storage: Keep it cold.\n3. Preparation: Slice it.", "<think>Prep: no</think>Flavour: Mild.\nStorage: Keep it cold.\nPrep: Slice it.", "Taste: Mild.\nStoring: Keep it cold.\nPreparation: Slice it.",
    "Flavour：Mild.\nStorage：Keep it cold.\nPrep：Slice it.", "Flavour - Mild.\nStorage - Keep it cold.\nPrep - Slice it.", "Sabor: Mild.\nConservación: Keep it cold.\nPreparación: Slice it.",
    "Flavour:\nMild.\n\nStorage:\nKeep it cold.\n\nPrep:\nSlice it.", "{\"flavour\": \"Mild.\", \"storage\": \"Keep it cold.\", \"prep\": \"Slice it.\"}", "```\nFlavour: Mild.\nStorage: Keep it cold.\nPrep: Slice it.\n```"
] {
    let facts = TypedIngredientFactsText.parse(reply, name: "leek")
    Check.equal([facts?.flavour, facts?.storage, facts?.prep], ["Mild.", "Keep it cold.", "Slice it."], reply)
}
for (reply, expected) in [
    ("It adds heat. Swap: Use chile.", "It adds heat.\nSwap: Use chile."), ("It adds heat.\n\n**Swap:** Use chile.", "It adds heat.\nSwap: Use chile."), ("It adds heat. Swap：Use chile.", "It adds heat.\nSwap: Use chile."),
    ("<think>hm</think>It adds heat. Swap option: Use chile.", "It adds heat.\nSwap: Use chile."), ("You can swap it for chile.", "You can swap it for chile.")
] { Check.equal(IngredientContextText.clean(reply), expected, reply) }

Check.finish("Homophones and look-alike foods")
SWIFT
run_with_core "$out/main.swift" "$core_root/$(cd "$core_root" && find claudia-cooks -name IngredientFacts.json | head -1)"
