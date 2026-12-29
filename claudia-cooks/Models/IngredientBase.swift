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
        if isCookware(index.key(for: written).split(separator: " ").map(String.init), index: index) { return nil }
        if let base = matched(written, as: written, index: index) { return base }

        // "my leftover fondue from last night" is fondue, and "brocolli" is broccoli
        let plain = loosened(written)
        guard !plain.isEmpty else { return nil }
        if plain != written, let base = matched(plain, as: written, index: index) { return base }
        let spelled = respelled(plain)
        if spelled != plain, let base = matched(spelled, as: written, index: index) { return base }
        if language != .english {
            let words = plain.split(separator: " ").map(String.init)
            for word in words { if let base = matched(word, as: written, index: index) { return base } }
        }

        let key = index.key(for: plain)
        return IngredientBase(key: key, name: part(of: plain, spelling: key) ?? plain, kind: written, isKnown: false)
    }

    //* the base of a name, for the text the recipe has
    private static func matched(_ text: String, as written: String, index: IngredientCatalogIndex) -> IngredientBase? {
        if text.contains(chiliDish) {
            return IngredientBase(key: "chili con carne", name: "Chili", kind: written, isKnown: true)
        }
        let name = text.replacing(boneBroth, with: "broth")
        let words = index.key(for: name).split(separator: " ").map(String.init)

        func base(_ key: String, _ name: String?) -> IngredientBase {
            let name = name ?? part(of: text, spelling: key) ?? key
            let isPlain = IngredientNameKey.key(written) == IngredientNameKey.key(name)
            return IngredientBase(key: key, name: name, kind: isPlain ? name : written, isKnown: true)
        }
        if let item = index.itemNames(for: name).first ?? index.itemName(ofType: name) {
            return base(index.key(for: item), item)
        }
        // "cold brew" is a food, although cold only says how one is kept
        let whole = IngredientCatalogIndex.spelledWords(name).joined(separator: " ")
        if basesByKind[whole] == nil, vocabulary.contains(whole) { return base(whole, nil) }
        return food(in: words, index: index).map { base($0.key, $0.name) }
    }

    // MARK: - Loose wording

    //* the food in a name that also says whose it is, when it was made or what to do with it, empty when it names none
    private static func loosened(_ written: String) -> String {
        let phrase = written.trimmingCharacters(in: CharacterSet(charactersIn: " ?!.\"'"))
            .replacing(request, with: "").replacing(afterthought, with: "").replacing(leftover, with: " ")
            .split(separator: " ").joined(separator: " ").replacing(leadingOf, with: "")
        return RecipeMarkdownIngredientsParser.ingredientNames(inLine: phrase).first ?? ""
    }

    //* each unknown word swapped for the food word it is one slip away from
    private static func respelled(_ name: String) -> String {
        IngredientCatalogIndex.spelledWords(name).map { word in
            guard word.count >= 5, !foodWords.contains(word) else { return word }
            let near = sortedFoodWords.filter { $0.count >= 5 && $0.first == word.first }
            return near.first { withoutDoubles($0) == withoutDoubles(word) }
                ?? near.first { IngredientCatalogIndex.isOneEditApart($0, word) } ?? word
        }
        .joined(separator: " ")
    }

    private static func withoutDoubles(_ word: String) -> String {
        word.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }

    private static let request =
        #/^(?:how|what|which|where|can|could|should|please|help|i|we|use|using|got|have)\b.*?\b(?:use|using|make|cook|do|have|got|need|finish|reheat|eat|save)\b(?:\s+(?:up|with|of|for))*\s+/#.ignoresCase()
    private static let afterthought =
        #/\s+(?:(?:left(?:\s+over)?\s+)?from\s+(?:last|yesterday|the|my|our|a|dinner|lunch|breakfast)\b|that\b|which\b|i\s|we\s|to\s+(?:use|make|finish)\b|before\b|tonight\b|again\b).*$/#.ignoresCase()
    private static let leftover =
        #/\b(?:left[\s-]?overs?|remaining|remains|remnants?|(?:rest|remainder|last|end)\s+of|scraps?|trimmings?|surplus|spare|unused|half[\s-]eaten|day[\s-]old|stale|(?:yesterday|last\s+night|last\s+week)['’]?s|reheated|re[\s-]?heated|microwaved|my|our|your|the|this|these|those|some|favou?rite|home[\s-]?made|store[\s-]?bought|shop[\s-]?bought|pre[\s-]?made|pre[\s-]?cooked|take[\s-]?(?:out|away)|restaurant)\b/#.ignoresCase()
    private static let leadingOf = #/^(?:of|from)\s+/#.ignoresCase()
    //* the stew, which the catalogue's spellings would read as a chile
    private static let chiliDish =
        #/\bchill?i\s+con\s+carne\b|\b(?:left[\s-]?over|turkey|beef|chicken|beans?|vegetarian|vegan|veggie|bowl\s+of|pot\s+of)\s+(?:\w+\s+)?chill?i$|\bchill?i\s+left[\s-]?overs?$/#.ignoresCase()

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
    private static func part(of written: String, spelling key: String) -> String? {
        let wanted = key.split(separator: " ").map(String.init)
        let tokens = written.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let starts = tokens.indices.reversed()
        for start in starts where start + wanted.count <= tokens.count {
            let part = tokens[start..<(start + wanted.count)]
            if part.flatMap(IngredientCatalogIndex.spelledWords) == wanted { return part.joined(separator: " ") }
        }
        return nil
    }

    private static func isCookware(_ words: [String], index: IngredientCatalogIndex) -> Bool {
        guard let last = words.last else { return false }
        // chicken skewers are food, and bamboo skewers aren't
        if last == "skewer", food(in: words, index: index) != nil { return false }
        return cookware.contains(last) || cookware.contains(words.suffix(2).joined(separator: " "))
    }

    // MARK: - Words

    private static let boneBroth = #/\bbone broth\b/#.ignoresCase()

    private static let cookware: Set<String> = [
        "pan", "skillet", "saucepan", "dish", "pot", "wok", "foil", "skewer", "toothpick", "twine", "baking sheet", "parchment paper",
        "paper towel", "plastic wrap",
    ]

    //* what can follow a food and leave it that food
    private static let forms = IngredientSense.cuts.union(["powder", "granule", "fondue", "yolk", "white", "stem", "head", "kernel", "patty", "stick", "blend",
        "bone", "carcass", "rind", "crust", "heel", "stew", "curry", "casserole", "roast", "hash", "skewer", "kebab", "nugget", "tender",
        "meatball", "meatloaf", "burger", "drippings", "dripping"])

    //* words for a whole shelf of foods, so "hoisin sauce" and "curry powder" aren't kinds of these
    private static let generic: Set<String> = [
        "powder", "spice", "seasoning", "sauce", "paste", "seed", "vegetable", "veggie", "fruit", "herb", "salad", "green", "dressing",
        "extract", "syrup", "soup", "dough", "wrapper", "starch", "preserve", "berry", "pepper", "black pepper",
    ]

    //* names that end in a food or a form and are still foods of their own
    private static let own = [
        "water chestnut", "celery salt", "chile powder", "curry powder", "baking powder", "cocoa powder", "lemon pepper", "bean sprout",
        "lime leaf", "curry leaf", "grape leaf", "cottage cheese", "half and half", "chive", "yogurt",
        "cold brew", "cold cut", "ice cream", "pie crust", "rice cake", "bouillon", "pizza", "pizza dough", "burrito", "taco", "enchilada",
        "quesadilla", "sandwich", "dumpling", "sushi", "stir fry", "pancake", "waffle", "cookie", "brownie", "muffin", "cake", "pie",
        "quiche", "gravy", "stuffing", "falafel", "gyro", "shawarma", "paella", "jambalaya", "gumbo", "biryani", "pad thai", "pesto",
    ]

    private static let vocabulary: Set<String> = Set(
        (IngredientIcon.itemsByIcon.values.flatMap { $0 } + own).map { IngredientCatalogIndex.spelledWords($0).joined(separator: " ") }
    )

    private static let foodWords = Set(
        (Array(vocabulary) + basesByKind.keys + forms + IngredientCategory.allCases.flatMap(IngredientCatalog.options))
            .flatMap(IngredientCatalogIndex.spelledWords)
    )
    private static let sortedFoodWords = foodWords.sorted()

    private static let basesByKind: [String: String] = {
        let kinds = [
            "beef": ["steak", "sirloin", "ribeye", "short rib", "brisket", "chuck", "stew meat", "pot roast", "meatloaf", "meatball", "burger", "hamburger", "corned beef", "pastrami"],
            "pork": ["spare rib", "baby back rib", "carnitas"],
            "pasta": [
                "spaghetti", "macaroni", "penne", "fettuccine", "linguine", "rigatoni", "lasagna", "orzo", "fusilli", "farfalle", "bucatini",
                "ziti", "tagliatelle", "pappardelle", "mac and cheese", "macaroni and cheese",
            ],
            "noodle": ["ramen", "udon", "soba", "vermicelli"],
            "rice": ["basmati", "arborio"],
            "bread": ["baguette", "sourdough", "ciabatta", "brioche", "pita", "naan", "flatbread", "toast", "focaccia"],
            "bean": ["cannellini", "black eyed pea"],
            "lettuce": ["romaine", "iceberg"],
            "cheese": [
                "gouda", "gruyere", "brie", "provolone", "monterey jack", "pepper jack", "cotija", "mascarpone", "halloumi", "paneer",
                "queso fresco", "burrata", "fontina", "asiago", "havarti", "camembert", "fondue", "queso", "raclette",
            ],
            "mushroom": ["shiitake", "porcini", "chanterelle", "enoki", "maitake"],
            "chile": ["serrano", "serrano pepper", "poblano", "poblano pepper", "chipotle", "chipotle pepper", "ancho", "fresno", "thai pepper"],
            "cayenne": ["cayenne pepper"],
            "olive": ["kalamata"],
            "sausage": ["bratwurst", "kielbasa", "andouille", "chorizo"],
            "chocolate": ["chocolate chip"],
            "broth": ["stock", "bouillon", "bouillon cube", "stock cube"],
            "squash": ["yellow squash", "summer squash"],
            "potato": ["french fry", "fry", "tater tot", "hash brown"],
            "egg": ["omelet", "omelette", "frittata"],
            "crab": ["crab cake"],
        ]
        return kinds.reduce(into: [:]) { bases, entry in
            for kind in entry.value { bases[kind] = entry.key }
        }
    }()
}
