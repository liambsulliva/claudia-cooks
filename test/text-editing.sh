#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import WebKit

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

// holds every edit open until the test finishes it
final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    var edits: [(recipe: GeneratedRecipe, finish: CheckedContinuation<[RecipeEditToolCall], Error>)] = []
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        throw CancellationError()
    }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        let calls = try await withCheckedThrowingContinuation { edits.append((recipe, $0)) }
        return RecipeEditToolCallApplier.apply(calls, to: recipe)
    }
}

func call(_ name: String, _ index: Int? = nil, from: String? = nil, to: String? = nil) -> RecipeEditToolCall {
    RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(index: index, from: from, to: to))
}

func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what)
}

func expect<Value: Equatable>(_ value: Value, _ expected: Value, _ what: String) {
    precondition(value == expected, "\(what) gave \(value), not \(expected)")
}

var base = GeneratedRecipe(
    title: "Chicken Bowl", summary: "A quick dinner.",
    macros: RecipeMacros(servings: 2, calories: 500, proteinGrams: 30, carbsGrams: 40, fatGrams: 20),
    ingredients: [], steps: ["Heat the oil.", "Cook the chicken.", "Serve over the rice."], tips: ["Rest the chicken."]
)
base.applyStructuredIngredientEntries([
    GeneratedIngredient(quantity: "1 lb", name: "chicken", variant: "thigh"),
    GeneratedIngredient(quantity: "2 cups", name: "rice"),
    GeneratedIngredient(quantity: "1 tbsp", name: "olive oil")
])
let paper = RecipeMarkdownRenderer.render(recipe: base, framework: .bowls)
precondition(paper.contains("- 1 lb chicken thighs\n- 2 cups rice\n- 1 tbsp olive oil"))

let service = RecipeGenerationService()
let model = RecipeBuilderViewModel(framework: .bowls, generationService: service)
var saved: [GeneratedRecipe] = []
model.onRecipeGenerated = { recipe, _ in saved.append(recipe) }

func open(_ markdown: String = paper, entries: [GeneratedIngredient] = base.ingredientEntries) {
    model.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: true)
    model.updateRecipeMarkdown(markdown, preservedIngredientEntries: entries)
}
func type(_ old: String, _ new: String) {
    precondition(model.recipeMarkdown.contains(old), "\(old) is not on the paper")
    model.updateRecipeMarkdown(model.recipeMarkdown.replacingOccurrences(of: old, with: new))
}
func edit(_ calls: [RecipeEditToolCall]) async {
    let count = service.edits.count
    precondition(model.submitRecipeEditPrompt("change it"))
    await until("edit starts") { service.edits.count == count + 1 }
    service.edits[count].finish.resume(returning: calls)
    await until("edit ends") { !model.isGenerating }
}
func change(_ section: RecipeEditSection, after: String?) -> UUID {
    model.pendingRecipeEdit!.changes.first { $0.section == section && $0.after == after }!.id
}

// MARK: - Typed ingredients

// untouched lines keep their entry, and a changed amount keeps the variant
open()
expect(model.currentRecipe!.ingredientEntries, base.ingredientEntries, "an opened recipe")
type("1 lb chicken", "3 lb chicken")
type("2 cups rice", "2 cups brown rice")
type("- 1 tbsp olive oil", "- 1 tbsp olive oil\n- 1 1/2 cups stock")
let typedEntries = [
    GeneratedIngredient(quantity: "3 lb", name: "chicken", variant: "thigh"),
    GeneratedIngredient(quantity: "2 cups", name: "brown rice"),
    GeneratedIngredient(quantity: "1 tbsp", name: "olive oil"),
    GeneratedIngredient(quantity: "1 1/2 cups", name: "stock")
]
expect(model.currentRecipe!.ingredientEntries, typedEntries, "typed lines")

// the model is sent the typed lines, and accepting its edit leaves them alone
await edit([call("set_title", to: "Big Chicken Bowl")])
expect(service.edits.last!.recipe.ingredientEntries, typedEntries, "the recipe sent to the model")
expect(model.pendingRecipeEdit!.changes.map(\.section), [.title], "changes in review")
model.acceptAllPendingRecipeEditChanges()
expect(saved.last!.ingredientEntries, typedEntries, "the saved recipe")
expect(saved.last!.macros, base.macros, "the saved nutrition")
precondition(model.recipeMarkdown.contains("- 3 lb chicken thighs\n- 2 cups brown rice\n- 1 tbsp olive oil\n"))

// moved, repeated and deleted lines
open()
type("- 1 lb chicken thighs\n- 2 cups rice\n- 1 tbsp olive oil", "- 1 tbsp olive oil\n- 1 lb chicken thighs\n- 1 lb chicken thighs")
expect(
    model.currentRecipe!.ingredientEntries,
    [base.ingredientEntries[2], base.ingredientEntries[0], GeneratedIngredient(quantity: "1 lb", name: "chicken thighs")],
    "moved and repeated lines"
)

// a unit switch converts the typed amounts, also where the amount is more than a number and a unit
for (line, metric) in [
    ("3 cups rice", "700 ml rice"), ("1 1/2 cups rice", "350 ml rice"),
    ("1 to 2 cups rice", nil), ("8 fl oz cream", nil), ("2 pt stock", nil), ("2 cups of rice", nil)
] as [(String, String?)] {
    open()
    type("2 cups rice", line)
    let expected = metric ?? RecipeUnitConverter.convertAmount(in: line, to: .metric)
    precondition(expected != line, "\(line) has no metric amount")
    model.switchRecipeUnits(to: .metric)
    precondition(model.recipeMarkdown.contains("- 450 g chicken thighs\n- \(MarkdownToHTML.escapeMarkdown(expected))\n"),
                 "\(line) did not become \(expected) in \(model.recipeMarkdown)")
    expect(model.currentRecipe!.ingredientEntries[0].variant, "thigh", "the untouched line after a switch")
}

// MARK: - Accept All

// changes denied on their own stay denied, in every section and for added, removed and replaced lines
open()
await edit([
    call("set_title", to: "Tofu Bowl"), call("set_summary", to: "A slow dinner."),
    call("replace_ingredient", 1, to: "1 lb tofu"), call("remove_ingredient", 2), call("add_ingredient", 3, to: "1 cup kale"),
    call("replace_step", 1, to: "Warm the oil."), call("remove_step", 2), call("add_step", 3, to: "Add lime."),
    call("add_tip", to: "Use day-old rice."), call("set_macros", to: "2 servings, 400 kcal, 20 g P, 40 g C, 10 g F")
])
let macrosChange = model.pendingRecipeEdit!.changes.first { $0.section == .macros }!.id
for id in [
    change(.title, after: "Tofu Bowl"), change(.ingredients, after: "1 lb tofu"), change(.ingredients, after: nil),
    change(.ingredients, after: "1 cup kale"), change(.steps, after: nil), change(.steps, after: "Add lime."), macrosChange
] {
    model.denyPendingRecipeEditChange(id)
}
let accepted = change(.summary, after: "A slow dinner.")
model.acceptPendingRecipeEditChange(accepted)
expect(model.pendingRecipeEdit!.changes.map(\.section), [.steps, .tips], "changes left to review")

// a later prompt starts from the reviewed recipe, without the denied changes
await edit([call("replace_step", 3, to: "Serve over noodles.")])
expect(service.edits.last!.recipe.title, "Chicken Bowl", "the title sent after a denial")
expect(service.edits.last!.recipe.ingredientEntries, base.ingredientEntries, "the ingredients sent after a denial")
model.acceptAllPendingRecipeEditChanges()
func checkAccepted(_ recipe: GeneratedRecipe) {
    expect(recipe.title, "Chicken Bowl", "title")
    expect(recipe.summary, "A slow dinner.", "summary")
    expect(recipe.ingredientEntries, base.ingredientEntries, "ingredients")
    expect(recipe.steps, ["Warm the oil.", "Cook the chicken.", "Serve over noodles."], "steps")
    expect(recipe.tips, ["Rest the chicken.", "Use day-old rice."], "tips")
    expect(recipe.macros, base.macros, "nutrition")
}
checkAccepted(saved.last!)
checkAccepted(model.currentRecipe!)
precondition(model.pendingRecipeEdit == nil && !model.recipeMarkdown.contains("ofu"))

// an edit to the second of two equal steps changes that one
var twice = base
twice.steps = ["Stir.", "Cook the chicken.", "Stir."]
let patch = RecipeEditToolCallApplier.apply([call("replace_step", 3, from: "stir.", to: "Rest.")], to: twice)
expect(patch.recipe.steps, ["Stir.", "Cook the chicken.", "Rest."], "an edit to a repeated step")

// MARK: - Typing on the paper

final class Page: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var posts: [String] = []
    var isLoaded = false
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "markdownChange" { posts.append(message.body as! String) }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoaded = true }
}

// a page that never answers fails the test
DispatchQueue.global().asyncAfter(deadline: .now() + 60) { fatalError("the page took over a minute") }

_ = NSApplication.shared
let page = Page()
let configuration = WKWebViewConfiguration()
for name in ["markdownChange", "scrollChange", "acceptChange", "denyChange"] {
    configuration.userContentController.add(page, name: name)
}
let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 600), configuration: configuration)
webView.navigationDelegate = page

@discardableResult
func run(_ script: String) async -> Any? {
    do { return try await webView.evaluateJavaScript(script + "; true") } catch { fatalError("\(script) threw \(error)") }
}
func show(_ html: String, isInteractive: Bool) async {
    let script = RecipeMarkdownDocument.updateBodyJavaScript(bodyHTML: html, isInteractive: isInteractive, scroll: .top)!
    let applied = try? await webView.evaluateJavaScript(script) as? Bool
    precondition(applied == true, "the page did not take the new body")
}
func typeOnPaper(_ text: String, atEndOf selector: String) async {
    await run("""
    (function() {
        var range = document.createRange();
        range.selectNodeContents(document.querySelector('\(selector)'));
        range.collapse(false);
        var selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        document.execCommand('insertText', false, '\(text)');
    })()
    """)
}
func pageText() async -> String {
    (try? await webView.evaluateJavaScript("document.body.textContent") as? String) ?? ""
}
func letPostsArrive() async { try? await Task.sleep(for: .milliseconds(600)) }
let reads = { (markdown: String) in RecipeMarkdownRecipeParser.parse(markdown, framework: .bowls)! }

webView.loadHTMLString(RecipeMarkdownDocument.html(markdown: paper, framework: .bowls), baseURL: nil)
await until("page loads") { page.isLoaded }
await run("document.body.spellcheck = false")

// typing in a step posts numbered steps and the whole Nutrition section
await typeOnPaper(" Keep stirring.", atEndOf: "ol li:nth-child(2)")
await until("typing posts") { page.posts.count == 1 }
precondition(page.posts[0].contains("1. Heat the oil.\n2. Cook the chicken. Keep stirring.\n3. Serve over the rice."), page.posts[0])
expect(reads(page.posts[0]).macros, base.macros, "nutrition after typing")
expect(reads(page.posts[0]).ingredients, base.ingredients, "ingredients after typing")

// typing just before a review opens, and typing that gets through during it, post nothing
var review = RecipeEditPendingDiff(recipe: base)
review.merge(RecipeEditToolCallApplier.apply(
    [call("replace_step", 2, to: "Cook the tofu."), call("set_macros", to: "2 servings, 400 kcal, 20 g P, 40 g C, 10 g F")],
    to: base
).changes)
let diff = RecipeMarkdownDiffRenderer.body(pendingDiff: review, framework: .bowls, isReviewEnabled: true)
await typeOnPaper(" Late.", atEndOf: "ol li:nth-child(1)")
await show(diff, isInteractive: false)
await typeOnPaper(" Typed.", atEndOf: ".diff-list li")
await show(diff, isInteractive: true)
await typeOnPaper(" Forced.", atEndOf: ".diff-list li")
let typedOnDiff = await pageText()
precondition(typedOnDiff.contains("Forced."), "the forced typing never reached the diff page")
await letPostsArrive()
expect(page.posts.count, 1, "posts during a review")

// the paper takes typing again after the review, with blank steps left out and the numbers in order
var long = base
long.steps = (1...10).map { "Do part \($0)." }
await show(RecipeMarkdownDocument.bodyHTML(markdown: RecipeMarkdownRenderer.render(recipe: long, framework: .bowls), framework: .bowls), isInteractive: true)
await run("document.querySelector('ol li:nth-child(9)').insertAdjacentHTML('afterend', '<li><br></li>')")
await typeOnPaper(" Done.", atEndOf: "ol li:last-child")
await until("typing after the review posts") { page.posts.count == 2 }
expect(reads(page.posts[1]).steps, (1...9).map { "Do part \($0)." } + ["Do part 10. Done."], "ten steps and a blank one")
precondition(page.posts[1].contains("\n10. Do part 10. Done."), page.posts[1])
expect(reads(page.posts[1]).macros, base.macros, "nutrition after the review")

// text that reaches the view model during a review leaves the recipe and the review alone
open()
await edit([call("replace_step", 2, to: "Cook the tofu.")])
let pending = model.pendingRecipeEdit
model.updateRecipeMarkdown(paper.replacingOccurrences(of: "2. Cook", with: "- Cook"))
precondition(model.recipeMarkdown == paper && model.pendingRecipeEdit == pending)
model.acceptAllPendingRecipeEditChanges()
expect(saved.last!.steps, ["Heat the oil.", "Cook the tofu.", "Serve over the rice."], "steps after the review")
expect(saved.last!.macros, base.macros, "nutrition after Accept All")


func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

// MARK: - Sections in review

// a section accepted or denied on its own reaches the paper and the saved recipe, and undo and redo take it back and forth
var stored = base
stored.extras = ["Storage: Chill overnight.", "Equipment: A pan."]
open(RecipeMarkdownRenderer.render(recipe: stored, framework: .bowls))
await edit([
    call("replace_section", to: "Storage: Freeze it."), call("add_section", to: "Pairing: Iced tea."),
    RecipeEditToolCall(name: "remove_section", arguments: RecipeEditToolArguments(title: "Equipment"))
])
expect(model.pendingRecipeEdit!.changes.map(\.section), [.extras, .extras, .extras], "sections in review")
await settle()
model.acceptPendingRecipeEditChange(change(.extras, after: "Storage: Freeze it."))
await settle()
model.denyPendingRecipeEditChange(change(.extras, after: nil))
await settle()
expect(saved.last!.extras, ["Storage: Freeze it.", "Equipment: A pan."], "the saved sections")
let sectionUndo = model.recipeEditUndoManagerForPreview
sectionUndo.undo()
expect(model.pendingRecipeEdit!.changes.count, 2, "sections in review after one undo")
sectionUndo.undo()
expect(model.pendingRecipeEdit!.changes.count, 3, "sections in review after two undos")
expect(model.currentRecipe!.extras, stored.extras, "the sections after two undos")
sectionUndo.redo()
sectionUndo.redo()
expect(model.currentRecipe!.extras, ["Storage: Freeze it.", "Equipment: A pan."], "the sections after two redos")
// a queued edit works on the sections in review
await edit([call("replace_section", to: "Pairing: Mint tea.")])
expect(service.edits.last!.recipe.extras, ["Storage: Freeze it.", "Equipment: A pan.", "Pairing: Iced tea."], "the sections sent to the model")
model.acceptAllPendingRecipeEditChanges()
expect(saved.last!.extras, ["Storage: Freeze it.", "Equipment: A pan.", "Pairing: Mint tea."], "the sections after accepting all")

// MARK: - A new serving count in review

// the count and its amounts reach the paper together, and undo and redo take both back and forth
open()
await edit([RecipeEditToolCall(name: "scale_servings", arguments: RecipeEditToolArguments(servings: 4))])
expect(model.pendingRecipeEdit!.changes.map(\.section), [.ingredients, .ingredients, .ingredients, .macros], "scaled lines in review")
let scaled = model.pendingRecipeEdit!.proposedRecipe
await settle()
model.acceptPendingRecipeEditChange(model.pendingRecipeEdit!.changes[0].id)
await settle()
expect(saved.last!.macros!.servings, 4, "the saved count after one scaled line")
expect(saved.last!.ingredients, [scaled.ingredients[0]] + base.ingredients.dropFirst(), "the saved lines after one")
let servingsUndo = model.recipeEditUndoManagerForPreview
servingsUndo.undo()
expect(model.currentRecipe!.macros, base.macros, "the count after an undo")
expect(model.currentRecipe!.ingredients, base.ingredients, "the lines after an undo")
expect(model.pendingRecipeEdit!.changes.count, 4, "scaled lines in review after an undo")
servingsUndo.redo()
expect(model.currentRecipe!.macros!.servings, 4, "the count after a redo")
expect(model.pendingRecipeEdit!.changes.count, 2, "scaled lines in review after a redo")
// a queued edit works on the scaled recipe
await edit([call("replace_step", 1, to: "Warm the oil.")])
expect(service.edits.last!.recipe.ingredients, scaled.ingredients, "the lines sent to the model")
expect(service.edits.last!.recipe.macros!.servings, 4, "the count sent to the model")
model.acceptAllPendingRecipeEditChanges()
expect(saved.last!.ingredients, scaled.ingredients, "the lines after accepting all")
expect(saved.last!.steps[0], "Warm the oil.", "the step after accepting all")

// MARK: - A recipe with no serving count

// a recipe that doesn't say how many it serves counts as four, in the menu and in an edit
var uncounted = base
uncounted.macros = nil
open(RecipeMarkdownRenderer.render(recipe: uncounted, framework: .bowls))
expect(model.recipeServings, 4, "the servings with no count")
await edit([RecipeEditToolCall(name: "scale_servings", arguments: RecipeEditToolArguments(servings: 8))])
precondition(model.errorMessage == nil && !model.showsNoChangesNotice)
model.acceptAllPendingRecipeEditChanges()
expect(saved.last!.ingredients[1], "4 cups rice", "the rice for eight")
expect(model.recipeServings, 8, "the servings after the edit")

// MARK: - Headings

// the headings follow an edit that translates the recipe, and stay through any other change
open()
await edit([
    call("set_title", to: "Bol de pollo"), call("set_summary", to: "Una cena rápida para toda la familia."),
    call("replace_step", 1, to: "Calienta el aceite en una sartén grande."), call("replace_step", 2, to: "Cocina el pollo hasta que esté dorado."),
    call("replace_step", 3, to: "Sirve el pollo sobre el arroz caliente.")
])
precondition(model.recipeMarkdown.contains("## Steps"))
model.acceptAllPendingRecipeEditChanges()
precondition(model.recipeMarkdown.contains("## Ingredientes") && model.recipeMarkdown.contains("## Pasos") && !model.recipeMarkdown.contains("## Steps"), model.recipeMarkdown)
expect(model.currentRecipe!.language, .spanish, "the language of a translated recipe")
expect(model.currentRecipe!.steps.count, base.steps.count, "the steps of a translated recipe")
model.scaleRecipeServings(to: 4)
precondition(model.recipeMarkdown.contains("## Pasos") && model.recipeMarkdown.contains("- 4 cups rice"), model.recipeMarkdown)
model.recipeEditUndoManagerForPreview.undo()
model.recipeEditUndoManagerForPreview.undo()
precondition(model.recipeMarkdown.contains("## Steps") && model.currentRecipe!.language == .english)

// MARK: - Undo for typing

// each typed change is one step back and one step forward, and the saved recipe follows
open()
await settle()
let undo = model.recipeEditUndoManagerForPreview
precondition(!undo.canUndo && !undo.canRedo)
let once = paper.replacingOccurrences(of: "Heat the oil.", with: "Heat the oil well.")
let twiceTyped = once.replacingOccurrences(of: "2 cups rice", with: "3 cups rice")
model.typeRecipeMarkdown(once)
await settle()
model.typeRecipeMarkdown(twiceTyped)
await settle()
// the same text again, as a page reports after a format button changes nothing, adds no step
model.typeRecipeMarkdown(twiceTyped)
await settle()
expect(model.currentRecipe!.ingredients[1], "3 cups rice", "the typed amount")
let revision = model.recipeEditReviewUndoRevision
undo.undo()
precondition(model.recipeMarkdown == once && model.recipeEditReviewUndoRevision == revision + 1)
expect(saved.last!.steps[0], "Heat the oil well.", "the saved step after one undo")
expect(model.currentRecipe!.ingredientEntries, base.ingredientEntries, "the entries after one undo")
undo.undo()
precondition(model.recipeMarkdown == paper && !undo.canUndo && undo.canRedo)
undo.redo()
undo.redo()
precondition(model.recipeMarkdown == twiceTyped && !undo.canRedo)
// typing after an undo drops the steps forward
undo.undo()
model.typeRecipeMarkdown(once.replacingOccurrences(of: "Cook the chicken.", with: "Sear the chicken."))
await settle()
precondition(!undo.canRedo && undo.canUndo)
undo.undo()
precondition(model.recipeMarkdown == once)

// a typed change and a unit switch undo in the order they were made
open()
await settle()
model.typeRecipeMarkdown(once)
await settle()
model.switchRecipeUnits(to: .metric)
await settle()
let converted = model.recipeMarkdown
precondition(converted != once && converted.contains("Heat the oil well."))
undo.undo()
precondition(model.recipeMarkdown == once)
undo.undo()
precondition(model.recipeMarkdown == paper && !undo.canUndo)
undo.redo()
undo.redo()
precondition(model.recipeMarkdown == converted)

// an undo on a page that doesn't read as a recipe still hands its text over for the file
var restored: [String] = []
model.onRecipeTextRestored = { restored.append($0) }
open("Shopping notes", entries: [])
await settle()
precondition(model.currentRecipe == nil)
model.typeRecipeMarkdown("Shopping notes, and limes")
await settle()
let savedCount = saved.count
undo.undo()
precondition(model.recipeMarkdown == "Shopping notes" && restored == ["Shopping notes"] && saved.count == savedCount)
undo.redo()
expect(restored, ["Shopping notes", "Shopping notes, and limes"], "notes handed over")
open()
await settle()

// an accepted edit, a servings change and a unit switch keep the styles on every line whose words stay the same
let styled = paper
    .replacingOccurrences(of: "A quick dinner.", with: "A *quick* dinner.")
    .replacingOccurrences(of: "2 cups rice", with: "2 cups **rice**")
    .replacingOccurrences(of: "Heat the oil.", with: "Heat the **oil**.")
    .replacingOccurrences(of: "Rest the chicken.", with: "~~Rest~~ the chicken.")
open(styled)
await settle()
await edit([call("set_title", to: "Styled Bowl")])
model.acceptAllPendingRecipeEditChanges()
for text in ["A *quick* dinner.", "- 2 cups **rice**", "1. Heat the **oil**.", "~~Rest~~ the chicken.", "Styled Bowl"] {
    precondition(model.recipeMarkdown.contains(text), "\(text) is gone after an edit")
}
precondition(!saved.last!.ingredients.joined().contains("*"), "the recipe took the style marks")
model.scaleRecipeServings(to: 4)
precondition(model.recipeMarkdown.contains("- 4 cups rice") && model.recipeMarkdown.contains("1. Heat the **oil**."))
open(styled)
await settle()
model.switchRecipeUnits(to: .metric)
precondition(model.recipeMarkdown.contains("1. Heat the **oil**.") && !model.recipeMarkdown.contains("2 cups"))

// a page with its ingredients or steps deleted isn't edited, since accepting would bring the old ones back
for lines in ["- 1 lb chicken thighs\n- 2 cups rice\n- 1 tbsp olive oil\n", "1. Heat the oil.\n2. Cook the chicken.\n3. Serve over the rice.\n"] {
    open()
    await settle()
    precondition(paper.contains(lines))
    let emptied = paper.replacingOccurrences(of: lines, with: "")
    model.typeRecipeMarkdown(emptied)
    let sent = service.edits.count
    precondition(!model.submitRecipeEditPrompt("add lime") && service.edits.count == sent && model.errorMessage != nil)
    precondition(model.recipeMarkdown == emptied, "the typed page changed")
}
open()
await settle()

// text from disk is not typing, so it still drops the steps
model.updateRecipeMarkdown(paper)
precondition(!undo.canUndo && !undo.canRedo)

print("Typed ingredients, Accept All after denials, typing around a review and undo for typing pass")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift) Utilities/MarkdownToHTML.swift \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift \
    Services/RecipeMarkdownRenderer.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
