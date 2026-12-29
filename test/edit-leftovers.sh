#!/bin/sh
# checks which lines an edit left behind, and that the follow-up changes those lines only
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

cat > "$out/main.swift" <<'SWIFT'
import Foundation

func recipe(_ text: String) -> GeneratedRecipe { RecipeLineFormatParser.parse(text, isComplete: true).recipe! }
func edited(_ recipe: GeneratedRecipe, _ reply: String) -> RecipeEditPatchResult {
    RecipeEditToolCallApplier.apply(RecipeResponseParser.edits(from: reply, to: recipe), to: recipe)
}
func check(_ before: GeneratedRecipe, _ reply: String, foods: [String] = [], naming: [String] = [], unused: [String] = [], line: UInt = #line) {
    let left = RecipeEditLeftovers(before: before, after: edited(before, reply).recipe)
    func labels(_ lines: [String]?) -> [String] { (lines ?? []).map { String($0.prefix { $0 != ":" }) } }
    precondition((left?.foods ?? []) == foods && labels(left?.naming) == naming && labels(left?.unused) == unused, "line \(line): \(String(describing: left))")
}

let soup = recipe("""
T: Golden Chicken and Egg Noodle Soup
S: A clear soup with tender chicken.
I:
1. 1.5 lb | chicken | thigh
2. 1 | yellow onion | diced
3. 4 cups | chicken broth
4. 8 oz | egg noodles | dry
5. 1 | red bell pepper | diced
6. 1/4 tsp | black pepper
P:
1. Brown the chicken, then sweat the onion and bell pepper.
2. Pour in the chicken broth and simmer until the chicken is tender.
3. Season with black pepper and serve the noodles in bowls.
K:
1. Cook the noodles apart from the soup.
N: 4 servings
""")

// the food is gone from its own line, and others still name it
let tofu = """
set T: Golden Tofu and Egg Noodle Soup
set S: A clear soup with tender tofu.
replace I1: 1.5 lb | tofu | cubed
replace P1: Brown the tofu, then sweat the onion and bell pepper.
replace P2: Pour in the chicken broth and simmer until the tofu is hot.
"""
check(soup, tofu, foods: ["chicken"], naming: ["I3", "P2"])
check(soup, tofu + "\nreplace I3: 4 cups | vegetable broth\nreplace P2: Pour in the vegetable broth and simmer.")
check(soup, "replace I4: 1 cup | rice\nreplace K1: Cook the rice apart from the soup.", foods: ["egg noodles"], naming: ["T", "P3"])
// two peppers, and only one of them left
check(soup, "remove I5\nreplace P1: Brown the chicken, then sweat the onion.")
check(soup, "remove I6\nreplace P3: Serve the noodles in bowls.")
check(soup, "remove I6", foods: ["black pepper"], naming: ["P3"])
// nothing was taken out
check(soup, "set servings: 8")
check(soup, "set T: Friday Soup")
check(soup, "add I6: 1 | carrot | sliced\nreplace P1: Brown the chicken, then sweat the onion, bell pepper and carrot.")
check(soup, "replace I2: 2 | onions | sliced")

// the steps stopped using a food that is still listed
let gratin = recipe("""
T: Potato Gratin
S: A creamy potato bake.
I:
1. 2 lb | potatoes | sliced
2. 1 cup | Swiss cheese | shredded
3. 1/2 cup | Parmesan | grated
4. 2 tbsp | soy sauce
P:
1. Layer the potatoes and bake for 40 minutes.
2. Top with Swiss and Parmesan, then bake until browned.
3. Drizzle with soy sauce.
N: 4 servings
""")
let dairyFree = "replace I2: 1 cup | dairy-free cheese | shredded\nreplace P2: Top with dairy-free cheese, then bake until browned."
check(gratin, dairyFree, unused: ["I3"])
check(gratin, "replace I4: 2 tbsp | tamari\nreplace P3: Drizzle with the tamari sauce.")
check(gratin, "replace I2: 1 cup | vegan Swiss cheese | shredded")

// a new recipe under the same name isn't an edit with leftovers
check(gratin, "replace I1: 1 lb | beef\nreplace I2: 1 | onion\nreplace I3: 1 | carrot\nreplace I4: 1 cup | stock")

// other languages
let paella = recipe("T: Paella\nS: Arroz con pollo.\nI:\n1. 400 g | pollo\n2. 300 g | arroz\nP:\n1. Dora el pollo.\n2. Añade el arroz.\nN: 4 servings")
check(paella, "replace I1: 400 g | gambas\nreplace P1: Dora las gambas.", foods: ["pollo"], naming: ["S"])
let don = recipe("T: 鶏丼\nS: 鶏肉のどんぶり。\nI:\n1. 300 g | 鶏肉\n2. 200 g | ご飯\nP:\n1. 鶏肉を焼く。\n2. ご飯にのせる。\nN: 2 servings")
check(don, "replace I1: 300 g | 豆腐\nreplace P1: 豆腐を焼く。", foods: ["鶏肉"], naming: ["S"])

// the follow-up shows those lines, and only they can change
let patch = edited(soup, tofu)
let left = RecipeEditLeftovers(before: soup, after: patch.recipe)!
let request = left.request(asking: RecipeEditLeftovers.lineReply)
precondition(request.contains("took out chicken,") && request.contains("\nI3: 4 cups | chicken broth\nP2: Pour in the chicken broth") && !request.contains("noodles"), request)
let fixed = patch.fixing(left, with: RecipeResponseParser.edits(from: """
replace I3: 4 cups | vegetable broth
replace P2: Pour in the vegetable broth and simmer until the tofu is hot.
replace P3: Serve.
remove K1
add I3: 1 | leek
set servings: 2
""", to: patch.recipe))
precondition(fixed.recipe.ingredientEntries[2].name == "vegetable broth" && fixed.recipe.steps[1].contains("vegetable broth"))
precondition(fixed.recipe.steps[2] == soup.steps[2] && fixed.recipe.tips == soup.tips && fixed.recipe.ingredientEntries.count == 6 && fixed.recipe.servingCount == 4)
precondition(fixed.changes == patch.changes && fixed.fixes.count == 2)
precondition(RecipeEditLeftovers(before: soup, after: fixed.recipe) == nil)

// both rounds end up as one review, with one change for each line
var review = RecipeEditPendingDiff(recipe: soup)
review.merge(fixed.changes)
review.merge(fixed.fixes)
precondition(review.proposedRecipe.steps == fixed.recipe.steps && review.proposedRecipe.ingredients == fixed.recipe.ingredients, "\(review.proposedRecipe)")
precondition(review.changes.count == 6, "\(review.changes.count)")

// the model can keep them, or say something else
for reply in ["keep", "Keep.", "", "They should all stay."] {
    precondition(patch.fixing(left, with: RecipeResponseParser.edits(from: reply, to: patch.recipe)) == patch, reply)
}

// saved edits, to read what the check would ask
if CommandLine.arguments.count > 1 {
    struct Saved: Decodable { let request: String, before: String, after: String? }
    for path in CommandLine.arguments.dropFirst() {
        for edit in try JSONDecoder().decode([Saved].self, from: Data(contentsOf: URL(fileURLWithPath: path))) {
            guard let after = edit.after, let left = RecipeEditLeftovers(before: recipe(edit.before), after: recipe(after)) else { continue }
            print("ASK", (path as NSString).lastPathComponent, "|", edit.request, "|", left.foods, "|", left.naming, "|", left.unused)
        }
    }
}
print("Leftover checks passed")
SWIFT

cd "$root/claudia-cooks"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift | grep -v 'DiffRenderer\|Document') Utilities/MarkdownToHTML.swift \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    "$out/main.swift" -o "$out/leftovers"
cp Resources/IngredientFacts.json "$out/"
"$out/leftovers" "$@"
