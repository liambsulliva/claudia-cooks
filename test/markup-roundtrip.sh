#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

// MARK: - What the builder needs in place of the model

extension Notification.Name {
    static let activeModelSelectionDidChange = Notification.Name("activeModelSelectionDidChange")
}

enum MLXModelCatalog {
    struct Option { let displayName: String }
    static func option(for name: String) -> Option { Option(displayName: name) }
}

final class MLXSetupViewModel {
    var modelAvailability: String?
    var onModelReady: (() -> Void)?
    init(generationService: RecipeGenerationService) {}
    func refreshAvailability() async {}
}

final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var next: GeneratedRecipe?
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        next!
    }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult {
        RecipeEditToolCallApplier.apply([], to: recipe)
    }
}

// MARK: - Comparing

func sheet(_ recipe: GeneratedRecipe?) -> String {
    "lines: \(recipe?.ingredients ?? [])\n        others: \(recipe?.macros?.others ?? [])\n        " + outline(recipe)
}

func render(_ recipe: GeneratedRecipe, _ framework: RecipeFramework = .bowls) -> String {
    RecipeMarkdownRenderer.render(recipe: recipe, framework: framework)
}
func parse(_ markdown: String, _ framework: RecipeFramework = .bowls) -> GeneratedRecipe? {
    RecipeMarkdownRecipeParser.parse(markdown, framework: framework)
}

//* the recipe as the paper can hold it: one line per item, no empty items, ingredient lines in place of entries, and Layers first
func onPaper(_ recipe: GeneratedRecipe) -> GeneratedRecipe {
    func line(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    func lines(_ items: [String]) -> [String] { items.map(line).filter { !$0.isEmpty } }
    var paper = recipe
    paper.title = line(recipe.title)
    paper.summary = line(recipe.summary)
    paper.ingredients = lines(recipe.markdownIngredientLines)
    paper.ingredientEntries = []
    paper.steps = lines(recipe.steps)
    paper.tips = lines(recipe.tips)
    paper.extras = lines(recipe.layersLine.map { ["Layers: \($0)"] } ?? []) + lines(recipe.figureLines)
    if paper.macros?.markdownLines.isEmpty == true { paper.macros = nil }
    return paper
}

func comesBack(_ recipe: GeneratedRecipe, _ framework: RecipeFramework, _ what: String) {
    let markdown = render(recipe, framework)
    let parsed = parse(markdown, framework)
    Check.that(parsed == onPaper(recipe), "\(what) came back changed\n        \(sheet(parsed))\n      expected\n        \(sheet(onPaper(recipe)))")
    guard let parsed else { return }
    Check.equal(render(parsed, framework), markdown, "\(what) rendered again")
}

//* parsing and rendering changes a text once at most
func settles(_ markdown: String, _ framework: RecipeFramework = .bowls, _ what: String) {
    guard let first = parse(markdown, framework) else { return Check.that(false, "\(what) doesn't read as a recipe\n\(markdown)") }
    let once = render(first, framework)
    Check.equal(sheet(parse(once, framework)), sheet(first), "\(what) read again")
    Check.equal(parse(once, framework).map { render($0, framework) }, once, "\(what) rendered twice")
}

//* all the text in a recipe, as written
func text(_ recipe: GeneratedRecipe) -> String {
    ([recipe.title, recipe.summary] + recipe.ingredients + recipe.steps + recipe.tips + recipe.extras + (recipe.macros?.markdownLines ?? [])).joined(separator: "\n")
}

func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

//* every word a user typed is still in the recipe, other than the ones that name a part of it
func keeps(_ markdown: String, _ framework: RecipeFramework = .bowls, besides structure: String = "", _ what: String) {
    guard let recipe = parse(markdown, framework) else { return Check.that(false, "\(what) doesn't read as a recipe\n\(markdown)") }
    var held: [String: Int] = [:]
    for word in words(text(recipe)) { held[word, default: 0] += 1 }
    let named = Set(words("ingredients steps tips nutrition " + structure))
    let lost = words(markdown).filter { held[$0] == nil && !named.contains($0) }
    Check.that(lost.isEmpty, "\(what) lost \(lost)\n        \(sheet(recipe))")
    settles(markdown, framework, what)
}

// MARK: - Recipes to render

let base = GeneratedRecipe(
    title: "Lemon Chicken", summary: "A bright weeknight dinner.",
    macros: RecipeMacros(servings: 4, calories: 520, proteinGrams: 38, carbsGrams: 42, fatGrams: 22),
    ingredients: [],
    ingredientEntries: [
        GeneratedIngredient(quantity: "1 lb", name: "chicken", variant: "thigh"), GeneratedIngredient(quantity: "1 1/2 cups", name: "rice"),
        GeneratedIngredient(quantity: "1 (14 oz) can", name: "tomatoes"), GeneratedIngredient(name: "a lemon"),
        GeneratedIngredient(quantity: "to taste", name: "salt")
    ],
    steps: ["Heat the oven to 350°F (175°C).", "Sear the chicken for 4-5 minutes.", "Serve over the rice."],
    tips: ["Rest the chicken for 5 minutes."], extras: ["Layers: Rice > Chicken > Lemon", "Storage: Chill overnight"]
)

// text that looks like markup, like another part of the recipe, or like nothing a parser expects
let hard = [
    "5*3 **x** _y_ ~~z~~ ~5 min", #"a\b \* \\ c:\new"#, "[link](http://a.b/c_d) ![x](y) `code`", "# not a heading", "## Steps", "- a bullet", "* a star",
    "+ a plus", "• a dot", "1. a number", "12) a bracket", "2. 3. two numbers", "3.", "-", "[ ] a box", "> a quote", "**Tips**", "__Tips__", "Steps", "Ingredients:", "Method",
    "Tips: rest it", "Servings: 4", "Nutrition", "No steps generated yet.", "No ingredients generated yet.", "---", "***", "===", "| a | b |", "|---|---|", "```",
    "heat < 5 min, then > 3", "heat <5 min and >3 more", "<b>bold</b> & <br> <hot>", "a </h1> b", "<h1>Title</h1>", "<p class=\"framework-label\">BOWLS</p>",
    "<figure data-recipe=\"x\">", "<!-- note -->", "&amp; &lt;b&gt; &#39; &quot; &nbsp; &frac12;", "Mac & Cheese", "A&W; R&D", "\"quoted\" 'single' “curly”", "100% $1 \\0 ^", "framework-label", "BOWLS", "SALAD", "Layers",
    "Layers: one > two", "Layers：Rice", "Layers： one > two: three", "T: marker", "N: 4", "a  double  space", "tab\tinside", "line one\nline two", "line one\n\n- line two\r\n3. line three", "sep\u{2028}arated\u{85}here",
    "鶏肉と野菜の炒め物。強火で３分、塩少々。", "닭고기를 5분간 굽는다.", "将鸡肉煎至金黄，约5分钟。", "Für 4 Personen: Öl erhitzen, dann ¼ l Brühe.", "Faire revenir l’oignon « doucement » 5 min.",
    "¡Listo! Añade ½ taza de piña.", "اخلط الدقيق مع الماء", "ערבבו את הקמח", "मसाला डालें", "Trộn đều nước mắm", "👩‍🍳 cook 🍋‍🟩 it 🇯🇵", "e\u{301}clair, jalapen\u{303}o", "½ ⅓ 1½ 2⁄3 −5 °C ×2", "zero\u{200D}width",
    String(repeating: "Stir slowly, scrape the pan & keep the heat low (not *too* low). ", count: 60) + "Done."
]

for framework in RecipeFramework.allCases {
    comesBack(base, framework, "\(framework)")
    for label in [framework.title] + framework.legacyTitles {
        var recipe = base
        recipe.summary = label.uppercased()
        recipe.steps[1] = label.uppercased()
        comesBack(recipe, framework, "\(framework) with \(label)")
    }
}
for text in hard {
    func changed(_ part: String, _ change: (inout GeneratedRecipe) -> Void) {
        var recipe = base
        change(&recipe)
        comesBack(recipe, .bowls, "\(part) \(text.prefix(60).debugDescription)")
    }
    changed("title") { $0.title = text }
    changed("summary") { $0.summary = text }
    changed("ingredient name") { $0.ingredientEntries[1].name = text }
    changed("ingredient line") { $0.ingredientEntries = []; $0.ingredients = ["1 cup rice", text, "salt"] }
    changed("step") { $0.steps[1] = text }
    changed("only step") { $0.steps = [text] }
    changed("tip") { $0.tips.append(text) }
    changed("section") { $0.extras.append("Storage: " + text) }
    changed("bare section") { $0.extras = [text] }
    changed("Layers line") { $0.layersLine = text }
}

// a page saved with the model's serving count as a section
let saved = "# Rice\n\n## Ingredients\n- rice\n\n## Steps\n1. Cook.\n\n"
Check.equal(RecipeMarkdownFrontmatter.renderableBody(saved + RecipeFigure.html("N: 2 servings") + "\n\n" + RecipeFigure.html("Storage: Chill")),
            saved + "\n" + RecipeFigure.html("Storage: Chill"), "a stray serving count on a saved page")

// missing parts
for (what, change) in [
    ("no summary", { $0.summary = "" }), ("no tips", { $0.tips = [] }), ("no sections", { $0.extras = [] }), ("no nutrition", { $0.macros = nil }),
    ("an empty nutrition", { $0.macros = RecipeMacros() }), ("servings alone", { $0.macros = RecipeMacros(servings: 2) }),
    ("no servings", { $0.macros?.servings = nil }), ("zero grams", { $0.macros = RecipeMacros(servings: 1, calories: 5, proteinGrams: 0, carbsGrams: 0, fatGrams: 0) }),
    ("large numbers", { $0.macros = RecipeMacros(servings: 120, calories: 12_345, proteinGrams: 1_234, carbsGrams: 1_000, fatGrams: 999) }),
    ("only fat", { $0.macros = RecipeMacros(fatGrams: 9) }), ("nothing else", { $0 = GeneratedRecipe(title: "Rice", summary: "", ingredients: ["rice"], steps: ["Cook."], tips: []) }),
    ("empty items", { $0.steps.insert("", at: 1); $0.tips.append("  "); $0.extras.append("") }), ("a section with no body", { $0.extras.append("Storage:") }),
    ("a section with no name", { $0.extras.append(": chill") }), ("Layers last", { $0.extras.reverse() }), ("sections twice", { $0.extras.append("Storage: Freeze") })
] as [(String, (inout GeneratedRecipe) -> Void)] {
    var recipe = base
    change(&recipe)
    comesBack(recipe, .soups, what)
}

// random recipes out of all of it
var seed: UInt64 = CommandLine.arguments.dropFirst().first.flatMap(UInt64.init) ?? 11
func random(_ limit: Int) -> Int {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Int(seed >> 33) % limit
}
func pick<Value>(_ values: [Value]) -> Value { values[random(values.count)] }
let amounts = ["1", "2", "3", "1/2", "1 1/2 cups", "2 tbsp", "200 g", "1.5 kg", "1,5 l", "2-3 cloves", "1 (14 oz) can", "8 oz", "¾ cup", "a pinch of", "about 2 cups", "大さじ2", "350 ml", "3/4 lb", nil]
let names = ["chicken thighs", "eggs", "olive oil", "flour, sifted", "rice (cooked)", "milk", "garlic", "1/2-inch ginger pieces", "Öl", "鶏肉", "half and half", "80/20 ground beef"]
func randomRecipe() -> GeneratedRecipe {
    func texts(_ range: ClosedRange<Int>) -> [String] {
        (0..<range.lowerBound + random(range.count)).map { _ in random(4) == 0 ? pick(hard) + " " + pick(hard) : pick(hard + base.steps) }
    }
    var recipe = GeneratedRecipe(
        title: pick(hard), summary: random(4) == 0 ? "" : pick(hard), macros: random(4) == 0 ? nil : RecipeMacros(servings: 1 + random(12), calories: random(900)),
        ingredients: [], steps: texts(1...6), tips: texts(0...3), extras: texts(0...2).map { "Note: " + $0 }
    )
    recipe.applyStructuredIngredientEntries((0...random(6)).map { _ in GeneratedIngredient(quantity: pick(amounts), name: pick(names + hard)) })
    return recipe
}
for index in 0..<400 { comesBack(randomRecipe(), pick(RecipeFramework.allCases), "random recipe \(index)") }

// the stored form of a recipe reads back as the same recipe
for index in 0..<100 {
    let recipe = randomRecipe()
    let data = try! JSONEncoder().encode(recipe)
    Check.equal(sheet(try? JSONDecoder().decode(GeneratedRecipe.self, from: data)), sheet(recipe), "stored recipe \(index)")
}

// MARK: - Markdown typed by hand

let list = "- 2 eggs\n- 1 cup milk"
let steps = "1. Whisk the eggs.\n2. Cook them."
for (what, markdown) in [
    ("stars and plus signs", "# Omelet\n\nQuick.\n\n## Ingredients\n* 2 eggs\n+ 1 cup milk\n\n## Steps\n1) Whisk the eggs.\n2) Cook them."),
    ("dots", "# Omelet\n\nQuick.\n\n## Ingredients\n• 2 eggs\n• 1 cup milk\n\n## Steps\n1.Whisk the eggs.\n2.Cook them."),
    ("boxes", "# Omelet\n\nQuick.\n\n## Ingredients\n- [ ] 2 eggs\n- [x] 1 cup milk\n\n## Steps\n- [ ] Whisk the eggs.\n- [ ] Cook them."),
    ("no marks", "# Omelet\n\nQuick.\n\n## Ingredients\n2 eggs\n1 cup milk\n\n## Steps\nWhisk the eggs.\n\nCook them."),
    ("underlined headings", "Omelet\n======\n\nQuick.\n\nIngredients\n-----------\n\(list)\n\nSteps\n-----\n\(steps)"),
    ("one heading size", "# Omelet\n\nQuick.\n\n# Ingredients\n\(list)\n\n# Steps\n\(steps)"),
    ("closed headings", "# Omelet\n\nQuick.\n\n## Ingredients ##\n\(list)\n\n## Steps ##\n\(steps)"),
    ("headings with no space", "# Omelet\n\nQuick.\n\n##Ingredients\n\(list)\n\n#Steps\n\(steps)"),
    ("bold headings", "# Omelet\n\nQuick.\n\n**Ingredients:**\n\(list)\n\n__Steps__\n\(steps)"),
    ("rules", "# Omelet\n\nQuick.\n\n---\n\n## Ingredients\n\(list)\n\n***\n\n## Steps\n\(steps)\n\n___"),
    ("the steps first", "# Omelet\n\nQuick.\n\n## Steps\n\(steps)\n\n## Ingredients\n\(list)"),
    ("Windows line ends", "# Omelet\r\n\r\nQuick.\r\n\r\n## Ingredients\r\n- 2 eggs\r\n- 1 cup milk\r\n\r\n## Steps\r\n1. Whisk the eggs.\r\n2. Cook them.\r\n"),
    ("a title with no mark", "Omelet\n\nQuick.\n\n## Ingredients\n\(list)\n\n## Steps\n\(steps)"),
    ("a table", "# Omelet\n\nQuick.\n\n## Ingredients\n\n| Amount | Ingredient |\n|---|---|\n| 2 | eggs |\n| 1 cup | milk |\n\n## Steps\n\(steps)"),
    ("wrapped lines", "# Omelet\n\nQuick.\n\n## Ingredients\n\(list)\n\n## Steps\n1. Whisk\n   the eggs.\n2. Cook them."),
    ("tags", "# Omelet\n\n<p>Quick.</p>\n\n## Ingredients\n- <b>2</b> eggs\n- 1 cup&nbsp;milk<br>\n\n## Steps\n1. <em>Whisk</em> the eggs.\n2. Cook them.<!-- twice -->"),
    ("front matter", "---\ntags: [eggs]\n---\n\n# Omelet\n\nQuick.\n\n## Ingredients\n\(list)\n\n## Steps\n\(steps)"),
    ("empty items", "# Omelet\n\nQuick.\n\n## Ingredients\n\(list)\n- \n\n## Steps\n\(steps)\n3. \n\n## Tips\n\n- "),
    ("another language", "# Omelet\n\nQuick.\n\n## Zutaten\n\(list)\n\n## Zubereitung\n\(steps)")
] {
    let recipe = parse(markdown)
    Check.equal(
        [recipe?.title ?? "", recipe?.summary ?? ""] + (recipe?.ingredients ?? []) + (recipe?.steps ?? []) + (recipe?.tips ?? []) + (recipe?.extras ?? []),
        ["Omelet", "Quick.", "2 eggs", "1 cup milk", "Whisk the eggs.", "Cook them."], what
    )
    settles(markdown, .bowls, what)
}

let page = "# Omelet\n\nQuick.\n\n## Ingredients\n\(list)\n\n## Steps\n\(steps)"
for (what, markdown, structure) in [
    ("text before the title", "From my aunt.\n\n" + page, ""), ("a second title", page + "\n\n# Salad\n\nWith greens.", ""),
    ("a storage section", page + "\n\n## Storage\n\nKeep it chilled.\nFreeze the rest.", ""),
    ("a named group", page.replacingOccurrences(of: "- 1 cup", with: "\n### For the sauce\n- 1 cup"), ""),
    ("an unknown section", page + "\n\n## My aunt's story\n\nShe cooked eggs on Sundays.", ""), ("an empty section", page + "\n\n## Equipment", ""),
    ("text between lists", page.replacingOccurrences(of: "\n\n## Steps", with: "\n\nBuy fresh ones.\n\n## Steps"), ""),
    ("nested items", page + "\n   - gently\n   - slowly", ""), ("a loose paragraph", page + "\n\n   Let it rest.", ""),
    ("signs", page + "\n3. Heat <5 min at >90 °C & stir <gently>.", "3"), ("more nutrition", page + "\n\n## Nutrition\n- Servings: 2\n- Calories: 300 kcal\n- Fiber: 5 g\n- Saturated fat: 3 g\n- Low in sugar", ""),
    ("nutrition in a sentence", page + "\n\n## Nutrition\nServes 2. 300 kcal, 20 g protein, 5 g carbs, 12 g fat, 7 g fiber", "serves"),
    ("nutrition in a table", page + "\n\n## Nutrition\n| Nutrient | Amount |\n|---|---|\n| Calories | 300 kcal |\n| Iron | 2 mg |", "nutrient amount"),
    ("nutrition on one line", page + "\n\n## Nutrition\n- Calories: 300 kcal, Protein: 20 g", ""),
    ("nutrition twice", page + "\n\n## Nutrition\n- Calories: 300 kcal\n- Calories: 450 kcal with toast", ""),
    ("two Layers lines", page.replacingOccurrences(of: "Quick.", with: "Quick.\n\nLayers: Egg > Milk\n\nLayers: Milk > Toast"), ""),
    ("only Layers lines", page.replacingOccurrences(of: "Quick.", with: "Layers: Egg > Milk\n\nLayers: Milk > Toast"), ""),
    ("a rule on the first line", "---\n\nFrom my aunt.\n\n---\n\n" + page, ""), ("a link and code", page + "\n3. See [the video](https://a.b/c_d?e=1) and `stir`.", "3")
] { keeps(markdown, besides: structure, what) }
Check.equal(parse("# Omelet\n\nQuick.\n\n# Salad\n\n## Ingredients\n\(list)\n\n## Steps\n\(steps)")?.title, "Omelet", "the first of two titles")
Check.equal(parse(page + "\n\n## Storage\n\nKeep it chilled.")?.extras, ["Storage: Keep it chilled."], "a storage section is a section")
Check.equal(parse(page + "\n\n## Storage\n\nKeep it chilled.")?.steps.count, 2, "a storage section adds no step")

func macros(_ lines: String) -> RecipeMacros? { parse(page + "\n\n## Nutrition\n\n" + lines)?.macros }
func numbers(_ macros: RecipeMacros?) -> [Int?] { [macros?.servings, macros?.calories, macros?.proteinGrams, macros?.carbsGrams, macros?.fatGrams] }
for (text, expected) in [
    ("- Servings: 4-6\n- Calories: 1,250 kcal", [4, 1250, nil, nil, nil]), ("- Porciones: 4\n- Calorías: 520 kcal\n- Proteínas: 38 g", [4, 520, 38, nil, nil]),
    ("- Portionen: 2\n- Kalorien: 400\n- Eiweiß: 20 g\n- Kohlenhydrate: 30 g\n- Fett: 10 g", [2, 400, 20, 30, 10]), ("- Servings 4\n- 520 kcal\n- 38 g protein", [4, 520, 38, nil, nil]),
    ("Calories: 99999999999999999999999 kcal\nFat: 5 g", [nil, nil, nil, nil, 5]), ("- Fiber: 5 g\n- Fat: 2 g", [nil, nil, nil, nil, 2])
] as [(String, [Int?])] { Check.equal(numbers(macros(text)), expected, text) }

// a rendered page with lines moved, cut, doubled and marked differently still settles
for index in 0..<400 {
    var lines = render(randomRecipe(), .bakes).components(separatedBy: "\n")
    for _ in 0...random(4) {
        let place = random(lines.count)
        switch random(6) {
        case 0: lines.remove(at: place)
        case 1: lines.insert(pick(lines), at: place)
        case 2: lines.insert(pick(hard), at: place)
        case 3: lines[place] = "  " + lines[place]
        case 4: lines[place] = pick(["- ", "> ", "## ", "3. ", "**"]) + lines[place]
        default: lines.swapAt(place, random(lines.count))
        }
        if lines.isEmpty { lines = [""] }
    }
    let markdown = lines.joined(separator: "\n")
    if parse(markdown, .bakes) != nil { settles(markdown, .bakes, "changed page \(index)") }
}

// MARK: - Through the builder

func settle() async { try? await Task.sleep(for: .milliseconds(2)) }
let service = RecipeGenerationService()
func builder(_ markdown: String, _ framework: RecipeFramework = .bowls, entries: [GeneratedIngredient] = []) -> RecipeBuilderViewModel {
    let model = RecipeBuilderViewModel(framework: framework, generationService: service)
    model.updateRecipeMarkdown(markdown, preservedIngredientEntries: entries)
    return model
}

//* random servings and units, then the start again
func goesAndReturns(_ model: RecipeBuilderViewModel, _ what: String) async {
    var saved: (recipe: GeneratedRecipe, markdown: String)?
    model.onRecipeGenerated = { saved = ($0, $1) }
    let (written, isMixed) = (model.recipeMarkdown, model.isRecipeInMixedUnits)
    guard let servings = model.recipeServings else { return Check.that(false, "\(what) has no servings") }
    func check(_ state: String) {
        Check.equal(model.currentRecipe?.ingredients, parse(model.recipeMarkdown, model.framework)?.ingredients, "\(what) \(state), the recipe beside its paper")
        guard let saved else { return }
        Check.equal(saved.markdown, model.recipeMarkdown, "\(what) \(state), the saved text")
        Check.equal(sheet(saved.recipe), sheet(model.currentRecipe), "\(what) \(state), the saved recipe")
    }
    // the picker shows the paper's units, or a setting when it has none, and only ever asks for the other ones
    func other(_ system: CookingMeasurementSystem) -> CookingMeasurementSystem { system == .metric ? .usCustomary : .metric }
    let home = model.recipeMeasurementSystem ?? pick(CookingMeasurementSystem.allCases)
    model.switchRecipeUnits(to: other(home))
    // with nothing to convert the paper has no units to come back from
    let hasUnits = model.recipeMarkdown != written
    check("in the other units")
    if hasUnits { model.switchRecipeUnits(to: home) }
    // a recipe in both systems comes back with every amount in the home units, and stays that way from then on
    let (start, recipe) = (model.recipeMarkdown, model.currentRecipe)
    if isMixed {
        Check.that(!model.isRecipeInMixedUnits && model.recipeMeasurementSystem == home, "\(what) in \(home) is still mixed")
        model.switchRecipeUnits(to: other(home))
        model.switchRecipeUnits(to: home)
    }
    Check.equal(model.recipeMarkdown, isMixed ? start : written, "\(what) to \(other(home)) and back")
    for count in [1, 3, 7, 24, 1000] where count != servings {
        model.scaleRecipeServings(to: count)
        check("for \(count)")
        Check.equal(model.recipeServings, count, "\(what) for \(count)")
        Check.equal(model.currentRecipe?.steps.count, recipe?.steps.count, "\(what) for \(count) keeps its steps")
        model.scaleRecipeServings(to: servings)
        Check.equal(model.recipeMarkdown, start, "\(what) for \(count) and back")
        Check.equal(sheet(model.currentRecipe), sheet(recipe), "\(what) for \(count) and back, the recipe")
    }
    for _ in 0..<6 {
        if !hasUnits || random(2) == 0 { model.scaleRecipeServings(to: 1 + random(16)) } else { model.switchRecipeUnits(to: other(model.recipeMeasurementSystem ?? home)) }
    }
    check("after six changes")
    model.scaleRecipeServings(to: servings)
    if hasUnits { model.switchRecipeUnits(to: home) }
    Check.equal(model.recipeMarkdown, start, "\(what) after six changes and back")
}

await goesAndReturns(builder(render(base), entries: base.ingredientEntries), "a saved recipe")
await goesAndReturns(builder(render(base)), "a recipe with no stored entries")
await goesAndReturns(RecipeBuilderViewModel(framework: .bowls, initialMarkdown: render(base), generationService: service), "a recipe the builder opens with")
await goesAndReturns(builder(page + "\n3. Bake at 180°C or 350°F.\n\n## Nutrition\n- Servings: 2\n- Fiber: 5 g"), "a page typed by hand")
await goesAndReturns(builder("# Pan\n\n**Zutaten**\n* 1,5 kg *Mehl*\n* 200 ml Milch\n\n## Schritte\n1) Bei 200 °C backen.\n\n## Nutrition\n- Portionen: 4"), "a German page")
for index in 0..<150 {
    var recipe = randomRecipe()
    recipe.title = "Dinner \(index)"
    recipe.macros = recipe.macros ?? RecipeMacros(servings: 4)
    let framework = pick(RecipeFramework.allCases)
    let model = builder(render(recipe, framework), framework, entries: recipe.ingredientEntries)
    Check.equal(model.currentRecipe?.ingredients, onPaper(recipe).ingredients, "random recipe \(index) opened")
    await goesAndReturns(model, "random recipe \(index)")
}

// a generated recipe is the same on the paper, in the builder and in its file
for (what, change) in [
    ("entries", { _ in }), ("ingredient lines alone", { $0.ingredients = ["2 cups flour", "a lemon", "1 egg - beaten"]; $0.ingredientEntries = [] }),
    ("a name on two lines", { $0.ingredientEntries[1].name = "rice\nrinsed" }), ("empty items", { $0.steps.append(""); $0.tips = [" "] })
] as [(String, (inout GeneratedRecipe) -> Void)] {
    var recipe = base
    change(&recipe)
    service.next = recipe
    let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
    var saved: GeneratedRecipe?
    model.onRecipeGenerated = { recipe, _ in saved = recipe }
    model.submitRecipePrompt("dinner")
    for _ in 0..<400 where saved == nil { await settle() }
    Check.equal(model.currentRecipe?.ingredients, onPaper(recipe).ingredients, "a generated recipe with \(what)")
    Check.equal(sheet(saved), sheet(model.currentRecipe), "a generated recipe with \(what), as saved")
    await goesAndReturns(model, "a generated recipe with \(what)")
}

// scaling leaves everything else on the page alone
let long = page + "\n3. Heat <5 min at >90 °C.\n\n## Storage\n\nKeep it chilled.\n\n## Nutrition\n- Servings: 2\n- Calories: 300 kcal\n- Fiber: 5 g"
let scaled = builder(long)
scaled.scaleRecipeServings(to: 4)
for text in ["- 4 eggs", "- 2 cups milk", "<5 min at >90 °C", "Chill", "Fiber: 5 g", "Servings: 4"].filter({ $0 != "Chill" }) {
    Check.that(scaled.recipeMarkdown.replacingOccurrences(of: "\\", with: "").contains(text), "\(text) is missing after scaling\n\(scaled.recipeMarkdown)")
}
Check.equal(scaled.currentRecipe?.extras, ["Storage: Keep it chilled."], "a typed section after scaling")

// a review shows the nutrition lines it leaves alone, and accepting it keeps them
var review = RecipeEditPendingDiff(recipe: parse(long)!)
review.merge(RecipeEditToolCallApplier.apply([RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(to: "400 kcal"))], to: parse(long)!).changes)
Check.that(RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true).contains("Fiber: 5 g"), "a review hides the fiber")
Check.equal(review.proposedRecipe.macros, RecipeMacros(servings: 2, calories: 400, others: ["Fiber: 5 g"]), "an accepted nutrition change")

// a page that stopped reading as a recipe is never overwritten by the recipe it used to be
let emptied = builder(render(base), entries: base.ingredientEntries)
let rest = "<h1>Lemon Chicken</h1>\n\nNotes only, 2 eggs."
emptied.typeRecipeMarkdown(rest)
emptied.scaleRecipeServings(to: 8)
emptied.switchRecipeUnits(to: .metric)
Check.equal(emptied.recipeMarkdown, rest, "notes after a servings change")

// amounts too large to count are text
let huge = builder(page.replacingOccurrences(of: "2 eggs", with: "99999999999999999999999999 cups eggs") + "\n\n## Nutrition\n- Servings: 2")
huge.scaleRecipeServings(to: 4)
huge.switchRecipeUnits(to: .metric)
Check.that(huge.recipeMarkdown.contains("99999999999999999999999999 cups eggs"), "a huge amount\n\(huge.recipeMarkdown)")

// MARK: - A model's reply

// every line is in the recipe or in the report
for index in 0..<400 {
    let recipe = randomRecipe()
    var lines = RecipeLineFormatParser.formatRecipe(recipe).components(separatedBy: .newlines)
    for _ in 0..<random(5) { lines.insert(pick(hard).components(separatedBy: .newlines)[0], at: random(lines.count)) }
    let (read, report) = RecipeLineFormatParser.parse(lines.joined(separator: "\n"), isComplete: true)
    // a line reported as an item, a paragraph or the rest of one has to be in the recipe, less an article before a food
    let isKept = { (rule: RecipeLineFormatParser.Report.Rule) in [.item, .continuation, .paragraph].contains(rule) }
    let reported = Set((report.entries.filter { !isKept($0.rule) }.map(\.line) + report.unplaced).flatMap(words))
    let held = Set(words(read.map(text) ?? ""))
    let lost = lines.flatMap(words).filter { !reported.contains($0) && !held.contains($0) && !$0.allSatisfy(\.isNumber) && !["a", "an", "br"].contains($0) }
    Check.that(lost.isEmpty, "reply \(index) lost \(lost)\n\(lines.joined(separator: "\n"))")
}

// a recipe written again counts once, and edits after it change the copy they follow
let written = "T: Pork Chops\nS: A quick dinner.\nI:\n1. 4 | pork chops\n2. 2 tbsp | butter\n3. 1 tsp | salt\nP:\n1. Salt the chops.\n2. Fry them.\nK:\n1. Rest them."
let pork = RecipeLineFormatParser.parse(written, isComplete: true).recipe!
for (what, copy) in [("the same copy", written), ("a bold title", written.replacingOccurrences(of: "T: Pork Chops", with: "T: **Pork chops**")),
                     ("a fence", "```\n\(written)\n```"), ("a copy that stops early", String(written.prefix(90)))] {
    let (recipe, report) = RecipeLineFormatParser.parse(written + "\n\n" + copy, isComplete: true)
    Check.equal(sheet(recipe), sheet(pork), "a recipe written twice, with \(what)")
    Check.equal(report.unplaced, [], "unplaced lines after \(what)")
}
let shorter = written.replacingOccurrences(of: "\n2. 2 tbsp | butter\n3. 1", with: "\n2. 1") + "\nN: 2 servings, 300 kcal, 30 P, 2 C, 20 F"
let (second, secondReport) = RecipeLineFormatParser.parse(written + "\n\n" + shorter, isComplete: true)
Check.equal(second?.ingredients, ["4 pork chops", "1 tsp salt"], "the ingredients of the last copy")
Check.that(secondReport.entries.contains { $0.rule == .duplicate && $0.line == "2 tbsp butter" }, "the butter left out of the last copy is not reported")
for end in written.indices {
    let streamed = RecipeLineFormatParser.parse(written + "\n\n" + written[..<end]).recipe
    Check.equal(sheet(streamed), sheet(pork), "a second copy, cut after \(written[..<end].suffix(12))")
}

func after(_ lines: String, _ rewrite: String = written) -> GeneratedRecipe {
    RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: rewrite + "\n\n" + lines, to: pork), to: pork).recipe
}
Check.equal(after("add K1: Freeze leftovers.").tips, ["Rest them.", "Freeze leftovers."], "a tip added after a rewrite")
Check.equal(after("1. replace I2: 3 tbsp | butter\n2. remove I3").ingredients, ["4 pork chops", "3 tbsp butter"], "numbered edits after a rewrite")
Check.equal(after("remove K1").tips, [], "the only tip removed after a rewrite")
Check.equal(after("remove P2").steps, ["Salt the chops."], "the last step removed after a rewrite")
Check.equal(after("replace P1: Dry the chops.", String(written.dropLast(17))).tips, ["Rest them."], "a tip the rewrite left out")
Check.equal(after("set T: Best Chops\nN: 2 servings, 300 kcal, 30 P, 2 C, 20 F").macros?.calories, 300, "nutrition after the edits")
let wordy = written.replacingOccurrences(of: "2. Fry them.", with: "2. Add ingredients 2 to 3 and fry.")
Check.equal(after("", wordy).steps, ["Salt the chops.", "Add ingredients 2 to 3 and fry."], "a step that opens like an edit")
Check.equal(after("", wordy.replacingOccurrences(of: "1. Salt", with: "Salt").replacingOccurrences(of: "2. Add", with: "Add")).steps,
            ["Salt the chops.", "Add ingredients 2 to 3 and fry."], "a step that opens like an edit, with no number")

// a rewrite turns any set of sections into its own, and leaves the others alone when it stops early
// a reply can write the Layers line with a full-width colon, where a summary on the paper stays text
Check.that(!RecipeMarkdownRenderer.render(recipe: { var recipe = base; recipe.summary = "Layers：Rice"; return recipe }(), framework: .bowls).contains("\\："), "an escaped full-width colon")
for line in ["X: Layers：Egg > Milk", "X：Layers：Egg > Milk", "\nLayers：Egg > Milk", "\nLayers: Egg > Milk"] {
    let reply = RecipeResponseParser.recipe(from: "T: Toast\nS: Quick.\nI:\n1. 2 | eggs\n2. 1 cup | milk\nP:\n1. Whisk.\n2. Fry.\n" + line)
    Check.equal(reply?.layersLine, "Egg > Milk", "a reply with \(line)")
    Check.equal(reply?.summary, "Quick.", "the summary beside \(line)")
    Check.equal(RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: "set " + line.trimmingCharacters(in: .newlines), to: base), to: base).recipe.layersLine, "Egg > Milk", "an edit with \(line)")
}

let kept = ["Storage: Chill overnight", "Serving ideas: Rice", "Olive Style: Add olives", "Seed Style: Add seeds", "Storage: Freeze", "Layers: Pork > Butter > Salt",
            "Layers: Pork > Salt", "Equipment: A pan", "保存: 冷蔵庫で2日", "Keep it <warm> at 5:30"]
func sorted(_ recipe: GeneratedRecipe) -> [String] { recipe.extras.sorted() }
for index in 0..<300 {
    var old = pork
    var new = pork
    old.extras = (0..<random(4)).map { _ in pick(kept) }
    new.extras = (0..<random(4)).map { _ in pick(kept) }
    for recipe in [old, new] where recipe.extras.filter({ $0.hasPrefix("Layers") }).count > 1 { old.extras = []; new.extras = [] }
    new.macros = RecipeMacros(servings: 2, calories: 300, proteinGrams: 30, carbsGrams: 2, fatGrams: 20)
    let patch = RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: RecipeLineFormatParser.formatRecipe(new), to: old), to: old)
    let layers = new.layersLine == nil ? old.extras.filter { $0.hasPrefix("Layers") } : []
    Check.equal(sorted(patch.recipe), (new.extras + layers).sorted(), "rewrite \(index) of \(old.extras)")
    var review = RecipeEditPendingDiff(recipe: old)
    review.merge(patch.changes)
    Check.equal(sheet(review.proposedRecipe), sheet(patch.recipe), "the review of rewrite \(index)")
    for change in review.changes { review.reject(change.id) }
    Check.equal(sorted(review.proposedRecipe), sorted(old), "rejecting rewrite \(index)")
    let part = RecipeResponseParser.edits(from: "T: Pork Chops\nS: A quick dinner.\nI:\n1. 4 | pork chops", to: old)
    Check.that(!part.contains { $0.name.hasSuffix("section") }, "a rewrite that stopped early took out \(part)")
}
let twice = RecipeLineFormatParser.parse(written + "\nX: Storage: Chill.\n\n" + written + "\nX: Storage: Freeze.\nX: Equipment: A pan.", isComplete: true)
Check.equal(twice.recipe?.extras, ["Storage: Freeze.", "Equipment: A pan."], "the sections of the last copy")

func row(_ text: String) -> [String] {
    RecipeLineFormatParser.parseIngredientColumns(text).map { [$0.quantity ?? "", $0.name, $0.variant ?? ""] } ?? []
}
for (text, cells) in [
    ("4 pork chops | bone-in or thick-cut", ["4", "pork chops", "bone-in or thick-cut"]), ("1 lb chicken thighs | skinless | diced", ["1 lb", "chicken thighs", "skinless, diced"]),
    ("2 quails | halved", ["2", "quails", "halved"]), ("2 salmon fillets | 1 inch thick", ["2", "salmon fillets", "1 inch thick"]),
    ("1 thumb | ginger | peeled", ["1 thumb", "ginger", "peeled"]), ("1 thumb | fresh ginger", ["1 thumb", "fresh ginger", ""]),
    ("2 tbsp olive | oil", ["2 tbsp olive", "oil", ""]), ("2 large | eggs", ["2 large", "eggs", ""]), ("2 | large | eggs", ["2 large", "eggs", ""]),
    ("1 cup | dried cranberries | chopped", ["1 cup", "dried cranberries", "chopped"]), ("1 pc | red bell pepper | sliced", ["1 pc", "red bell pepper", "sliced"]),
    ("3 pcs | shallots", ["3 pcs", "shallots", ""]), ("2 pcs. shallots", ["2 pcs.", "shallots", ""])
] { Check.equal(row(text), cells, text) }

// half of an amount never shows as a food
for text in ["1.5 cups | rice", "1 1/2 cups | rice", "1½ cups | rice", "2 large | eggs", "3 | cloves | garlic", "1-2 | limes", "1 (14 oz) can | beans", "2 x 400 g cans | beans",
             "1 (14 oz) can beans", "2 large eggs", "Salt and pepper | to taste", "4 pork chops | bone-in"] {
    let whole = row(text)
    for end in text.indices {
        let part = RecipeLineFormatParser.parse("T: Bowl\nI:\n1. 1 lb | beef\n2. " + text[..<end])
        Check.equal(part.report.unplaced, [], "unplaced lines in \(text[..<end])")
        guard let entry = part.recipe?.ingredientEntries.dropFirst().first else { continue }
        Check.that((entry.quantity ?? "") == whole[0] && whole[1].hasPrefix(entry.name), "\(text[..<end]) shows \(entry) on the way to \(whole)")
    }
}
Check.equal(RecipeLineFormatParser.parse("T: Bowl\nI:\n1. 1 lb | beef\n2.  |\nP:\n1. Cook.", isComplete: true).report.unplaced, [], "an empty row")

Check.finish("Markup round trip")
SWIFT
{ echo '@testable import ClaudiaCore'; cat "$core_root/claudia-cooks/ViewModels/RecipeBuilderViewModel.swift"; } > "$out/RecipeBuilderViewModel.swift"
swiftc $core_flags -I "$core" -L "$core" -lClaudiaCore -Xlinker -rpath -Xlinker "$core" \
    "$core_root"/test/lib/*.swift "$core_root/claudia-cooks/Services/MacroCalculationsPreferenceStore.swift" "$out/RecipeBuilderViewModel.swift" "$out/main.swift" -o "$out/test"
(cd "$core_root/claudia-cooks" && "$out/test" "$@")
