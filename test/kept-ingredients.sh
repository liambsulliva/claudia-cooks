#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import AppKit
import SwiftUI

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
    var isBusy: Bool { false }
}

final class RecipeGenerationService {
    var usesExplicitGenerateTrigger = true
    var activeModelName = "fake"
    var lastAvailability: Bool? = true
    func prewarmIfNeeded(for framework: RecipeFramework) {}
    static func summarizePreferenceCache(_ text: String) async throws -> String { text }
    func generateRecipe(
        framework: RecipeFramework, selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe { throw CancellationError() }
    func editRecipe(
        _ recipe: GeneratedRecipe, framework: RecipeFramework, editPrompt: String
    ) async throws -> RecipeEditPatchResult { throw CancellationError() }
}

extension View {
    func keepsTextFocus() -> some View { self }
}

let suite = "kept-ingredients-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
func relaunched() -> IngredientCatalogStore { IngredientCatalogStore(defaults: defaults) }

// the kept list: one entry per name, nothing built in, and it outlives the app
var catalog = relaunched()
precondition(catalog.keptItems(for: .protein).isEmpty)
precondition(!catalog.canKeep("  ", in: .protein))
precondition(!catalog.canKeep(" cHicken ", in: .protein) && catalog.canKeep("Chicken", in: .produce))
precondition(!catalog.canKeep("goat   cheese", in: .dairy))
catalog.keep("Goat   Shoulder", in: .protein)
catalog.keep(" goat shoulder", in: .protein)
catalog.keep("Chicken", in: .protein)
catalog.keep("Paneer", in: .dairy)
precondition(catalog.keptItems(for: .protein) == ["Goat Shoulder"])
precondition(!catalog.canKeep("GOAT shoulder ", in: .protein) && catalog.canKeep("Goat Shoulder", in: .carbs))
catalog = relaunched()
precondition(catalog.keptItems(for: .protein) == ["Goat Shoulder"] && catalog.keptItems(for: .dairy) == ["Paneer"])
catalog.removeKept("goat  SHOULDER", in: .protein)
precondition(relaunched().keptItems(for: .protein).isEmpty && relaunched().keptItems(for: .dairy) == ["Paneer"])
precondition(catalog.canKeep("Goat Shoulder", in: .protein))

// limits: picked kept ingredients count toward the category and the dish, never toward the two custom slots
let kept = ["Ramps", "Okra"]
var selections = RecipeSelections()
precondition(selections.selectionCount(for: .produce) == 0)
selections.toggleKeptItem("Ramps", in: .produce)
selections.toggleKeptItem("Okra", in: .produce)
precondition(selections.selectionCount(for: .produce) == 2 && selections.totalSelectionCount == 2)
precondition(!selections.canAddCustomItem(in: .produce) && selections.canAddCustomItem(in: .produce, keeping: kept))
precondition(selections.addCustomItem("Nopales", in: .produce, keeping: kept))
precondition(selections.addCustomItem("Salsify", in: .produce, keeping: kept))
precondition(selections.unkeptCustomItems(for: .produce, keeping: kept) == ["Nopales", "Salsify"])
precondition(selections.isAtCategoryCap(.produce))
let full = selections
selections.toggleKeptItem("Fennel", in: .produce)
precondition(selections == full, "a kept ingredient went past the category limit")
selections.toggleKeptItem("okra", in: .produce)
precondition(selections.customItems(for: .produce) == ["Ramps", "Nopales", "Salsify"])
precondition(!selections.canAddCustomItem(in: .produce, keeping: kept), "a third custom item fits")
precondition(!selections.addCustomItem("Fennel", in: .produce, keeping: kept))
// typing a kept name picks the kept one, even with both custom slots taken
precondition(selections.addCustomItem(" oKRA", in: .produce, keeping: kept))
precondition(selections.customItems(for: .produce).last == "Okra")
precondition(!selections.addCustomItem("ok ra", in: .produce, keeping: kept))
precondition(!selections.addCustomItem("RAMPS", in: .produce, keeping: kept))

// types at the limit: one can go or replace its plain ingredient, and another can't join
var types = RecipeSelections()
types.toggle("Chicken", in: .protein)
types.toggle("Turkey", in: .protein)
precondition(types.isAtCategoryCap(.protein) && types.canToggle(base: "Chicken", variant: "Thigh", in: .protein))
types.toggle(base: "Chicken", variant: "Thigh", in: .protein)
precondition(types.selectionState(for: "Chicken", in: .protein).variants == ["Thigh"])
precondition(types.canToggle(base: "Chicken", variant: "Thigh", in: .protein))
precondition(!types.canToggle(base: "Chicken", variant: "Breast", in: .protein) && !types.canToggle(base: "Beef", variant: "Ground", in: .protein))
let fullTypes = types
types.toggle(base: "Chicken", variant: "Breast", in: .protein)
precondition(types == fullTypes, "a second type went past the category limit")

var dish = RecipeSelections()
for category in IngredientCategory.allCases {
    for option in IngredientCatalog.options(for: category).prefix(category.maxSelectionCount) { dish.toggle(option, in: category) }
}
precondition(dish.isAtTotalCap)
dish.toggle("Garlic", in: .aromatics)
let open = IngredientCategory.allCases.first { dish.canSelectMore(in: $0) }!
dish.toggleKeptItem("Okra", in: open)
precondition(dish.isAtTotalCap && dish.hasCustomItem("okra", in: open))

// a saved recipe's custom items load as written
let stored = StoredRecipeSelections(otherText: ["produce": "ramps,Nopales , Salsify, Fennel"])
precondition(RecipeSelections(stored: stored).customItems(for: .produce) == ["ramps", "Nopales", "Salsify", "Fennel"])
precondition(RecipeSelections(stored: stored).stored == stored)

// a pick the catalogue dropped turns into a custom chip, and a typed item it gained turns into a pick
let older = RecipeSelections(stored: StoredRecipeSelections(
    selectedOptions: ["aromatics": ["Garlic", "Turmeric Root"], "protein": ["Chicken · Thigh"]], otherText: ["spices": "cilantro, Sumac"]
))
precondition(older.selectedOptions == [.aromatics: ["Garlic"], .protein: ["Chicken · Thigh"], .spices: ["Cilantro"]])
precondition(older.otherText == [.aromatics: "Turmeric Root", .spices: "Sumac"])
precondition(RecipeSelections(stored: older.stored) == older)

// the open recipe: unpicking and picking again leaves it as generated, and an unpicked removal touches nothing
func recipe() -> GeneratedRecipe {
    var recipe = GeneratedRecipe(
        title: "Bowl", summary: "A quick dinner.", macros: nil, ingredients: [],
        steps: ["Heat the oil.", "Cook the ramps.", "Serve over the rice."], tips: []
    )
    recipe.applyStructuredIngredientEntries([GeneratedIngredient(quantity: "1 bunch", name: "ramps")])
    return recipe
}
let generated = RecipeSelections(stored: StoredRecipeSelections(otherText: ["produce": "ramps, Nopales"]))
let model = RecipeBuilderViewModel(framework: .bowls, generationService: RecipeGenerationService())
model.loadRecipeState(selections: generated, hadPersistedGeneratedRecipe: true)
model.currentRecipe = recipe()
let paper = model.recipeMarkdown
var saves = 0
model.onSelectionsChanged = { _ in saves += 1 }
model.toggleKeptIngredient("Ramps", in: .produce)
precondition(model.selections.customItems(for: .produce) == ["Nopales"] && model.hasStaleSelections && saves == 1)
model.toggleKeptIngredient("Ramps", in: .produce)
precondition(model.selections == generated && !model.hasStaleSelections && saves == 2, "\(model.selections.otherText)")
model.removeCustomIngredient("Okra", in: .produce)
precondition(saves == 2 && model.selections == generated)
model.removeCustomIngredient("RAMPS", in: .produce)
precondition(saves == 3 && model.selections.customItems(for: .produce) == ["Nopales"])
precondition(model.recipeMarkdown == paper && model.currentRecipe?.ingredientEntries.first?.name == "ramps")
precondition(model.addCustomIngredient("Okra", in: .produce, keeping: kept) && model.rejectedTag == nil)

// a card is told the height its grid of chips takes, at any width, and a picked type keeps its chip on one line
func fittedHeight(_ view: some View, width: Double) -> Double {
    NSHostingController(rootView: view.fixedSize(horizontal: false, vertical: true).environment(catalog)).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
}
func gridChip(_ option: String, types: [String]) -> some View {
    IngredientOptionChip(
        option: option, category: .protein, selectionState: IngredientOptionSelectionState(isBaseSelected: false, variants: types),
        isMenuPresented: .constant(false), onToggle: {}, onToggleVariant: { _ in }
    )
}
let gridOptions = IngredientCatalog.options(for: .protein)
for (option, types) in [("Chicken", []), ("Chicken", ["Thigh"]), ("Chicken", ["Thigh", "Breast"]), ("Pork", ["Belly (incl. Bacon)"])] {
    for width in [96.0, 110, 180] {
        let height = fittedHeight(gridChip(option, types: types), width: width)
        precondition(height == IngredientOptionChip.height, "\(option) with \(types) is \(height) tall at \(width)")
    }
}
if let folder = ProcessInfo.processInfo.environment["KEPT_SNAPSHOTS"] {
    let picked = VStack(spacing: 7) {
        ForEach([("Chicken", ["Thigh"]), ("Red Wine", ["Dry"]), ("Olive Oil", ["Extra Virgin"]), ("Sweet Potato", ["Japanese", "Purple"]), ("Pork", ["Belly (incl. Bacon)"]), ("White Wine", [])], id: \.0) { option, types in
            gridChip(option, types: types).frame(width: 97)
        }
    }
    .padding(10).background(Color.appSurface).environment(catalog)
    let renderer = ImageRenderer(content: picked)
    renderer.scale = 3
    try! NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/types.png"))
}
let gridChips = ForEach(gridOptions, id: \.self) { gridChip($0, types: []) }
for width in stride(from: 90.0, through: 720, by: 15) {
    let known = fittedHeight(ChipGrid(chipCount: gridOptions.count) { gridChips }, width: width)
    let columns = [GridItem(.adaptive(minimum: 96), spacing: 7)]
    let measured = fittedHeight(LazyVGrid(columns: columns, alignment: .leading, spacing: 7) { gridChips }, width: width)
    precondition(abs(known - measured) < 1, "at \(width) the grid is \(measured) tall and its card was told \(known)")
}

// the chips themselves
@Observable final class MenuState { var open: (category: IngredientCategory, option: String)? }
let menu = MenuState()
struct Section: View {
    let model: RecipeBuilderViewModel
    @Bindable var menu: MenuState
    var body: some View {
        IngredientBentoGrid(
            categories: [.protein], selections: model.selections, openVariantMenu: $menu.open,
            onToggle: { model.toggle($0, in: $1) },
            onToggleVariant: { model.toggleVariant($1, for: $0, in: $2) },
            onAddCustomItem: { model.addCustomIngredient($0, in: $1, keeping: catalog.keptItems(for: $1)) },
            onToggleKeptItem: { model.toggleKeptIngredient($0, in: $1) },
            onRemoveCustomItem: { model.removeCustomIngredient($0, in: $1) }
        )
        .padding(12)
        .ingredientVariantMenuHost(
            selectionState: { model.selections.selectionState(for: $0, in: $1) },
            canToggleVariant: { model.selections.canToggle(base: $0, variant: $1, in: $2) },
            onToggleVariant: { model.toggleVariant($1, for: $0, in: $2) },
            onDismiss: { menu.open = nil }
        )
        .environment(catalog)
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let chips = RecipeBuilderViewModel(framework: .bowls, generationService: RecipeGenerationService())
let hosting = NSHostingView(rootView: Section(model: chips, menu: menu))
hosting.appearance = NSAppearance(named: .aqua)
//* a borderless window takes no typing by itself
final class TestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}
let window = TestWindow(
    contentRect: CGRect(x: -3000, y: 0, width: 420, height: 420), styleMask: [.borderless], backing: .buffered, defer: false
)
window.contentView = hosting
window.orderFrontRegardless()
//! SwiftUI fills in its accessibility tree only for an assistive app, and its nodes don't declare NSAccessibilityProtocol
app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))

struct Element {
    let node: NSObject
    private func read(_ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }
    var label: String? { read("accessibilityLabel") as? String }
    var help: String? { read("accessibilityHelp") as? String }
    var isEnabled: Bool {
        typealias Enabled = @convention(c) (NSObject, Selector) -> Bool
        let selector = NSSelectorFromString("isAccessibilityEnabled")
        return unsafeBitCast(node.method(for: selector), to: Enabled.self)(node, selector)
    }
    var isButton: Bool { read("accessibilityRole") as? String == NSAccessibility.Role.button.rawValue }
    var all: [Element] {
        [self] + (read("accessibilityChildren") as? [NSObject] ?? []).flatMap { Element(node: $0).all }
    }
    func press() {
        typealias Press = @convention(c) (NSObject, Selector) -> Bool
        let selector = NSSelectorFromString("accessibilityPerformPress")
        precondition(unsafeBitCast(node.method(for: selector), to: Press.self)(node, selector), "\(label ?? "a button") did not take the press")
    }
}
func button(_ label: String) -> Element? { Element(node: hosting).all.first { $0.isButton && $0.label == label } }
func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what + ", buttons: \(Element(node: hosting).all.filter(\.isButton).compactMap(\.label))")
}
func snapshot(_ name: String) async {
    guard let folder = ProcessInfo.processInfo.environment["KEPT_SNAPSHOTS"] else { return }
    try? await Task.sleep(for: .milliseconds(400))
    let image = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)!
    hosting.cacheDisplay(in: hosting.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
}

await until("the chips appear") { button("Chicken") != nil }
precondition(chips.addCustomIngredient("Goat", in: .protein))
// a custom item saved with a recipe has an X and no checkmark
await until("a saved custom chip has only its X") { button("Remove Goat") != nil && button("Keep Goat") == nil }
precondition(button("Remove Goat")!.help?.isEmpty == false)
await snapshot("1-custom")
button("Remove Goat")!.press()
await until("the X takes it out") { button("Remove Goat") == nil && chips.selections.isEmpty }

// a name typed in the Custom field starts as a kept chip
func type(_ name: String) async {
    await until("the Custom button") { button("Custom") != nil }
    button("Custom")!.press()
    func fields(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
    await until("the Custom field opens") { !fields(hosting).filter(\.isEditable).isEmpty }
    let field = fields(hosting).first(where: \.isEditable)!
    window.makeFirstResponder(field)
    await until("the Custom field takes focus") { field.currentEditor() != nil }
    let editor = field.currentEditor() as! NSTextView
    editor.insertText(name, replacementRange: NSRange(location: 0, length: 0))
    editor.insertNewline(nil)
    await until("the Custom field closes") { fields(hosting).filter(\.isEditable).isEmpty }
}
await type("Goat")
await until("the typed chip has only its X") {
    button("Keep Goat") == nil && button("Remove Goat") == nil && button("Remove Goat for good") != nil && button("Goat") != nil
}
precondition(catalog.keptItems(for: .protein) == ["Goat"] && chips.selections.hasCustomItem("Goat", in: .protein))
precondition(button("Remove Goat for good")!.help?.isEmpty == false && button("Goat")!.help?.isEmpty == false)
await snapshot("2-kept-picked")
button("Goat")!.press()
await until("a click unpicks it") { !chips.selections.hasCustomItem("Goat", in: .protein) }
precondition(button("Goat") != nil && chips.selections.isEmpty)
await snapshot("3-kept-unpicked")
button("Goat")!.press()
await until("a second click picks it") { chips.selections.hasCustomItem("Goat", in: .protein) }

// another recipe shows it unpicked, and its X works while the category is full
chips.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: false)
chips.toggle("Chicken", in: .protein)
chips.toggle("Beef", in: .protein)
await until("the next recipe has the chip") { button("Goat").map { $0.help?.contains("Click to add") != true } == true }
await snapshot("4-kept-at-the-limit")
button("Remove Goat for good")!.press()
await until("the chip goes") { button("Goat") == nil }
precondition(relaunched().keptItems(for: .protein).isEmpty && chips.selections.selectionCount(for: .protein) == 2)

// a long name with a comma is cut the same way in the list and on the chip
chips.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: false)
await type("Smoked rabbit, slow braised overnight with prunes")
let long = chips.selections.customItems(for: .protein)
precondition(long.count == 1 && catalog.keptItems(for: .protein).count == 1)
precondition(RecipeSelections.customItemKey(long[0]) == RecipeSelections.customItemKey(catalog.keptItems(for: .protein)[0]), "\(long)")
catalog.removeKept(long[0], in: .protein)

// a built-in name typed as a custom item has no checkmark
chips.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: false)
precondition(chips.addCustomIngredient("tofu", in: .protein))
await until("the typed tofu shows") { button("Remove tofu") != nil }
precondition(button("Keep tofu") == nil)

// the menu of a full category takes only the types that can still change
chips.loadRecipeState(selections: fullTypes, hadPersistedGeneratedRecipe: false)
menu.open = (.protein, "Chicken")
await until("the menu opens") { button("Thigh") != nil && button("Breast") != nil }
precondition(button("Thigh")!.isEnabled && !button("Breast")!.isEnabled, "a type that can't be picked is on")
await snapshot("5-types-at-the-limit")
chips.toggle("Turkey", in: .protein)
await until("room for another type turns it on") { button("Breast")?.isEnabled == true }
button("Breast")!.press()
await until("the second type is picked") { chips.selections.selectionState(for: "Chicken", in: .protein).variants == ["Breast", "Thigh"] }

// a chip that looks the same in the next recipe picks into that recipe, and not into the one it was drawn for
chips.loadRecipeState(selections: RecipeSelections(), hadPersistedGeneratedRecipe: false)
let next = RecipeBuilderViewModel(framework: .bowls, generationService: RecipeGenerationService())
await until("the first recipe has nothing picked") { button("Chicken") != nil && button("Remove tofu") == nil }
hosting.rootView = Section(model: next, menu: menu)
try? await Task.sleep(for: .milliseconds(100))
button("Chicken")!.press()
await until("the pick lands in the open recipe") { next.selections.selectionState(for: "Chicken", in: .protein).isBaseSelected }
precondition(chips.selections.isEmpty, "the pick landed in the recipe that was open before")
button("Chicken")!.press()
await until("a second click takes it out") { next.selections.isEmpty }

defaults.removePersistentDomain(forName: suite)
print("Kept ingredients survive a relaunch, follow the limits, match loosely and pick, unpick and remove from their chips")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Utilities/ThemeStore.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Services/IngredientGraphBuilder.swift \
    Services/RecipeGenerationLanguagePreferenceStore.swift Services/RecipePreferenceCache.swift Services/RecipeLibraryDirectoryWatcher.swift Services/RecipeLibraryStore.swift \
    Utilities/RecipeLibraryFileNaming.swift Services/MacroCalculationsPreferenceStore.swift ViewModels/RecipeBuilderViewModel.swift \
    Views/IngredientBentoGrid.swift Views/FrameworkBuildScreenLayout.swift Views/IngredientCategorySection.swift Views/IngredientOptionChip.swift \
    Views/IngredientVariantMenu*.swift Views/IngredientIconView.swift Views/IngredientCategory+Style.swift \
    Views/SolarIcon.swift Views/ClickablePointer.swift "$out/main.swift" -o "$out/test"
"$out/test"
