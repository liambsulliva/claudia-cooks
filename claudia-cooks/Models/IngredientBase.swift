//
//  IngredientBase.swift
//  claudia-cooks
//

import Foundation

//* the plain food behind a written ingredient, so "garlic powder", "minced garlic" and "usturoi" are all Garlic
struct IngredientBase: Equatable {
    let key: String
    let name: String
    //* the written name in English, such as "garlic powder", or the base's own name when nothing sets it apart
    let kind: String
    //* false for a name that no list here knows, which stays as it is written
    let isKnown: Bool

    //* nil for a pan, foil and other things that nobody eats
    static func resolved(_ written: String, in language: RecipeGenerationLanguage = .english) -> IngredientBase? {
        let id = "\(language.rawValue) \(written)"
        if let known = memo[id] { return known }
        let base = found(written, in: language)
        memo[id] = .some(base)
        return base
    }

    private static var memo: [String: IngredientBase?] = [:]

    private static func found(_ written: String, in language: RecipeGenerationLanguage) -> IngredientBase? {
        if language != .english, let english = IngredientTranslations.english(for: written, in: language) {
            return found(english, in: .english)
        }

        let index = IngredientCatalogIndex.current
        let name = written.replacing(boneBroth, with: "broth")
        let words = index.key(for: name).split(separator: " ").map(String.init)
        guard !isCookware(words) else { return nil }

        func base(_ key: String, _ name: String?) -> IngredientBase {
            let name = name ?? spelling(of: key, in: written)
            let isPlain = IngredientNameKey.key(written) == IngredientNameKey.key(name)
            return IngredientBase(key: key, name: name, kind: isPlain ? name : written, isKnown: true)
        }
        if let item = index.itemNames(for: name).first ?? index.itemName(ofType: name) {
            return base(index.key(for: item), item)
        }
        guard let food = food(in: words, index: index) else {
            return IngredientBase(key: words.joined(separator: " "), name: written, kind: written, isKnown: false)
        }
        return base(food.key, food.name)
    }

    private typealias Food = (key: String, name: String?)

    private static func food(in words: [String], index: IngredientCatalogIndex) -> Food? {
        if let whole = known(words, index: index) { return whole }
        let formCount = words.reversed().prefix(while: forms.contains).count
        // "tuna steak" is tuna, while "flank steak" is only a steak
        for dropped in stride(from: min(formCount, words.count - 1), to: 0, by: -1) {
            if let food = lastFood(in: Array(words.dropLast(dropped)), index: index) { return food }
        }
        return lastFood(in: words, index: index)
    }

    //* a name ends in its food, so "whole milk yogurt" is yogurt
    private static func lastFood(in words: [String], index: IngredientCatalogIndex) -> Food? {
        for start in words.indices {
            let food = Array(words[start...])
            guard let known = known(food, index: index) else { continue }
            guard start > 0 else { return known }
            let modifiers = words[..<start].filter { $0 != "dried" }
            let isOther = generic.contains(known.key) || food != ["flour"] && IngredientSense.isDerived(food, with: modifiers)
            return isOther ? nil : known
        }
        return nil
    }

    private static func known(_ words: [String], index: IngredientCatalogIndex) -> Food? {
        let key = words.joined(separator: " ")
        if let base = basesByKind[key] {
            return (base, index.catalogueName(forKey: base) ?? base.prefix(1).uppercased() + base.dropFirst())
        }
        if let item = index.catalogueName(forKey: key) ?? index.itemName(ofType: key) { return (index.key(for: item), item) }
        return vocabulary.contains(key) ? (key, nil) : nil
    }

    //* the base's words as the recipe has them, "olives" in "pitted Kalamata olives"
    private static func spelling(of key: String, in written: String) -> String {
        let wanted = key.split(separator: " ").map(String.init)
        let tokens = written.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let starts = tokens.indices.reversed()
        for start in starts where start + wanted.count <= tokens.count {
            let part = tokens[start..<(start + wanted.count)]
            if part.flatMap(IngredientCatalogIndex.spelledWords) == wanted { return part.joined(separator: " ") }
        }
        return key
    }

    private static func isCookware(_ words: [String]) -> Bool {
        guard let last = words.last else { return false }
        return cookware.contains(last) || cookware.contains(words.suffix(2).joined(separator: " "))
    }

    // MARK: - Words

    private static let boneBroth = #/\bbone broth\b/#.ignoresCase()

    private static let cookware: Set<String> = [
        "pan", "skillet", "saucepan", "dish", "pot", "wok", "foil", "skewer", "toothpick", "twine", "baking sheet", "parchment paper",
        "paper towel", "plastic wrap",
    ]

    //* what can follow a food and leave it that food
    private static let forms = IngredientSense.cuts.union(["powder", "granule", "fondue", "yolk", "white", "stem", "head", "kernel", "patty", "stick", "blend"])

    //* words for a whole shelf of foods, so "hoisin sauce" and "curry powder" aren't kinds of these
    private static let generic: Set<String> = [
        "powder", "spice", "seasoning", "sauce", "paste", "seed", "vegetable", "veggie", "fruit", "herb", "salad", "green", "dressing",
        "extract", "syrup", "soup", "dough", "wrapper", "starch", "preserve", "berry", "pepper", "black pepper",
    ]

    //* names that end in a food or a form and are still foods of their own
    private static let own = [
        "water chestnut", "celery salt", "chile powder", "curry powder", "baking powder", "cocoa powder", "lemon pepper", "bean sprout",
        "lime leaf", "curry leaf", "grape leaf", "cottage cheese", "half and half", "chive", "yogurt",
    ]

    private static let vocabulary: Set<String> = Set(
        (IngredientIcon.itemsByIcon.values.flatMap { $0 } + own).map { IngredientCatalogIndex.spelledWords($0).joined(separator: " ") }
    )

    private static let basesByKind: [String: String] = {
        let kinds = [
            "beef": ["steak", "sirloin", "ribeye", "short rib", "brisket", "chuck", "stew meat"],
            "pork": ["spare rib", "baby back rib", "carnitas"],
            "pasta": [
                "spaghetti", "macaroni", "penne", "fettuccine", "linguine", "rigatoni", "lasagna", "orzo", "fusilli", "farfalle", "bucatini",
                "ziti", "tagliatelle", "pappardelle",
            ],
            "noodle": ["ramen", "udon", "soba", "vermicelli"],
            "rice": ["basmati", "arborio"],
            "bread": ["baguette", "sourdough", "ciabatta", "brioche", "pita", "naan", "flatbread", "toast", "focaccia"],
            "bean": ["cannellini", "black eyed pea"],
            "lettuce": ["romaine", "iceberg"],
            "cheese": [
                "gouda", "gruyere", "brie", "provolone", "monterey jack", "pepper jack", "cotija", "mascarpone", "halloumi", "paneer",
                "queso fresco", "burrata", "fontina", "asiago", "havarti", "camembert",
            ],
            "mushroom": ["shiitake", "porcini", "chanterelle", "enoki", "maitake"],
            "chile": ["serrano", "serrano pepper", "poblano", "poblano pepper", "chipotle", "chipotle pepper", "ancho", "fresno", "thai pepper"],
            "cayenne": ["cayenne pepper"],
            "olive": ["kalamata"],
            "sausage": ["bratwurst", "kielbasa", "andouille", "chorizo"],
            "chocolate": ["chocolate chip"],
            "broth": ["stock", "bouillon", "bouillon cube", "stock cube"],
            "squash": ["yellow squash", "summer squash"],
        ]
        return kinds.reduce(into: [:]) { bases, entry in
            for kind in entry.value { bases[kind] = entry.key }
        }
    }()
}
