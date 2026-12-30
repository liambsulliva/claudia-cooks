#!/bin/sh
# checks what the calculator makes of real ingredient lines, and how saved recipes without nutrition get theirs
# SHOW=1 also prints the calculator's numbers beside the model's for each saved reply
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
{
    echo "import Foundation"
    sed -n '/^struct PaperSheet:/,/^}/p' Views/StackedPaperPreview.swift
} > "$out/extracted.swift"
cat > "$out/main.swift" <<'SWIFT'
import Foundation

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
actor InferenceActivityTracker {
    static let shared = InferenceActivityTracker()
    var isBusy = false
}
final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections, onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { throw CancellationError() }
    func editRecipe(_ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String) async throws -> RecipeEditPatchResult { throw CancellationError() }
    static func summarizePreferenceCache(_ text: String) async throws -> String { "" }
}

let foods = FoodNutritionTable(url: URL(fileURLWithPath: "Resources/FoodNutrition.json"))
let library = IngredientFactsLibrary(sources: [IngredientFactsFile(url: URL(fileURLWithPath: "Resources/IngredientFacts.json"))])
var failures = 0
func check(_ isTrue: Bool, _ what: String) {
    if !isTrue { failures += 1; print("FAIL \(what)") }
}

// MARK: - One ingredient at a time

func calories(_ quantity: String?, _ name: String, _ variant: String? = nil) -> Int? {
    var recipe = GeneratedRecipe(title: "One", summary: "", ingredients: [], steps: ["Cook."], tips: [])
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: quantity, name: name, variant: variant)])
    return RecipeMacroCalculator.calculate(for: recipe, servings: 1, library: library, foods: foods)?.calories
}
let expected: [(String, String, String?, ClosedRange<Int>)] = [
    ("1 cup", "cooked rice", nil, 195...215), ("1 cup", "rice, cooked", nil, 195...215), ("1 cup", "leftover jasmine rice", nil, 195...215),
    ("1 cup", "white rice", nil, 660...690), ("1 cup", "black beans", nil, 215...240), ("1 (15 oz) can", "black beans", nil, 370...400),
    ("1 can", "chickpeas", "drained", 350...400), ("1 cup", "dried black beans", nil, 640...680), ("1 lb", "ground beef", nil, 1130...1170),
    ("1 lb", "lean ground beef", nil, 780...820), ("1 lb", "beef", "ground", 1130...1170), ("1 lb", "chicken", "thigh", 530...560),
    ("1 lb", "boneless, skinless chicken thighs", nil, 530...560), ("1 lb", "chicken breast", nil, 530...560),
    ("3 cloves", "garlic", "minced", 12...15), ("3", "garlic cloves", nil, 12...15), ("1", "onion", "diced", 40...50), ("2 large", "eggs", nil, 140...146),
    ("4", "pork chops", nil, 1150...1300), ("1 head", "broccoli", nil, 90...110), ("1", "bell pepper", "sliced", 28...34), ("8", "corn tortillas", nil, 400...430),
    ("4", "tortillas", "flour or corn", 200...600), ("1/4 cup", "sliced almonds", nil, 125...140), ("1/2 cup", "Parmesan", "grated", 200...215),
    ("2 tbsp", "rice vinegar", nil, 4...8), ("1 tsp", "cumin", nil, 6...9), ("2 tbsp", "oil", nil, 235...245), ("4 cups", "chicken broth", nil, 50...70),
    ("1 cup", "red wine", nil, 190...205), ("2 cups", "oil", "for frying", 350...400), ("2 tbsp", "oil", "for frying", 235...245),
    ("4 oz", "goat cheese", nil, 290...305), ("8 oz", "egg noodles", nil, 860...880), ("1 lb", "shrimp", "peeled", 380...395), ("1", "avocado", nil, 235...245),
    ("2 tbsp", "peanut butter", nil, 185...200), ("1", "lemon", "juiced", 14...20), ("1 stick", "butter", nil, 800...815), ("1 cup", "coconut milk", nil, 440...450),
    ("400 g", "chickpeas", "drained and patted dry", 600...680), ("400 g", "chickpeas, rinsed and dried", nil, 600...680), ("400 g", "dried chickpeas", nil, 1500...1530),
    ("1/2 can", "spam", "diced", 530...540), ("1 lb", "beef short ribs, bone-in", nil, 1080...1100), ("1 lb", "lamb shoulder, cut into chunks", nil, 1100...1115), ("3", "celery ribs", nil, 15...20),
    ("1 (28 oz) can", "crushed tomatoes", nil, 250...260), ("2 slices", "bacon", nil, 215...225), ("1 cup", "flour", nil, 450...460)
]
for (quantity, name, variant, range) in expected {
    let found = calories(quantity, name, variant)
    check(found.map(range.contains) ?? false, "\(quantity) \(name) \(variant ?? ""): \(found.map(String.init) ?? "none"), wanted \(range)")
}
// another food's name inside a name counts for nothing
for (quantity, name) in [("2 cups", "oat milk"), ("1 cup", "chicken gravy"), ("1 cup", "vanilla ice cream"), ("1 cup", "dragon fruit"), ("2 packages", "chicken")] {
    check(calories(quantity, name) == nil, "\(quantity) \(name) counted as \(calories(quantity, name) ?? 0)")
}

// the recipe whose chart went missing
var bowl = GeneratedRecipe(title: "Chicken Rice Bowl", summary: "Quick.", ingredients: [], steps: ["Cook."], tips: [])
bowl.applyStructuredIngredientEntries([
    ("1 cup", "white rice"), ("1 lb", "chicken breast"), ("2 cups", "broccoli florets"), ("1 cup", "shredded carrots"), ("1/4 cup", "sliced almonds"),
    ("2 tbsp", "rice vinegar"), ("6 tbsp", "vegetable oil"), ("1 tsp", "salt"), ("1/2 tsp", "black pepper")
].map { GeneratedIngredient(quantity: $0.0, name: $0.1) })
let bowlMacros = RecipeMacroCalculator.calculate(for: bowl, servings: 4, library: library, foods: foods)
check(bowlMacros?.calories.map { (530...570).contains($0) } ?? false, "the bowl gives \(String(describing: bowlMacros))")

// MARK: - Saved replies

let shows = ProcessInfo.processInfo.environment["SHOW"] != nil
let replies = URL(fileURLWithPath: "../test/fixtures/model-output")
let names = try FileManager.default.contentsOfDirectory(atPath: replies.path).filter { $0.hasSuffix(".txt") && !$0.hasPrefix("edit-") }.sorted()
var counted = 0, english = 0
for name in names {
    guard let text = try? String(contentsOf: replies.appendingPathComponent(name), encoding: .utf8),
          let recipe = RecipeResponseParser.recipe(from: text), recipe.hasMinimumRecipeContent else { continue }
    let isEnglish = !["chinese", "dutch", "french", "german", "italian", "japanese", "korean", "portuguese", "spanish"].contains { name.hasPrefix($0) }
    let macros = RecipeMacroCalculator.calculate(for: recipe, servings: recipe.servingCount, library: library, foods: foods)
    if isEnglish { english += 1; counted += macros == nil ? 0 : 1 }
    if shows { print(name, "calculator", macros.map { "\($0.calories!) \($0.proteinGrams!) \($0.carbsGrams!) \($0.fatGrams!)" } ?? "none", "| model", recipe.macros.map { "\($0.calories ?? 0) \($0.proteinGrams ?? 0) \($0.carbsGrams ?? 0) \($0.fatGrams ?? 0)" } ?? "none") }
    if let macros { check((80...1800).contains(macros.calories!), "\(name) has \(macros.calories!) kcal a serving") }
}
print("calculator covers \(counted) of \(english) English replies")
check(counted * 100 >= english * 75, "the calculator covers too few replies")

// MARK: - Adding nutrition to a page

let numbers = RecipeMacros(servings: 2, calories: 510, proteinGrams: 30, carbsGrams: 44, fatGrams: 20)
for language in RecipeGenerationLanguage.allCases {
    for macros in [nil, RecipeMacros(servings: 2)] {
        let recipe = GeneratedRecipe(
            title: "Soup", summary: "Warm.", macros: macros, ingredients: ["2 cups stock"], steps: ["Simmer."], tips: ["Rest it."], language: language
        )
        let page = RecipeMarkdownRenderer.render(recipe: recipe, framework: .soups)
        let filled = RecipeMarkdownNutrition.adding(numbers, to: page)
        var wanted = recipe
        wanted.macros = numbers
        check(RecipeMarkdownRecipeParser.parse(filled, framework: .soups) == wanted, "\(language) page reads back as\n\(filled)")
        check(filled == RecipeMarkdownRenderer.render(recipe: wanted, framework: .soups), "\(language) page differs from a new one:\n\(filled)")
    }
}
// lines typed by hand stay as they are
let typed = "# Soup\n\nMy *own* note.\n\n## Ingredients\n\n* 2 cups stock\n\n## Steps\n\n1) Simmer.\n\n## Nutrition\n\n- Serves 2\n\n## Notes\n\nKeep warm."
let typedFilled = RecipeMarkdownNutrition.adding(numbers, to: typed)
check(typedFilled.components(separatedBy: "\n").filter { !$0.contains("kcal") && !$0.contains(" g") } == typed.components(separatedBy: "\n"), typedFilled)

// MARK: - The request

let request = RecipeNutritionRequest(recipe: bowl)
for reply in [
    "N: 4 servings, 510 kcal, 30 P, 44 C, 20 F", "4 servings, 510 kcal, 30 g protein, 44 g carbs, 20 g fat", "Calories: 510\nProtein: 30 g\nCarbs: 44 g\nFat: 20 g",
    #"{"servings": 2, "calories": 510, "protein_g": 30, "carbs_g": 44, "fat_g": 20}"#
] {
    check(request.macros(from: reply) == RecipeMacros(servings: 4, calories: 510, proteinGrams: 30, carbsGrams: 44, fatGrams: 20), "reply \(reply) gives \(String(describing: request.macros(from: reply)))")
}
for reply in ["", "N: 4 servings", "I can't estimate that.", "N: 4 servings, 510 kcal", "N: 4 servings, 0 kcal, 0 P, 0 C, 0 F"] {
    check(request.macros(from: reply) == nil, "reply \(reply) was used")
}

// MARK: - Saved recipes

final class StubModel {
    var isReady = true
    var prompts: [String] = []
    var replies: [String] = []
    var backend: IngredientContextBackend {
        IngredientContextBackend(isReady: { self.isReady }, write: { request, _ in
            self.prompts.append(request.userPrompt)
            return self.replies.isEmpty ? "" : self.replies.removeFirst()
        })
    }
}
func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    check(condition(), what)
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nutrition-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: folder) }
let store = RecipeLibraryStore(libraryURL: folder)
func save(_ title: String, _ ingredients: [String], macros: RecipeMacros? = RecipeMacros(servings: 2)) -> UUID {
    let id = UUID()
    let recipe = GeneratedRecipe(title: title, summary: "Old.", macros: macros, ingredients: ingredients, steps: ["Cook it."], tips: [])
    store.upsert(sessionID: id, title: title, framework: .bowls, recipeMarkdown: RecipeMarkdownRenderer.render(recipe: recipe, framework: .bowls), selections: RecipeSelections())
    return id
}
func page(_ id: UUID) -> String { store.recipe(for: id).flatMap { store.recipeMarkdown(for: $0) } ?? "" }
func macros(_ id: UUID) -> RecipeMacros? { RecipeMarkdownRecipeParser.parse(page(id), framework: .bowls)?.macros }

let unknown = ["200 g dragon fruit", "300 g jackfruit curry", "2 cups moon gravy"]
let open = save("Open", unknown)
let other = save("Other", unknown)
let done = save("Done", unknown, macros: numbers)
let busy = save("Busy", unknown)
let donePage = page(done), otherDate = store.recipe(for: other)!.updatedAt

let model = StubModel()
let queue = IngredientContextStore(archive: IngredientContextArchive(directory: folder.appendingPathComponent("texts")), backend: model.backend, idleGraceDelay: .milliseconds(20))
queue.settleDelay = .milliseconds(10)
queue.resumeDelay = .milliseconds(10)
let session = RecipeSessionController(recipeID: open, framework: .bowls, libraryStore: store, generationService: RecipeGenerationService())
let filler = RecipeNutritionFiller(libraryStore: store, queue: queue) { page, original, id in
    session.addNutrition(page: page, replacing: original, for: id)
}
func fill() async { await filler.fill(openRecipeID: open) { $0 == busy } }

// no model yet, so nothing changes and the work can be asked for again
model.isReady = false
await fill()
try? await Task.sleep(for: .milliseconds(100))
check(model.prompts.isEmpty && macros(open)?.hasNutrition == false, "wrote without a model")

model.isReady = true
model.replies = ["N: 2 servings, 510 kcal, 30 P, 44 C, 20 F", "sorry", "N: 2 servings, 420 kcal, 20 P, 40 C, 18 F"]
await fill()
await until("the open recipe") { macros(open) == numbers }
check(session.activeBuilder.recipeMarkdown == page(open), "the paper misses the numbers")
check(model.prompts.first?.hasPrefix("Recipe: Open\nServings: 2\n") == true, "asked \(model.prompts)")
await until("a useless reply") { model.prompts.count == 2 }
check(macros(other)?.hasNutrition == false, "used a useless reply")
try? await Task.sleep(for: .milliseconds(50))
await fill()
await until("the second try") { macros(other)?.calories == 420 }
check(store.recipe(for: other)?.updatedAt == otherDate, "the fill-in moved the recipe's date")
check(page(done) == donePage && macros(busy)?.hasNutrition == false, "changed a recipe it should leave alone")
await fill()
try? await Task.sleep(for: .milliseconds(60))
check(model.prompts.count == 3, "asked again for a page it had filled")

// a reply for text that has changed since is dropped
check(!session.addNutrition(page: "# Late", replacing: "# Older text", for: open), "a late reply replaced newer text")
session.updateMarkdown(page(open).replacingOccurrences(of: "Cook it.", with: "Cook it well."), for: open)
store.flushPendingMarkdownSave()
check(page(open).contains("Cook it well.") && macros(open) == numbers, "typing lost the numbers")

// the file holds it too, under the same name
let reopened = RecipeLibraryStore(libraryURL: folder)
check(reopened.recipe(for: other).flatMap { reopened.recipeMarkdown(for: $0) } == page(other), "the file misses the numbers")

func propose(_ builder: RecipeBuilderViewModel, _ calls: [RecipeEditToolCall]) {
    let recipe = builder.currentRecipe!
    var review = RecipeEditPendingDiff(recipe: recipe)
    review.merge(RecipeEditToolCallApplier.apply(calls, to: recipe).changes)
    builder.pendingRecipeEdit = review
}
let eggs = RecipeEditToolCall(name: "replace_ingredient", arguments: RecipeEditToolArguments(index: 1, to: "2 large eggs"))
let rename = RecipeEditToolCall(name: "set_title", arguments: RecipeEditToolArguments(to: "Eggs"))
let explicit = RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(macros: RecipeMacros(calories: 312)))
let count = RecipeEditToolCall(name: "set_macros", arguments: RecipeEditToolArguments(macros: RecipeMacros(servings: 4)))
let id = save("Breakfast", ["1 cup white rice"], macros: numbers)
session.open(id)
let builder = session.activeBuilder
propose(builder, [eggs, rename])
builder.acceptPendingRecipeEditChange(builder.pendingRecipeEdit!.changes.first { $0.section == .ingredients }!.id)
let calculated = macros(id)
check((70...74).contains(calculated?.calories ?? 0), "calories after accepting the eggs: \(String(describing: calculated))")
builder.acceptAllPendingRecipeEditChanges()
check(macros(id) == calculated, "the title brought the old numbers back")
propose(builder, [count])
builder.acceptAllPendingRecipeEditChanges()
check((35...37).contains(macros(id)?.calories ?? 0), "changing only the serving count")
let rice = RecipeEditToolCall(name: "replace_ingredient", arguments: RecipeEditToolArguments(index: 1, to: "1 cup white rice"))
propose(builder, [rice, explicit])
builder.acceptPendingRecipeEditChange(builder.pendingRecipeEdit!.macros.id)
builder.acceptAllPendingRecipeEditChanges()
check(macros(id)?.calories == 312, "an ingredient replaced the accepted nutrition")

let key = MacroCalculationsPreferenceStore.userDefaultsKey
let previous = UserDefaults.standard.object(forKey: key)
MacroCalculationsPreferenceStore.isEnabled = false
propose(builder, [eggs])
builder.acceptAllPendingRecipeEditChanges()
check(macros(id)?.calories == 312, "the macro button was off")
UserDefaults.standard.set(previous, forKey: key)

session.updateMarkdown(page(id).replacingOccurrences(of: "312", with: "291"), for: id)
store.flushPendingMarkdownSave()
propose(builder, [rice])
builder.acceptAllPendingRecipeEditChanges()
check(macros(id)?.calories == 291, "the edit replaced a typed value")
UserDefaults.standard.removeObject(forKey: "typedNutrition." + id.uuidString)

session.open(done)
let edited = session.activeBuilder
let fruit = RecipeEditToolCall(name: "replace_ingredient", arguments: RecipeEditToolArguments(index: 1, to: "1 cup dragon fruit"))
propose(edited, [fruit])
edited.acceptAllPendingRecipeEditChanges()
check(macros(done)?.hasNutrition == false && macros(done)?.servings == 2, "the old nutrition stayed on the page")
model.replies = ["N: 2 servings, 270 kcal, 12 P, 36 C, 9 F"]
await fill()
await until("the edited recipe") { macros(done)?.calories == 270 }
edited.recipeEditUndoManagerForPreview.undo()
check(macros(done) == numbers && edited.currentRecipe?.macros == numbers, "undo lost the old numbers")

queue.userWorkDidBegin()
let waitingID = save("Waiting", unknown)
session.open(waitingID)
await filler.fill(openRecipeID: waitingID) { $0 == busy || session.isBusy($0) }
propose(session.activeBuilder, [fruit])
session.activeBuilder.acceptAllPendingRecipeEditChanges()
await filler.fill(openRecipeID: waitingID) { $0 == busy || session.isBusy($0) }
model.replies = ["N: 2 servings, 350 kcal, 14 P, 44 C, 13 F"]
queue.userWorkDidEnd()
await until("a change while the model was busy") { macros(waitingID)?.calories == 350 }
check(model.prompts.last?.contains("1 cup dragon fruit") == true, "the model read the old ingredients")

guard failures == 0 else { print("\(failures) failed"); exit(1) }
print("Food weights, saved replies, added nutrition and the idle request pass")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/")
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeLibraryFileNaming.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Services/IngredientContextArchive.swift Services/IngredientContextStore.swift Services/RecipeNutritionFiller.swift \
    Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift Utilities/SwitchPacer.swift ViewModels/RecipeSessionController.swift \
    "$out/extracted.swift" "$out/main.swift" -o "$out/test"
cp Resources/FoodNutrition.json Resources/IngredientFacts.json "$out/"
"$out/test"
