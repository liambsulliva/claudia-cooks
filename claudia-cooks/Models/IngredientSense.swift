//
//  IngredientSense.swift
//  claudia-cooks
//

import Foundation

//* tells apart foods that share a word, from the amount and the notes beside the name
enum IngredientSense {
    //* "bell pepper" for the pepper in "1 pepper, sliced", and "flour" for the flower in "2 cups flower", else the name as it is
    static func resolved(_ name: String, amount: String, notes: String = "") -> String {
        let words = IngredientNameKey.words(name)
        guard let last = words.last else { return name }
        if last == "pepper" { return pepper(name, words: words, amount: amount, notes: notes) }
        return misheard(name, words: words, amount: amount) ?? name
    }

    // MARK: - Pepper

    private static let vegetableCues = wordSet("""
        sliced diced cored seeded deseeded chopped julienned roasted stuffed halved quartered strip strips ring rings grilled charred peeled deribbed
        """)
    private static let spiceCues = wordSet("ground cracked crushed freshly taste needed powder flake flakes corn corns peppercorn grind grinds twist twists mill")
    private static let pinches = wordSet("pinch pinches dash dashes grind grinds twist twists crack cracks touch sprinkle sprinkling bit few shake shakes")
    private static let colours = wordSet("red green yellow orange")

    private static func pepper(_ name: String, words: [String], amount: String, notes: String) -> String {
        let modifiers = words.dropLast().filter { !vegetableCues.contains($0) && !sizes.contains($0) }
        let isBare = modifiers.allSatisfy { spiceCues.contains($0) }
        let isRed = modifiers == ["red"]
        guard isBare || isRed || modifiers.count == 1 && colours.contains(modifiers[0]) else { return name }

        let around = rawWords("\(amount) \(name) \(notes)")
        let isPlural = name.lowercased().hasSuffix("s")
        if !around.isDisjoint(with: spiceCues) { return name }
        switch serving(of: amount) {
        case .pinch: return isRed ? "red pepper flakes" : isPlural ? name : "black pepper"
        case .whole: break
        case .none where around.isDisjoint(with: vegetableCues): return name
        case .none: break
        }
        return (modifiers.first.map { "\($0) " } ?? "") + (isPlural ? "bell peppers" : "bell pepper")
    }

    private enum Serving { case none, pinch, whole }

    //* whether an amount is the size of a seasoning or of a vegetable
    private static func serving(of amount: String) -> Serving {
        if let measured = RecipeAmount.measured(amount) {
            return measured.value >= (measured.isWeight ? 50 : 100) ? .whole : .pinch
        }
        let words = rawWords(amount)
        if !words.isDisjoint(with: pinches) { return .pinch }
        let hasCount = RecipeAmount.leading(RecipeAmount.afterLead(amount[...])) != nil || !words.isDisjoint(with: ["a", "an", "handful"])
        return hasCount ? .whole : .none
    }

    // MARK: - Words that sound alike

    private struct Homophone {
        var food: String
        //* the words that may come before it, beyond sizes and preparations
        var modifiers: Set<String> = []
        //* a word that is common on its own needs a spoon or a cup before it
        var needsUnit = false
    }

    private static let homophones: [String: Homophone] = [
        "flower": Homophone(
            food: "flour", modifiers: wordSet("all purpose plain bread cake pastry self rising raising wheat whole white almond rice corn rye"), needsUnit: true
        ),
        "time": Homophone(food: "thyme", modifiers: wordSet("lemon dried"), needsUnit: true),
        "leak": Homophone(food: "leek"),
        "stake": Homophone(food: "steak", modifiers: wordSet("beef flank skirt sirloin ribeye rib eye strip tuna salmon flat iron hanger")),
        "current": Homophone(food: "currant", modifiers: wordSet("dried black red"), needsUnit: true),
        "muscle": Homophone(food: "mussel", modifiers: wordSet("live")),
        "been": Homophone(food: "bean", modifiers: wordSet("black kidney pinto green white navy refried cannellini garbanzo red")),
        "pair": Homophone(food: "pear", modifiers: wordSet("bartlett anjou bosc asian")),
        "bred": Homophone(food: "bread", modifiers: wordSet("white sourdough rye crusty wheat stale")),
        "beat": Homophone(food: "beet", modifiers: wordSet("red golden"))
    ]
    private static let sizes = wordSet("large small medium big whole fresh freshly dried ripe cooked canned raw baby organic finely minced")

    //* only the last word of a name counts, only beside an amount, and never when the catalogue knows the name as it is written
    private static func misheard(_ name: String, words: [String], amount: String) -> String? {
        guard let last = words.last, let homophone = homophones[last], !amount.isEmpty else { return nil }
        let isMeasured = RecipeAmount.measured(amount) != nil || !rawWords(amount).isDisjoint(with: RecipeAmount.portions)
        guard isMeasured || !homophone.needsUnit && amount.contains(where: \.isNumber) || !homophone.needsUnit && RecipeNumber.isWord(amount) else { return nil }
        guard words.dropLast().allSatisfy({ homophone.modifiers.contains($0) || sizes.contains($0) || vegetableCues.contains($0) }) else { return nil }

        let written = name.split(separator: " ")
        let isPlural = written.last?.lowercased().hasSuffix("s") == true
        return (written.dropLast().map(String.init) + [homophone.food + (isPlural ? "s" : "")]).joined(separator: " ")
    }

    // MARK: - Foods made from another food

    //* a food and the words that turn it into a different one, as almond does for butter and green for bean
    private static let derived: [String: Set<String>] = [
        "butter": wordSet("almond cashew cocoa peanut nut sunflower apple cookie shea seed pumpkin"),
        "water": wordSet("coconut rose orange tonic soda chestnut blossom"),
        "bean": wordSet("green string coffee vanilla cocoa cacao jelly long wax french runner snap haricot"),
        "rice": wordSet("cauliflower broccoli"),
        "noodle": wordSet("zucchini courgette kelp shirataki konjac egg glass"),
        "potato": wordSet("sweet"),
        "tomato": wordSet("sun"),
        "milk": wordSet("coconut almond oat rice soy cashew nut hemp condensed evaporated"),
        "cream": wordSet("sour ice coconut clotted"),
        "cheese": wordSet("cream cottage"),
        "flour": wordSet("almond coconut rice corn chickpea tapioca potato gram"),
        "onion": wordSet("green spring salad"),
        "pea": wordSet("chick eye eyed split snow snap pigeon"),
        "parsley": wordSet("dried"), "cilantro": wordSet("dried"), "basil": wordSet("dried"), "mint": wordSet("dried"), "dill": wordSet("dried"),
        "pepper": wordSet("bell red green yellow orange sweet chile jalapeno white cayenne lemon"),
        "clove": wordSet("garlic"),
        "egg": wordSet("chocolate flax vegan"),
        "bread": wordSet("short sweet ginger corn banana"),
        "sauce": wordSet("soy fish hot"),
        "chicken": wordSet("vegan")
    ]

    static func isDerived(_ food: [String], with modifiers: [String]) -> Bool {
        guard let head = food.last, food.count == 1, let words = derived[head] else { return false }
        return !words.isDisjoint(with: modifiers)
    }

    //* what can follow a food and leave it the same food, as in chicken thighs and broccoli florets
    static let cuts = wordSet("""
        breast thigh wing leg drumstick chop steak fillet filet loin tenderloin sirloin shoulder belly brisket chuck short spare rib side stew meat mince tender cutlet roast
        shank tail ball crumble slice shred shaving wedge floret crown leaf sprig stalk clove bulb cube strip ring half piece chunk round spear root
        """)
    private static let citrus = wordSet("lemon lime orange grapefruit yuzu")

    //* whether the longer of two names is a kind or a cut of the shorter, so garlic is in garlic cloves and chicken is not in chicken broth
    static func isKind(_ long: [String], of short: [String], includingParts: Bool = true) -> Bool {
        guard !short.isEmpty, long.count > short.count else { return false }
        if Array(long.suffix(short.count)) == short {
            return !isDerived(short, with: Array(long.dropLast(short.count)))
        }
        guard let start = (0...(long.count - short.count)).first(where: { Array(long[$0..<($0 + short.count)]) == short }),
              !isDerived(short, with: Array(long[..<start])) else {
            return false
        }
        return long[(start + short.count)...].allSatisfy { word in
            cuts.contains(word) && !(word == "leaf" && citrus.contains(short[0])) && !(word == "root" && short == ["celery"]) || includingParts && ["yolk", "white"].contains(word) && short.last == "egg"
                || ["juice", "zest", "peel"].contains(word) && short.count == 1 && citrus.contains(short[0])
        }
    }

    private static func wordSet(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func rawWords(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter }.map(String.init))
    }
}
