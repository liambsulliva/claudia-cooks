#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
{
    cat Models/IngredientCategory.swift Models/IngredientCatalog.swift
    cat Models/IngredientVariantCatalog.swift Models/IngredientNameKey.swift Models/IngredientIcon.swift
    cat <<'SWIFT'

final class IngredientCatalogStore {
    static let shared = IngredientCatalogStore()
    func optionGroups(for category: IngredientCategory) -> [IngredientOptionGroup] {
        IngredientCatalog.defaultOptionGroups(for: category)
    }
    func variants(for baseOption: String) -> [String]? {
        IngredientVariantCatalog.defaultVariantsByBase[baseOption]
    }
}

let items = IngredientCategory.allCases.flatMap { IngredientCatalog.options(for: $0) }
precondition(items.count == 131 && Set(items).count == 131, "the catalogue changed, so check the icon table")

let onPlaceholder = items.filter { IngredientIcon.name(for: $0) == IngredientIcon.placeholder }
precondition(
    onPlaceholder == ["Tempeh", "Seitan", "Lard", "Shortening", "Mustard", "Miso", "Nutritional Yeast"],
    "items on the placeholder changed: \(onPlaceholder)"
)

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
precondition(IngredientIcon.name(for: "Tempeh · Smoked") == IngredientIcon.placeholder)

let typed = [
    "chicken": "food-chicken-leg", "CARROT": "food-carrot", "  Garlic ": "food-garlic", "tomato": "food-tomato",
    "Egg": "food-big-egg", "jalapenos": "food-chili-pepper", "Jalapeños": "food-chili-pepper",
    "bay leaves": "food-falling-leaf", "radishes": "food-raddish", "sweet potatoes": "food-potato",
    "Chicken Wings": "food-chicken-leg", "ground beef": "food-steak", "red onions": "food-bulb",
    "extra virgin olive oil": "food-olive", "Rice Noodles": "food-noodles", "swiss": "food-cheese-wedge",
    "couscous": "food-grain", "peanut butter": "food-peanut", "butter": "food-butter",
]
for (name, icon) in typed {
    precondition(IngredientIcon.name(for: name) == icon, "\(name) gives \(IngredientIcon.name(for: name))")
}
for name in ["", "   ", "Paneer", "Dragon fruit", "Pepper", "Oil", "Wings", "chicken wing sauce"] {
    precondition(IngredientIcon.name(for: name) == IngredientIcon.placeholder, "\(name) should take the placeholder")
}

let used = Set(items.map { IngredientIcon.name(for: $0) }).union([IngredientIcon.placeholder])
used.sorted().forEach { print("ICON", $0) }
print("Icons for", items.count - onPlaceholder.count, "of", items.count, "items,", used.count, "assets,", variantCases, "variants")
SWIFT
} | swift - > "$out/result"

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
