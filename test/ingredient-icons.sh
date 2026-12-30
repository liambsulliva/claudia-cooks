#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let items = IngredientCategory.allCases.flatMap { IngredientCatalog.options(for: $0) }
precondition(items.count == 141 && Set(items).count == 141, "the catalogue changed, so check the icon table")

let onPlaceholder = items.filter { IngredientIcon.name(for: $0) == IngredientIcon.placeholder }
precondition(onPlaceholder.isEmpty, "items on the placeholder: \(onPlaceholder)")

var variantCases = 0
for (base, variants) in IngredientVariantCatalog.defaultVariantsByBase {
    let icon = IngredientIcon.name(for: base)
    precondition(icon != IngredientIcon.placeholder, "\(base) has variants and no icon")
    for variant in variants {
        let selection = IngredientSelectionLabel.disambiguated(base: base, variant: variant)
        precondition(IngredientIcon.name(for: selection) == icon, "\(selection) leaves its base icon")
        precondition(IngredientIcon.name(for: "\(base) (\(variant))") == icon, "\(base) (\(variant)) leaves its base icon")
        variantCases += 1
    }
}
precondition(IngredientIcon.name(for: "Chicken · Feet") == "food-chicken-leg", "an added variant leaves its base icon")
precondition(IngredientIcon.name(for: "Tempeh · Smoked") == "food-cube")

let typed = [
    "chicken": "food-chicken-leg", "CARROT": "food-carrot", "  Garlic ": "food-garlic", "tomato": "food-tomato",
    "Egg": "food-big-egg", "jalapenos": "food-chili-pepper", "Jalapeños": "food-chili-pepper",
    "bay leaves": "food-falling-leaf", "radishes": "food-raddish", "sweet potatoes": "food-potato",
    "Chicken Wings": "food-chicken-leg", "ground beef": "food-steak", "red onions": "food-bulb",
    "extra virgin olive oil": "food-olive", "Rice Noodles": "food-noodles", "swiss": "food-cheese-wedge",
    "couscous": "food-grain", "peanut butter": "food-peanut", "butter": "food-butter",
    "Salt": "food-salt-shaker", "kosher salt": "food-salt-shaker", "Oil": "food-jug", "neutral oil for frying": "food-jug",
    "Vinegar": "food-square-bottle", "sliced celery stalks": "food-leek", "peeled celery root": "food-root-tip", "grated fresh ginger": "food-ginger",
    "sliced almonds": "food-almond", "almond milk": "food-milk-carton", "almond flour": "food-flour", "Paneer": "food-cheese-wedge",
    "boneless, skinless chicken thighs": "food-chicken-leg", "peeled and diced carrots": "food-carrot", "onion diced": "food-bulb",
    "chicken wing sauce": "food-ketchup", "low-sodium chicken broth": "food-cooking-pot", "chicken sausage": "food-sausage",
    "Pepper": "food-pestle-mortar", "salt and pepper": "food-salt-shaker", "freshly ground black pepper": "food-pestle-mortar",
    "peppers": "food-bell-pepper", "roasted red peppers": "food-bell-pepper", "red pepper": "food-bell-pepper",
    "red pepper flakes": "food-hot-spices", "chili peppers": "food-chili-pepper", "serrano pepper": "food-chili-pepper",
    "garlic cloves, minced": "food-garlic", "ground cloves": "food-powder", "garlic powder": "food-powder",
    "tuna steak": "food-double-fish", "flank steak": "food-steak", "beef stew meat": "food-steak", "leg of lamb": "food-sheep",
    "lemon juice": "food-lemon", "cream of tartar": "food-powder", "cream of mushroom soup": "food-cooking-pot",
    "half & half": "food-milk-carton", "egg whites": "food-big-egg", "egg noodles": "food-noodles", "cocoa powder": "food-powder-bag",
    "dark chocolate chips": "food-chocolate-bar", "butternut squash": "food-pumpkin", "green beans": "food-peas",
    "frozen blueberries": "food-berries-bowl", "pineapple chunks": "food-pineapple", "hamburger buns": "food-sliced-bread",
    "tuna in olive oil": "food-double-fish", "dragon fruit": "food-fruit-bowl",
]
for (name, icon) in typed {
    precondition(IngredientIcon.name(for: name) == icon, "\(name) gives \(IngredientIcon.name(for: name))")
}
for name in ["", "   ", "house blend", "Wings", "sliced", "boneless", "seeded"] {
    precondition(IngredientIcon.name(for: name) == IngredientIcon.placeholder, "\(name) should take the placeholder")
}

for (icon, foods) in IngredientIcon.itemsByIcon {
    for food in foods {
        precondition(IngredientIcon.name(for: food) == "food-\(icon)", "\(food) is listed under two icons")
        let written = IngredientIcon.name(for: "chopped \(food)")
        precondition(written == "food-\(icon)", "chopped \(food) gives \(written)")
    }
}

let used = Set(IngredientIcon.itemsByIcon.keys.map { "food-\($0)" }).union([IngredientIcon.placeholder])
used.sorted().forEach { print("ICON", $0) }
print("Icons for", items.count - onPlaceholder.count, "of", items.count, "items,", used.count, "assets,", variantCases, "variants")
SWIFT
sources=$(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift)
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $sources Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/RecipeWordDiff.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift Utilities/SwitchPacer.swift Views/MarkdownRecipePreview.swift \
    "$out/main.swift" -o "$out/test"
"$out/test" > "$out/result"

rg '^ICON ' "$out/result" | cut -d' ' -f2 | sort > "$out/used"
ls Assets.xcassets/FoodIcons | rg '\.imageset$' | sed 's/\.imageset$//' | sort > "$out/installed"
if ! diff "$out/used" "$out/installed" > "$out/diff"; then
    echo "the lookup and Assets.xcassets/FoodIcons disagree:" >&2
    cat "$out/diff" >&2
    exit 1
fi
while read -r icon; do
    asset="Assets.xcassets/FoodIcons/$icon.imageset"
    rg -q '^<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 512 512"><path fill="#000000" d="[^"<>]*"/></svg>$' "$asset/$icon.svg" \
        || { echo "$icon.svg is not one black path on a 24 point canvas" >&2; exit 1; }
    rg -q '"template-rendering-intent": "template"' "$asset/Contents.json" \
        && rg -q '"preserves-vector-representation": true' "$asset/Contents.json" \
        || { echo "$icon is not a vector template image" >&2; exit 1; }
done < "$out/used"
rg -v '^ICON ' "$out/result"
