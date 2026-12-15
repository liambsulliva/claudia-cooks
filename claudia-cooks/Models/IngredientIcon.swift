//
//  IngredientIcon.swift
//  claudia-cooks
//

import Foundation

enum IngredientIcon {
    static let placeholder = "food-meal"

    //* returns the FoodIcons asset for a catalogue item, a selected variant or a typed custom item
    static func name(for ingredient: String) -> String {
        iconsByKey[key(ingredient)] ?? iconsByKey[key(baseName(of: ingredient))] ?? placeholder
    }

    // Game Icons names, each asset is the name with a food- prefix
    private static let itemsByIcon: [String: [String]] = [
        "chicken-leg": ["Chicken"],
        "salmon": ["Salmon"],
        "shrimp": ["Shrimp"],
        "steak": ["Beef"],
        "pig": ["Pork"],
        "roast-chicken": ["Turkey"],
        "sheep": ["Lamb"],
        "duck": ["Duck", "Duck Fat"],
        "big-egg": ["Eggs"],
        "cube": ["Tofu"],
        "jelly-beans": ["Beans", "Lentils"],
        "peas": ["Chickpeas"],
        "bowl-of-rice": ["Rice"],
        "noodles": ["Noodles"],
        "noodle-ball": ["Pasta"],
        "sliced-bread": ["Bread"],
        "grain": ["Quinoa", "Couscous"],
        "wheat": ["Farro"],
        "corn": ["Polenta"],
        "tacos": ["Tortilla"],
        "potato": ["Potatoes", "Sweet Potato"],
        "banana": ["Plantain"],
        "root-tip": ["Cassava", "Celery Root", "Ginger", "Galangal", "Turmeric Root"],
        "carrot": ["Carrots", "Parsnips"],
        "three-leaves": ["Spinach", "Kale", "Arugula", "Chard"],
        "cabbage": ["Cabbage", "Lettuce"],
        "broccoli": ["Broccoli"],
        "bell-pepper": ["Bell Pepper"],
        "tomato": ["Tomatoes", "Tomato Juice", "Tomato Paste"],
        "pickle": ["Cucumber", "Zucchini"],
        "aubergine": ["Eggplant"],
        "mushroom": ["Mushrooms", "Mushroom Powder"],
        "beet": ["Beets", "Turnips"],
        "raddish": ["Radish"],
        "cheese-wedge": [
            "Parmesan", "Cheddar", "Swiss", "Pecorino", "Manchego", "Feta",
            "Goat Cheese", "Mozzarella", "Ricotta", "Cream Cheese", "Blue Cheese",
        ],
        "olive": ["Olive Oil"],
        "sesame": ["Sesame Oil", "Tahini"],
        "avocado": ["Avocado Oil"],
        "coconuts": ["Coconut Oil", "Coconut Milk"],
        "jug": ["Vegetable Oil"],
        "grapes": ["Grapeseed Oil"],
        "butter": ["Butter", "Ghee"],
        "bacon": ["Bacon Fat"],
        "garlic": ["Garlic"],
        "bulb": ["Onion", "Shallot"],
        "leek": ["Leeks", "Scallions"],
        "high-grass": ["Lemongrass"],
        "chili-pepper": ["Chiles", "Jalapeño", "Fresno", "Habanero"],
        "powder": ["Cumin", "Paprika", "Turmeric", "Cinnamon", "Coriander", "Nutmeg"],
        "salt-shaker": ["Black Pepper"],
        "herbs-bundle": ["Oregano", "Thyme", "Rosemary", "Dried Basil"],
        "falling-leaf": ["Bay Leaf"],
        "hot-spices": ["Red Pepper Flakes"],
        "square-bottle": [
            "Rice Vinegar", "Apple Cider Vinegar", "Balsamic", "White Wine Vinegar", "Sherry Vinegar",
        ],
        "lemon": ["Lemon"],
        "cut-lemon": ["Lime"],
        "orange": ["Orange"],
        "tangerine": ["Yuzu"],
        "orange-slice": ["Grapefruit"],
        "cooking-pot": ["Chicken Broth", "Vegetable Broth", "Beef Broth", "Dashi", "Stock Concentrate"],
        "wine-glass": ["White Wine", "Red Wine", "Sherry"],
        "sake-bottle": ["Sake", "Mirin"],
        "water-drop": ["Water"],
        "ketchup": ["Hot Sauce", "Soy Sauce", "Worcestershire"],
        "peanut": ["Peanut Butter"],
        "double-fish": ["Fish Sauce", "Anchovy Paste"],
    ]

    private static let iconsByKey: [String: String] = {
        var icons: [String: String] = [:]
        for (icon, items) in itemsByIcon {
            for item in items {
                icons[key(item)] = "food-\(icon)"
            }
        }

        // a typed "Chicken Wings" or "Ground Beef" names a known variant, so it takes its base item's icon
        for (base, variants) in IngredientVariantCatalog.defaultVariantsByBase {
            guard let icon = icons[key(base)] else { continue }
            for variant in variants {
                for name in ["\(base) \(variant)", "\(variant) \(base)"] where icons[key(name)] == nil {
                    icons[key(name)] = icon
                }
            }
        }
        return icons
    }()

    //* strips the variant from "Chicken · Wings" and from the "Chicken (Wings)" label form
    private static func baseName(of ingredient: String) -> String {
        let base = IngredientSelectionLabel.baseOption(from: ingredient)
        guard base.hasSuffix(")"), let open = base.firstIndex(of: "(") else {
            return base
        }
        return String(base[..<open])
    }

    //* lowercases, drops accents and punctuation, and makes each word singular, so "Jalapeños" and "jalapeno" share a key
    private static func key(_ name: String) -> String {
        name.lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map { singular(String($0)) }
            .joined(separator: " ")
    }

    private static func singular(_ word: String) -> String {
        if word == "leaves" {
            return "leaf"
        }
        if word.hasSuffix("ies"), word.count > 4 {
            return word.dropLast(3) + "y"
        }
        if ["oes", "ches", "shes", "sses", "xes"].contains(where: word.hasSuffix) {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), word.count > 3 {
            return String(word.dropLast())
        }
        return word
    }
}
