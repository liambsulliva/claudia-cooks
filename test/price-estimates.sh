#!/bin/sh
# checks what recipes cost, and that the food files download, update and go away without leaving a damaged one behind
# SHOW=1 also prints the cost of each saved reply with the ingredients that have no price
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import CryptoKit
import Foundation
@testable import ClaudiaCore

let priceFile = URL(fileURLWithPath: "../food-data/FoodPrices.json"), nutritionFile = URL(fileURLWithPath: "../food-data/FoodNutrition.json")
let prices = FoodPriceTable(url: priceFile)
let library = IngredientFactsLibrary(sources: [IngredientFactsFile(url: URL(fileURLWithPath: "Resources/IngredientFacts.json"))])
Check.that(!prices.isEmpty && prices.month != nil, "the price file can't be read")

func recipe(_ ingredients: [(String?, String)], servings: Int = 4) -> GeneratedRecipe {
    var recipe = GeneratedRecipe(title: "Test", summary: "", macros: RecipeMacros(servings: servings), ingredients: [], steps: ["Cook."], tips: [])
    recipe.applyStructuredIngredientEntries(ingredients.map { GeneratedIngredient(quantity: $0.0, name: $0.1) })
    return recipe
}
func cost(_ ingredients: [(String?, String)], servings: Int = 4) -> RecipeCost? {
    RecipeCostCalculator.cost(for: recipe(ingredients, servings: servings), library: library, prices: prices)
}
func price(_ name: String) -> FoodPrice.Price { prices.match(for: name)!.food.price! }
func isClose(_ value: Double?, _ expected: Double) -> Bool { value.map { abs($0 - expected) < 0.0001 } ?? false }

// MARK: - One recipe

let chicken = price("chicken breast"), pepper = price("bell pepper")
let pound = cost([("1 lb", "chicken breast")])
Check.that(isClose(pound?.used, chicken.dollars), "a pound of chicken costs \(String(describing: pound?.used))")
Check.that(isClose(pound?.toBuy, chicken.packageDollars), "a pound of chicken is one pack")
Check.that(isClose(pound?.perServing, chicken.dollars / 4), "a serving is a quarter of it")
Check.equal(cost([("4 lb", "chicken breast")])?.foods.first?.packages, 3, "4 lb of chicken in 1.5 lb packs")
Check.equal(cost([("1 lb", "butter")])?.foods.first?.packages, 1, "a pound of butter is one box")
Check.equal(cost([("1", "onion")])?.foods.first?.packages, 1, "one onion is one onion")

Check.equal(cost([("1 (15 oz) can", "black beans")])?.foods.first?.packages, 1, "a 15 oz can is one can")

// the picker's main foods, each with a price of its own kind
for (name, variant, food) in [
    ("red bell pepper", nil, "red pepper"), ("Beef", nil, "beef"), ("Beef", "Chuck", "beef chuck"), ("Beef", "Brisket", "beef brisket"),
    ("Pork", "Loin", "pork loin"), ("Turkey", "Breast", "turkey"), ("Turkey", "Thigh", "turkey thigh"), ("Lamb", "Ground", "ground lamb"),
    ("Salmon", "Smoked", "smoked salmon"), ("Ricotta", nil, "ricotta"), ("Cream Cheese", nil, "cream cheese")
] as [(String, String?, String)] {
    let found = RecipeCostCalculator.food(for: GeneratedIngredient(quantity: "8 oz", name: name, variant: variant), library: library, prices: prices)
    Check.equal(found?.price == nil ? nil : found?.names.first, food, "\(name) \(variant ?? "")")
}
let wild = RecipeCostCalculator.food(for: GeneratedIngredient(quantity: "1 cup", name: "wild rice"), library: library, prices: prices)
Check.that(wild?.price == nil, "wild rice takes white rice's price")

// peeling and trimming only counts for amounts that are already trimmed
Check.that(isClose(cost([("1 lb", "bell pepper")])?.used, pepper.dollars), "a written weight is as bought")
Check.that(isClose(cost([("1 cup", "bell pepper")])?.used, 149 / 0.82 / 453.592 * pepper.dollars), "a cup of pepper leaves out the core")

// one bottle covers two lines of the same food
let twice = cost([("2 tbsp", "soy sauce"), ("1 tbsp", "soy sauce")])
Check.equal(twice?.foods.count, 1, "soy sauce on two lines is one food")
Check.equal(twice?.foods.first?.packages, 1, "and one bottle")

// frying oil counts in full, unlike its calories
Check.that(isClose(cost([("2 cups", "vegetable oil for frying")])?.foods.first?.grams, 436), "frying oil counts in full")

// MARK: - What has no price

let seasoned = cost([("1 lb", "chicken breast"), ("1 tsp", "salt"), (nil, "black pepper"), ("2 cups", "water"), ("1 pinch", "sumac")])
Check.equal(seasoned?.unpriced, 0, "salt, pepper, water and a pinch never count as missing")
Check.equal(seasoned?.hasTotal, true, "and keep the total")
let spiced = cost([("1 lb", "chicken breast"), ("1 tsp", "dragon dust")])
Check.equal(spiced?.unpriced, 1, "a spoon of something unknown is counted")
Check.equal(spiced?.hasTotal, true, "but doesn't hide the total")
Check.equal(cost([("1 lb", "chicken breast"), ("2 cups", "dragon fruit")])?.hasTotal, false, "half the food has no price")
Check.equal(cost([("1 lb", "chicken breast"), ("1 cup", "rice"), ("1", "onion"), ("2 cups", "dragon fruit")])?.hasTotal, true, "three of four have one")
Check.equal(cost([("1 tsp", "salt")]), nil, "salt alone has nothing to show")
Check.equal(RecipeCostCalculator.cost(for: recipe([("1 lb", "chicken breast")]), library: library, prices: FoodPriceTable(foods: []))?.hasTotal, false, "no data")
let avocado = GeneratedIngredient(quantity: "2 tbsp", name: "avocado oil")
Check.equal(RecipeCostCalculator.food(for: avocado, library: library, prices: prices)?.price, nil, "avocado oil takes no other oil's price")

// MARK: - Servings and the page

let words = RecipeGenerationLanguage.english.pageWords
for servings in [2, 4, 8] {
    let scaled = cost([("\(servings) cups", "rice")], servings: servings)
    Check.that(isClose(scaled?.perServing, cost([("4 cups", "rice")])!.perServing), "\(servings) servings change the cost of one")
}
let page = RecipeMarkdownRenderer.render(recipe: recipe([("1 lb", "chicken breast"), ("1 tsp", "dragon dust"), ("2 tsp", "moon dust")]), framework: .bowls)
let id = UUID()
let onPage = RecipeCosts.shared.cost(of: id, markdown: page, framework: .bowls, prices: prices)
Check.that(isClose(onPage?.used, chicken.dollars), "the page costs \(String(describing: onPage?.used))")
let doubled = RecipeCosts.shared.cost(of: id, markdown: page.replacingOccurrences(of: "1 lb", with: "2 lb"), framework: .bowls, prices: prices)
Check.equal(doubled?.foods.first?.packages, 2, "an edited page costs more")
let html = RecipeMarkdownMacroChart.costHTML(onPage, words: words)
for text in ["Estimated cost", ">Used<", ">To buy<", "<b>\(RecipeCost.dollars(chicken.dollars))</b>", "per serving", "2 items not priced"] {
    Check.that(html.contains(text), "\(text) is missing from \(html)")
}
Check.equal(RecipeMarkdownMacroChart.costHTML(cost([("2 cups", "dragon fruit")]), words: words), "", "a recipe with no prices shows nothing")
Check.equal(RecipeCost.dollars(1234.5), "$1,234.50", "dollars")
Check.equal(RecipeGenerationLanguage.german.pageWords.amountPerServing("$2.00"), "$2.00 pro Portion", "German keeps its capital")

// MARK: - Saved replies

let replies = URL(fileURLWithPath: "../test/fixtures/model-output")
let others = ["chinese", "dutch", "french", "german", "italian", "japanese", "korean", "portuguese", "spanish"]
let names = try FileManager.default.contentsOfDirectory(atPath: replies.path).filter { name in
    name.hasSuffix(".txt") && !name.hasPrefix("edit-") && !others.contains { name.hasPrefix($0) }
}
var counted = 0, english = 0
for name in names.sorted() {
    guard let text = try? String(contentsOf: replies.appendingPathComponent(name), encoding: .utf8),
          let reply = RecipeResponseParser.recipe(from: text), reply.hasMinimumRecipeContent,
          let cost = RecipeCostCalculator.cost(for: reply, library: library, prices: prices) else { continue }
    english += 1
    counted += cost.hasTotal ? 1 : 0
    if cost.hasTotal { Check.that((0.05...15).contains(cost.perServing), "\(name) costs \(cost.perServing) a serving") }
    if ProcessInfo.processInfo.environment["SHOW"] != nil {
        let missing = reply.ingredientEntries.filter { RecipeCostCalculator.food(for: $0, library: library, prices: prices)?.price == nil }.map(\.displayLine)
        print(name, cost.hasTotal ? "\(RecipeCost.dollars(cost.used)) / \(RecipeCost.dollars(cost.toBuy))" : "no total", missing)
    }
}
print("prices cover \(counted) of \(english) English replies")
Check.that(counted * 100 >= english * 75, "prices cover \(counted) of \(english) replies")

// MARK: - Downloads

struct Offline: Error {}
final class Server {
    var files: [String: Data] = [:]
    var isOffline = false
    var requests: [String] = []

    func publish(prices: Data, nutrition: Data) {
        func sum(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        files = ["FoodPrices.json": prices, "FoodNutrition.json": nutrition]
        files["food-data.json"] = Data("""
            {"version":1,"files":[{"set":"nutrition","name":"FoodNutrition.json","sha256":"\(sum(nutrition))"},
            {"set":"prices","name":"FoodPrices.json","sha256":"\(sum(prices))"}]}
            """.utf8)
    }

    func fetch(_ url: URL) async throws -> Data {
        requests.append(url.lastPathComponent)
        guard !isOffline, let data = files[url.lastPathComponent] else { throw Offline() }
        return data
    }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("food-data-\(UUID().uuidString)")
let suite = "com.claudia-cooks.test.food-data.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
let server = Server()
let priceData = try Data(contentsOf: priceFile), nutritionData = try Data(contentsOf: nutritionFile)
server.publish(prices: priceData, nutrition: nutritionData)
func makeStore() -> FoodDataStore { FoodDataStore(folder: folder, defaults: defaults, fetch: { try await server.fetch($0) }) }
let store = makeStore()
let priceKey = PriceEstimatesPreferenceStore.userDefaultsKey

Check.that(store.installed.isEmpty && FoodTables.prices.isEmpty, "a new Mac has data")
server.isOffline = true
var isDone = await store.download(.prices)
Check.equal(isDone, false, "an offline download")
if case .failed = store.status(of: .prices) {} else { Check.that(false, "an offline download says nothing") }
Check.that(!defaults.bool(forKey: priceKey), "a failed download turned prices on")

server.isOffline = false
isDone = await store.download(.prices)
Check.equal(isDone, true, "a download")
Check.that(store.has(.prices) && !store.has(.nutrition), "only prices came")
Check.equal(store.priceMonth, prices.month, "the month")
Check.that(!FoodTables.prices.isEmpty, "the prices are in use")
Check.that(defaults.bool(forKey: priceKey), "the first download turns prices on")

defaults.set(false, forKey: priceKey)
server.requests = []
await store.download(.prices)
Check.equal(store.status(of: .prices), .upToDate, "nothing newer")
Check.equal(server.requests, ["food-data.json"], "a check downloads the list alone")

let newer = String(decoding: priceData, as: UTF8.self).replacingOccurrences(of: "\"month\": \"\(prices.month!)\"", with: "\"month\": \"May 2030\"")
server.publish(prices: Data(newer.utf8), nutrition: nutritionData)
await store.download(.prices)
Check.equal(store.priceMonth, "May 2030", "an update")
Check.that(!defaults.bool(forKey: priceKey), "an update turned prices back on")

server.files["FoodPrices.json"] = Data("<html>".utf8)
store.remove(.prices)
Check.that(!store.has(.prices) && FoodTables.prices.isEmpty && store.priceMonth == nil, "removed prices are still in use")
isDone = await store.download(.prices)
Check.equal(isDone, false, "a damaged file")
Check.that(!store.has(.prices) && !FileManager.default.fileExists(atPath: FoodDataSet.prices.url(in: folder).path), "a damaged file was kept")

// MARK: - Coming from a version with the nutrition data inside

await store.downloadForUpgrade(isUpgrade: false, usesNutrition: true)
Check.that(!store.has(.nutrition), "a new Mac downloaded without being asked")
defaults.removeObject(forKey: FoodDataStore.upgradeKey)
await store.downloadForUpgrade(isUpgrade: true, usesNutrition: false)
Check.that(!store.has(.nutrition), "macros are off, but the data came")
defaults.removeObject(forKey: FoodDataStore.upgradeKey)
server.isOffline = true
await store.downloadForUpgrade(isUpgrade: true, usesNutrition: true)
Check.that(!store.has(.nutrition), "data came while offline")
server.isOffline = false
await makeStore().downloadForUpgrade(isUpgrade: false, usesNutrition: true)
let relaunched = makeStore()
Check.that(relaunched.has(.nutrition) && !FoodTables.nutrition.isEmpty, "the next launch tries again and keeps the file")
relaunched.remove(.nutrition)
await relaunched.downloadForUpgrade(isUpgrade: true, usesNutrition: true)
Check.that(!relaunched.has(.nutrition), "removed data came back by itself")

try? FileManager.default.removeItem(at: folder)
defaults.removePersistentDomain(forName: suite)
Check.finish("Price estimates")
SWIFT
{ echo '@testable import ClaudiaCore'; cat "$core_root/claudia-cooks/Services/FoodDataStore.swift"; } > "$out/FoodDataStore.swift"
swiftc $core_flags -I "$core" -L "$core" -lClaudiaCore -Xlinker -rpath -Xlinker "$core" \
    "$core_root"/test/lib/*.swift "$core_root/claudia-cooks/Services/PriceEstimatesPreferenceStore.swift" \
    "$out/FoodDataStore.swift" "$out/main.swift" -o "$out/test"
(cd "$core_root/claudia-cooks" && "$out/test")
