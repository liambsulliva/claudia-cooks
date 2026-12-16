//
//  RecipeMarkdownIngredientsParser.swift
//  claudia-cooks
//

import Foundation

enum RecipeMarkdownIngredientsParser {
    private static let ingredientsSectionTitle = "Ingredients"
    private static let stepsSectionTitle = "Steps"
    private static let placeholderLines: Set<String> = [
        "no ingredients generated yet.",
        "no selections yet."
    ]

    /// True when the line is a numbered step (e.g. `1. Heat the pan`) or appears after `## Steps` in markdown.
    static func isLikelyStepContent(_ text: String, markdown: String? = nil) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return true
        }

        if isNumberedStepLine(trimmed) {
            return true
        }

        if let markdown, originatesBeyondSteps(trimmed, in: markdown) {
            return true
        }

        return false
    }

    /// Bullet lines from the generated recipe's `## Ingredients` section.
    static func ingredients(from markdown: String) -> [String] {
        let documentBody = RecipeMarkdownFrontmatter.renderableBody(markdown)
        let stepsStart = stepsSectionStart(in: documentBody)
        var results: [String] = []
        var inIngredientsSection = false
        var lineStart = documentBody.startIndex

        while lineStart < documentBody.endIndex {
            let lineEnd = documentBody[lineStart...].firstIndex(of: "\n") ?? documentBody.endIndex
            let rawLine = String(documentBody[lineStart..<lineEnd])
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if !line.isEmpty {
                if let heading = sectionTitle(from: line) {
                    if heading.caseInsensitiveCompare(ingredientsSectionTitle) == .orderedSame {
                        inIngredientsSection = true
                    } else if inIngredientsSection {
                        break
                    } else {
                        inIngredientsSection = false
                    }
                } else if inIngredientsSection {
                    let afterSteps = stepsStart.map { lineStart >= $0 } ?? false

                    if !afterSteps,
                       !isNumberedStepLine(line),
                       let item = bulletListItem(from: line),
                       !isPlaceholder(item) {
                        results.append(item)
                    }
                }
            }

            lineStart = lineEnd < documentBody.endIndex ? documentBody.index(after: lineEnd) : documentBody.endIndex
        }

        return results
    }

    //* matches whole words, so "buttermilk" isn't butter and "tomato" is Tomatoes, and returns nil for an unknown name
    static func catalogCategory(for ingredientName: String) -> IngredientCategory? {
        IngredientCatalogIndex.current.category(for: IngredientSelectionLabel.baseOption(from: ingredientName))
    }

    //* the names on one ingredient line without amounts or notes, two of them for "Salt and pepper to taste"
    static func ingredientNames(inLine line: String) -> [String] {
        let phrase = IngredientCatalogIndex.mainPhrase(of: withoutAmount(line))
        if let joint = phrase.range(of: #"^(?:[a-z]+ )?salt\s+(?:and|&)\s+(?=\S)"#, options: [.regularExpression, .caseInsensitive]) {
            let salt = phrase[joint].split(separator: " ").dropLast().joined(separator: " ")
            return [salt, String(phrase[joint.upperBound...])]
        }
        return phrase.isEmpty ? [] : [phrase]
    }

    private static func withoutAmount(_ line: String) -> String {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        var index = 0
        var hasAmount = false

        while index < tokens.count {
            let token = tokens[index]
            let word = token.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            let next = index + 1 < tokens.count ? tokens[index + 1].lowercased() : ""

            if token.hasPrefix("("), let close = tokens[index...].firstIndex(where: { $0.hasSuffix(")") }) {
                index = close + 1
            } else if Self.isCompound(word, next) {
                break
            } else if token.contains(where: \.isNumber) || ["a", "an", "about"].contains(word) || RecipeNumber.isWord(word) {
                hasAmount = true
                index += 1
            } else if hasAmount, rangeWords.contains(word), next.contains(where: \.isNumber) {
                index += 1
            } else if unitWords.contains(word), hasAmount || next == "of" {
                hasAmount = true
                index += 1
            } else if hasAmount, word == "of" {
                index += 1
            } else {
                break
            }
        }

        // a line such as "5 cloves" ends on its unit, which is then the name
        return index < tokens.count ? tokens[index...].joined(separator: " ") : tokens.last ?? ""
    }

    //* names that open with a number or a unit, as in half and half, five spice and pound cake
    private static func isCompound(_ word: String, _ next: String) -> Bool {
        word == "half" && next == "and" || word == "five" && next.hasPrefix("spice") || word == "pound" && next.hasPrefix("cake")
    }

    private static let rangeWords: Set<String> = ["to", "or", "and", "plus", "-", "–", "+", "x"]

    private static let unitWords: Set<String> = [
        "cup", "cups", "c", "tablespoon", "tablespoons", "tbsp", "tbsps", "tbs", "teaspoon", "teaspoons", "tsp", "tsps",
        "ounce", "ounces", "oz", "pound", "pounds", "lb", "lbs", "gram", "grams", "g", "kilogram", "kilograms", "kg",
        "milliliter", "milliliters", "millilitre", "millilitres", "ml", "liter", "liters", "litre", "litres", "l",
        "quart", "quarts", "pint", "pints", "clove", "cloves", "can", "cans", "tin", "tins", "jar", "jars",
        "bunch", "bunches", "head", "heads", "slice", "slices", "piece", "pieces", "pinch", "pinches", "dash", "dashes",
        "package", "packages", "pack", "packs", "stalk", "stalks", "sprig", "sprigs", "fillet", "fillets",
        "stick", "sticks", "bag", "bags", "handful", "handfuls", "knob", "splash", "drizzle", "heaping", "scant", "few",
        "t", "floz", "pt", "qt", "gallon", "gallons", "dozen", "box", "boxes", "packet", "packets", "bottle", "bottles"
    ]

    private static func sectionTitle(from line: String) -> String? {
        guard line.hasPrefix("## ") else {
            return nil
        }

        let title = String(line.dropFirst(3))
        return MarkdownToHTML.strippingInlineMarkers(stripMarkup(title)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bulletListItem(from line: String) -> String? {
        guard line.hasPrefix("- ") || line.hasPrefix("* ") else {
            return nil
        }

        let item = String(line.dropFirst(2))
            .replacingOccurrences(of: #"^\s*\[[ xX]\]\s+|__|`"#, with: "", options: .regularExpression)
        return MarkdownToHTML.unescapeMarkdown(MarkdownToHTML.strippingInlineMarkers(stripMarkup(item)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isNumberedStepLine(_ line: String) -> Bool {
        guard let dotRange = line.range(of: ". "),
              !line[..<dotRange.lowerBound].isEmpty,
              line[..<dotRange.lowerBound].allSatisfy(\.isNumber) else {
            return false
        }

        return true
    }

    private static func stepsSectionStart(in markdown: String) -> String.Index? {
        var lineStart = markdown.startIndex

        while lineStart < markdown.endIndex {
            let lineEnd = markdown[lineStart...].firstIndex(of: "\n") ?? markdown.endIndex
            let rawLine = String(markdown[lineStart..<lineEnd])
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if let heading = sectionTitle(from: line),
               heading.caseInsensitiveCompare(stepsSectionTitle) == .orderedSame {
                return lineStart
            }

            lineStart = lineEnd < markdown.endIndex ? markdown.index(after: lineEnd) : markdown.endIndex
        }

        return nil
    }

    private static func originatesBeyondSteps(_ text: String, in markdown: String) -> Bool {
        guard let stepsStart = stepsSectionStart(in: markdown) else {
            return false
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return false
        }

        for candidate in [trimmed, "- \(trimmed)", "* \(trimmed)"] {
            if let range = markdown.range(of: candidate), range.lowerBound >= stepsStart {
                return true
            }
        }

        return false
    }

    private static func stripMarkup(_ text: String) -> String {
        var result = text

        if let tagStart = result.firstIndex(of: "<"),
           let tagEnd = result[tagStart...].firstIndex(of: ">") {
            result.removeSubrange(tagStart...tagEnd)
            return stripMarkup(result.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return result
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }

    private static func isPlaceholder(_ line: String) -> Bool {
        placeholderLines.contains(line.lowercased())
    }
}

//* folds an ingredient's spellings, cuts of prep and plurals into one key, and finds its catalogue category by whole words
struct IngredientCatalogIndex {
    struct Match {
        let key: String
        let category: IngredientCategory
        let endsName: Bool
    }

    private struct Item {
        let name: String
        let words: [String]
        let category: IngredientCategory
    }

    // names repeat across recipes, so each is worked out once per catalogue
    private final class Memo {
        var keys: [String: String] = [:]
        var categories: [String: IngredientCategory?] = [:]
    }

    private static var latest: (options: [[String]], index: IngredientCatalogIndex)?

    static var current: IngredientCatalogIndex {
        let options = IngredientCategory.allCases.map(IngredientCatalog.options)
        if let latest, latest.options == options {
            return latest.index
        }

        let index = IngredientCatalogIndex(options: options)
        latest = (options, index)
        return index
    }

    private let items: [Item]
    private let itemsByKey: [String: Item]
    private let longWords: [String]
    private let vocabulary: Set<String>
    private let memo = Memo()

    private init(options: [[String]]) {
        items = zip(IngredientCategory.allCases, options).flatMap { category, names in
            names.map { Item(name: $0, words: Self.spelledWords($0), category: category) }
        }
        .filter { !$0.words.isEmpty }
        itemsByKey = Dictionary(items.map { ($0.words.joined(separator: " "), $0) }, uniquingKeysWith: { first, _ in first })
        vocabulary = Set(items.flatMap(\.words))
        longWords = vocabulary.filter { $0.count >= Self.minimumFuzzyLength }.sorted()
    }

    func catalogueName(forKey key: String) -> String? {
        itemsByKey[key]?.name
    }

    //* the longest catalogue item named in whole words, then the one nearest the end, so "rice noodles" are noodles
    func match(in words: [String]) -> Match? {
        var best: (item: Item, end: Int)?
        for item in items where item.words.count <= words.count {
            guard let start = (0...(words.count - item.words.count)).last(where: {
                words[$0..<($0 + item.words.count)].elementsEqual(item.words)
            }) else {
                continue
            }

            let end = start + item.words.count
            if let best, (best.item.words.count, best.end) >= (item.words.count, end) {
                continue
            }
            best = (item, end)
        }

        return best.map {
            Match(key: $0.item.words.joined(separator: " "), category: $0.item.category, endsName: $0.end == words.count)
        }
    }

    func category(for name: String) -> IngredientCategory? {
        if let known = memo.categories[name] {
            return known
        }

        let words = key(for: name).split(separator: " ").map(String.init)
        let category = category(of: words) ?? category(of: correctedWords(name))
        memo.categories[name] = .some(category)
        return category
    }

    private func category(of words: [String]) -> IngredientCategory? {
        if let category = Self.categoriesByKey[words.joined(separator: " ")] {
            return category
        }

        let match = match(in: words)
        if let match, match.endsName {
            return match.category
        }
        return words.last.flatMap { Self.categoriesByLastWord[$0] } ?? match?.category
    }

    //* returns the same key for "2 roma tomatoes", "diced tomatoes" and "Tomato", and keeps "tomato paste" apart
    func key(for name: String) -> String {
        if let known = memo.keys[name] {
            return known
        }

        let key = mergedKey(for: name)
        memo.keys[name] = key
        return key
    }

    private func mergedKey(for name: String) -> String {
        let phrase = Self.mainPhrase(of: name)
        let original = correctedWords(phrase)
        let originalKey = original.joined(separator: " ")
        guard itemsByKey[originalKey] == nil else {
            return originalKey
        }
        // "pepper" is the spice and "peppers" are the vegetable, which the singular key can't tell apart
        if originalKey == "pepper" {
            return phrase.lowercased().hasSuffix("s") ? "pepper" : "black pepper"
        }
        if let synonym = Self.synonyms[originalKey] {
            return synonym
        }

        var words = Self.withoutPreparation(original)
        if words.first == "juice", words.count > 1 {
            words = Array(words.dropFirst()) + ["juice"]
        }
        words = withoutForm(words)

        let key = words.joined(separator: " ")
        if itemsByKey[key] != nil {
            return key
        }
        if let synonym = Self.synonyms[key] {
            return synonym
        }
        return withoutVariety(words).joined(separator: " ")
    }

    private func withoutForm(_ words: [String]) -> [String] {
        guard let first = words.first, let last = words.last, words.count > 1 else {
            return words
        }

        let head = Array(words.dropLast())
        let tail = Array(words.dropFirst())
        if let bases = Self.basesByForm[last], bases.contains(head.joined(separator: " ")) {
            return head
        }
        if let bases = Self.basesByForm[first], bases.contains(tail.joined(separator: " ")) {
            return tail
        }
        if last == "cheese", itemsByKey[head.joined(separator: " ")]?.category == .dairy {
            return head
        }
        // a ground or dried spice is the spice, but ground beef isn't beef
        if first == "ground" || first == "dried", itemsByKey[tail.joined(separator: " ")]?.category == .spices {
            return tail
        }
        return words
    }

    private func withoutVariety(_ words: [String]) -> [String] {
        for split in words.indices.dropFirst() {
            let base = Array(words[split...])
            if let varieties = Self.varietiesByBase[base.joined(separator: " ")],
               words[..<split].allSatisfy(varieties.contains) {
                return base
            }
        }
        return words
    }

    private func correctedWords(_ name: String) -> [String] {
        Self.spelledWords(name).map { word in
            guard word.count >= Self.minimumFuzzyLength, !vocabulary.contains(word) else {
                return word
            }
            return longWords.first { $0.first == word.first && Self.isOneEditApart($0, word) } ?? word
        }
    }

    //* one letter added, dropped, changed or swapped with its neighbour
    private static func isOneEditApart(_ lhs: String, _ rhs: String) -> Bool {
        let first = Array(lhs), second = Array(rhs)
        guard abs(first.count - second.count) <= 1 else {
            return false
        }

        let start = zip(first, second).prefix { $0 == $1 }.count
        let firstRest = first[start...], secondRest = second[start...]
        if firstRest.count != secondRest.count {
            return firstRest.count > secondRest.count
                ? firstRest.dropFirst().elementsEqual(secondRest)
                : secondRest.dropFirst().elementsEqual(firstRest)
        }
        if firstRest.dropFirst().elementsEqual(secondRest.dropFirst()) {
            return true
        }
        return firstRest.prefix(2).reversed().elementsEqual(secondRest.prefix(2))
            && firstRest.dropFirst(2).elementsEqual(secondRest.dropFirst(2))
    }

    private static func spelledWords(_ name: String) -> [String] {
        IngredientNameKey.words(name).map { spellings[$0] ?? $0 }
    }

    //* drops notes after the name, so "garlic, minced" gives "garlic" and "boneless, skinless thighs" gives "skinless thighs"
    static func mainPhrase(of name: String) -> String {
        let segments = name
            .replacingOccurrences(of: notePattern, with: "\n", options: [.regularExpression, .caseInsensitive])
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return segments.first { segment in
            let words = withoutPreparation(spelledWords(segment))
            return words.contains { !preparations.contains($0) && !colours.contains($0) }
        } ?? segments.first ?? name
    }

    private static func withoutPreparation(_ words: [String]) -> [String] {
        var text = " \(words.joined(separator: " ")) "
        for phrase in preparationPhrases {
            text = text.replacingOccurrences(of: " \(phrase) ", with: " ")
        }

        let spaced = text.split(separator: " ").map(String.init)
        var kept = spaced.enumerated().filter { index, word in
            let next = spaced.indices.contains(index + 1) ? spaced[index + 1] : ""
            let isGrain = word == "whole" && (next == "wheat" || next == "grain")
            return isGrain || !(preparations.contains(word) || word.allSatisfy(\.isNumber))
        }
        .map(\.element)
        while kept.first == "and" { kept.removeFirst() }
        while kept.last == "and" { kept.removeLast() }
        return kept.isEmpty ? words : kept
    }

    private static func wordSet(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static let minimumFuzzyLength = 7

    private static let notePattern = #"[,;:()\[\]]|\s[-–]\s|\s(?:for|plus|or|in|with|from|such as|cut into)\s|\s(?:to taste|as needed|divided|optional|at room temperature)(?=\s|$)"#

    private static let spellings = [
        "chili": "chile", "chilli": "chile", "chily": "chile", "chilly": "chile",
        "yoghurt": "yogurt", "soya": "soy", "cardamon": "cardamom", "potatoe": "potato", "tomatoe": "tomato",
    ]

    private static let colours: Set<String> = ["red", "yellow", "green", "white", "black", "orange", "brown", "purple"]

    private static let preparationPhrases = [
        "low sodium", "reduced sodium", "less sodium", "no salt added", "low fat", "reduced fat", "full fat", "non fat",
        "fat free", "gluten free", "bone in", "skin on", "shell on", "tail on", "room temperature", "extra virgin",
        "hard boiled", "soft boiled", "day old", "store bought", "free range", "grass fed", "wild caught", "fire roasted",
        "bite sized", "bite size",
    ]

    // in the singular IngredientNameKey gives
    private static let preparations = wordSet("""
        a an the of some few about additional extra optional
        fresh freshly finely roughly coarsely thinly thickly lightly loosely firmly tightly packed heaping
        minced chopped sliced diced cubed grated shredded crushed pressed smashed mashed julienned torn shaved crumbled
        peeled seeded deseeded cored trimmed halved quartered pitted shelled hulled stemmed husked deveined squeezed
        rinsed drained washed patted dry softened melted beaten whisked sifted chilled cold thawed defrosted cracked
        cooked uncooked raw toasted roasted grilled steamed blanched boiled canned tinned jarred frozen leftover
        boneless skinless seedless lean organic ripe homemade quality
        large small medium big jumbo thick thin cut inch whole half halve piece slice strip chunk wedge cube
        salted unsalted sweetened unsweetened nonfat lowfat
        """)

    private static let basesByForm: [String: Set<String>] = {
        let herbs: Set<String> = [
            "basil", "mint", "cilantro", "parsley", "sage", "thyme", "oregano", "rosemary", "tarragon", "dill",
            "spinach", "kale", "lettuce", "cabbage", "arugula", "chard",
        ]
        return [
            "clove": ["garlic"],
            "bulb": ["garlic", "fennel"],
            "head": ["garlic", "broccoli", "cauliflower", "cabbage", "lettuce"],
            "stalk": ["celery", "lemongrass", "rhubarb"],
            "rib": ["celery"],
            "stick": ["celery", "cinnamon", "butter"],
            "floret": ["broccoli", "cauliflower"],
            "fillet": ["salmon", "cod", "tilapia", "halibut", "trout", "fish"],
            "kernel": ["corn"],
            "ear": ["corn"],
            "sprig": herbs,
            "leaf": herbs,
        ]
    }()

    private static let varietiesByBase = [
        "tomato": "cherry grape roma plum heirloom beefsteak campari vine ripened san marzano red",
        "onion": "yellow red white brown sweet spanish vidalia",
        "bell pepper": "red green yellow orange sweet",
        "mushroom": "button white brown cremini crimini portobello baby bella",
        "potato": "russet yukon gold fingerling red white yellow new baby idaho",
        "cucumber": "english persian kirby",
        "carrot": "baby rainbow",
        "spinach": "baby",
        "arugula": "baby",
        "kale": "baby curly lacinato tuscan",
        "parsley": "flat leaf curly italian",
        "cheddar": "sharp mild aged white",
        "mozzarella": "low moisture",
        "tofu": "firm super",
        "shrimp": "tiger king",
        "olive oil": "light regular",
        "white wine": "dry cooking",
        "red wine": "dry cooking",
        "water": "hot warm boiling lukewarm ice tap filtered",
        "salt": "kosher sea table fine flaky coarse himalayan pink",
        "sugar": "granulated white caster",
        "flour": "all purpose plain",
    ].mapValues(wordSet)

    private static let synonyms: [String: String] = {
        let names = [
            "Scallion": ["green onion", "spring onion", "salad onion"],
            "Chickpea": ["garbanzo bean", "garbanzo", "chick pea"],
            "Eggplant": ["aubergine"],
            "Zucchini": ["courgette"],
            "Shrimp": ["prawn", "king prawn", "tiger prawn"],
            "Bell Pepper": ["capsicum", "sweet pepper"],
            "Celery Root": ["celeriac"],
            "Lemongrass": ["lemon grass"],
            "Ginger": ["ginger root", "root ginger"],
            "Mushroom": ["cremini", "portobello"],
            "Cilantro": ["coriander leaf"],
            "Coriander": ["coriander seed"],
            "Chile": ["chile pepper"],
            "Jalapeño": ["jalapeno pepper", "jalapeno chile"],
            "Habanero": ["habanero pepper", "habanero chile"],
            "Fresno": ["fresno pepper", "fresno chile"],
            "Parmesan": ["parmigiano reggiano", "parmigiano"],
            "Balsamic": ["balsamic vinegar"],
            "Rice Vinegar": ["rice wine vinegar"],
            "Apple Cider Vinegar": ["cider vinegar"],
            "Worcestershire": ["worcestershire sauce"],
            "Miso": ["miso paste"],
            "Olive Oil": ["evoo"],
            "Black Pepper": ["ground pepper", "peppercorn", "black peppercorn"],
            "Red Pepper Flake": ["chile flake", "red chile flake", "crushed red pepper"],
            "Chicken Broth": ["chicken stock"],
            "Vegetable Broth": ["vegetable stock", "veggie broth", "veggie stock"],
            "Beef Broth": ["beef stock"],
            "Heavy Cream": ["heavy whipping cream", "whipping cream", "double cream"],
            "Cornstarch": ["corn starch"],
        ]
        return names.reduce(into: [:]) { result, entry in
            for name in entry.value {
                result[name] = spelledWords(entry.key).joined(separator: " ")
            }
        }
    }()

    // names whose catalogue words point at the wrong shelf
    private static let categoriesByKey: [String: IngredientCategory] = [
        "green bean": .produce,
        "string bean": .produce,
        "water chestnut": .produce,
    ]

    private static let categoriesByLastWord: [String: IngredientCategory] = [
        "vinegar": .acids, "oil": .fats, "cheese": .dairy, "broth": .liquids, "stock": .liquids, "wine": .liquids,
    ]
}
