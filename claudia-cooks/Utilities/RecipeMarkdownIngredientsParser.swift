//
//  RecipeMarkdownIngredientsParser.swift
//  claudia-cooks
//

import Foundation

enum RecipeMarkdownIngredientsParser {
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

    //* the language of a page's headings
    static func language(of markdown: String) -> RecipeGenerationLanguage {
        let lines = RecipeMarkdownFrontmatter.renderableBody(markdown).split(separator: "\n")
        return RecipePageWords.language(ofHeadings: lines.compactMap { sectionTitle(from: $0.trimmingCharacters(in: .whitespaces)) })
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
                    if RecipeFieldLabel.section(named: heading) == .ingredients {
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
    static func ingredientNames(inLine line: String, amount: String? = nil) -> [String] {
        let rest = withoutAmount(line)
        let phrase = IngredientCatalogIndex.mainPhrase(of: rest)
        if let joint = phrase.range(of: #"^(?:[a-z]+ )?salt\s+(?:and|&)\s+(?=\S)"#, options: [.regularExpression, .caseInsensitive]) {
            let salt = phrase[joint].split(separator: " ").dropLast().joined(separator: " ")
            return [salt, String(phrase[joint.upperBound...])]
        }
        guard !IngredientCatalogIndex.isOnlyPreparation(phrase) else { return [] }
        let written = line.trimmingCharacters(in: .whitespaces)
        let notes = rest.range(of: phrase).map { rest[..<$0.lowerBound] + " " + rest[$0.upperBound...] } ?? ""
        return [IngredientSense.resolved(
            phrase, amount: amount ?? (written.hasSuffix(rest) ? String(written.dropLast(rest.count)) : ""), notes: String(notes)
        )]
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
        "grind", "grinds", "twist", "twists", "squeeze", "touch", "couple", "t", "floz", "pt", "qt", "gallon", "gallons", "dozen", "box", "boxes", "packet", "packets", "bottle", "bottles"
    ]

    private static func sectionTitle(from line: String) -> String? {
        guard line.hasPrefix("## ") else {
            return nil
        }

        let title = String(line.dropFirst(3))
        return MarkdownToHTML.plainText(title).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func bulletListItem(from line: String) -> String? {
        guard line.hasPrefix("- ") || line.hasPrefix("* ") else {
            return nil
        }

        let item = String(line.dropFirst(2))
            .replacingOccurrences(of: #"^\s*\[[ xX]\]\s+|__|`"#, with: "", options: .regularExpression)
        return MarkdownToHTML.plainText(item)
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
               RecipeFieldLabel.section(named: heading) == .steps {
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

    private static func isPlaceholder(_ line: String) -> Bool {
        RecipePageWords.isEmptyListNote(line)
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
        var itemNames: [String: [String]] = [:]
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

    //* the catalogue items a name is a kind or a cut of, longest first, so "boneless chicken thighs" gives Chicken and "rice milk" nothing
    func itemNames(for name: String) -> [String] {
        if let known = memo.itemNames[name] {
            return known
        }

        let words = key(for: name).split(separator: " ").map(String.init)
        let names = items
            .filter { $0.words == words || IngredientSense.isKind(words, of: $0.words, includingParts: false) }
            .sorted { $0.words.count > $1.words.count }
            .map(\.name)
        memo.itemNames[name] = names
        return names
    }

    //* the catalogue item a food is a type of when its name doesn't say so, such as Nuts for walnuts
    func itemName(ofType name: String) -> String? {
        Self.itemKeysByType[key(for: name)].flatMap { itemsByKey[$0]?.name }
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
        let key = words.joined(separator: " ")
        if let category = Self.categoriesByKey[key] ?? Self.itemKeysByType[key].flatMap({ itemsByKey[$0]?.category }) {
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
        if let synonym = Self.synonyms[originalKey] {
            return synonym
        }

        var words = Self.withoutPreparation(original)
        // "pepper" is the spice and "peppers" are the vegetable, which the singular key can't tell apart
        if words == ["pepper"] {
            let sense = IngredientSense.resolved(phrase, amount: "")
            return sense != phrase ? "bell pepper" : phrase.lowercased().hasSuffix("s") ? "pepper" : "black pepper"
        }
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
        if first == "ground" || first == "dried", itemsByKey[tail.joined(separator: " ")]?.category == .spices,
           !IngredientSense.isDerived(tail, with: [first]) {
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

    static func spelledWords(_ name: String) -> [String] {
        IngredientNameKey.words(name).map { spellings[$0] ?? $0 }
    }

    //* drops notes after the name, so "garlic, minced" gives "garlic" and "boneless, skinless thighs" gives "skinless thighs"
    static func mainPhrase(of name: String) -> String {
        let segments = withSharedHead(name)
            .replacingOccurrences(of: notePattern, with: "\n", options: [.regularExpression, .caseInsensitive])
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let foods = segments.filter { !isOnlyPreparation($0) }
        guard let first = foods.first(where: { !colours.isSuperset(of: foodWords(spelledWords($0))) }) ?? foods.first else {
            return segments.first ?? name
        }
        return foods.first { isWhole($0, ofPart: first) } ?? first
    }

    //* whether a name says how a food is cut or kept and names no food, such as "bone-in" and "peeled and"
    static func isOnlyPreparation(_ name: String) -> Bool {
        let words = spelledWords(name)
        return words != ["half", "and", "half"] && foodWords(words).allSatisfy { noteWords.contains($0) || loneNotes.contains($0) }
    }

    //* whether a segment names the food that a bare cut came from, as chicken does in "breast, cubed chicken"
    private static func isWhole(_ segment: String, ofPart part: String) -> Bool {
        let parts = foodWords(spelledWords(part)).filter { $0 != "and" }
        let isMeat = meatParts.isSuperset(of: parts)
        guard isMeat || plantParts.isSuperset(of: parts), let match = current.match(in: spelledWords(segment)), match.endsName else {
            return false
        }
        return isMeat ? match.category == .protein : [.produce, .aromatics, .spices].contains(match.category)
    }

    private static let meatParts = wordSet("breast thigh wing leg drumstick shoulder belly loin tenderloin chop fillet rib shank brisket")
    private static let plantParts = wordSet("leaf stem stalk sprig floret clove bulb head crown")
    private static let loneNotes = wordSet("""
        ground dried juiced zested scrubbed cleaned soaked separated removed reserved skinned boned butterflied warm hot
        part only needed serving garnish taste desired preferred
        """)

    private static let choice = ModelPattern(#"^(.*?)\b(\S+)\s+or\s+(\S+)\s+(\S.*)$"#)
    private static let describers = wordSet("red yellow green white black orange brown purple light dark sweet hot mild smoked regular plain")

    // a shape or a grain before one of these is a kind of it, as in "flour or corn tortillas"
    private static let sharedHeads = wordSet("tortilla pasta noodle")

    //* "chicken broth" for "chicken or vegetable broth", where both foods share the last word, and "butter or olive oil" as it is
    private static func withSharedHead(_ name: String) -> String {
        guard name.range(of: " or ", options: .caseInsensitive) != nil, let groups = choice.groups(in: name),
              let before = groups[1], let first = groups[2], let rest = groups[4] else {
            return name
        }
        let head = rest.components(separatedBy: CharacterSet(charactersIn: ",;(")).first ?? rest
        let joined = spelledWords("\(first) \(head)").joined(separator: " ")
        let isKnown = current.itemsByKey[joined] != nil || synonyms[joined] != nil
            || sharedHeads.contains(spelledWords(head).joined(separator: " ")) && current.itemNames(for: first).isEmpty
        guard isKnown || describers.contains(first.lowercased()) else { return name }
        return "\(before)\(first) \(rest)"
    }

    private static func withoutPreparation(_ words: [String]) -> [String] {
        let kept = foodWords(words)
        return kept.isEmpty ? words : kept
    }

    //* the words left after the preparation, none for a name that is only preparation
    private static func foodWords(_ words: [String]) -> [String] {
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
        return kept
    }

    private static let noteOpeners = wordSet("for cut about preferably such plus at with if")
    private static let noteWords = wordSet("and or if possible very extra to in inch cm mm size sized style")

    //* whether the text only says how a food is cut, kept or used, such as "bone-in or thick-cut" and "for frying"
    static func isNote(_ text: String) -> Bool {
        var spaced = " \(spelledWords(text).joined(separator: " ")) "
        if let first = spaced.split(separator: " ").first, noteOpeners.contains(String(first)) { return true }
        for phrase in preparationPhrases { spaced = spaced.replacingOccurrences(of: " \(phrase) ", with: " fresh ") }
        let words = spaced.split(separator: " ").map(String.init)
        return words.contains(where: preparations.contains)
            && words.allSatisfy { preparations.contains($0) || noteWords.contains($0) || $0.allSatisfy(\.isNumber) }
    }

    private static func wordSet(_ text: String) -> Set<String> {
        Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static let minimumFuzzyLength = 7

    private static let notePattern: String = {
        let manner = #"(?:\s+(?:thin|thick|small|large|long|wide|even|bite[\s-]sized?))*"#
        let size = #"[\d½¼¾⅓⅔⅛][\d\s½¼¾⅓⅔⅛./–-]*(?:inch(?:es)?|in|cm|mm)\b-?"#
        let shape = #"(?:\s+(?:(?:piece|cube|chunk|slice|strip|wedge|round|coin|ribbon|matchstick|stick|floret)s?|half|halves|dice))?"#
        let cut = #"(?:^|\s)(?:cut\s+in(?:to)?\b"# + manner + #"(?:\s+"# + size + ")?|" + size + ")" + manner + shape + #"(?=[\s,;)]|$)"#
        let use = #"(?:^|\s)(?:for\s+(?:garnish(?:ing)?|serving|topping|frying|drizzling|brushing|dusting|greasing)|to taste|as needed|divided|optional|at room temperature)(?=\s|$)"#
        return [cut, use, #"[,;:()\[\]]|\s[-–]\s|\s(?:for|plus|or|(?<!\bbone\s)in|with|from|such as|cut into)\s"#].joined(separator: "|")
    }()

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
            "fillet": ["salmon", "cod", "tilapia", "halibut", "trout", "fish", "white fish", "haddock", "flounder", "sole", "snapper", "catfish"],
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
        "pea": "green english garden",
        "corn": "sweet yellow white",
        "avocado": "hass",
        "honey": "raw clover wildflower",
        "sour cream": "light full fat",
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
            "Chicken": ["breast", "thigh", "drumstick", "wing"],
            "Scallion": ["green onion", "spring onion", "salad onion"],
            "Chickpea": ["garbanzo bean", "garbanzo", "chick pea"],
            "Eggplant": ["aubergine"],
            "Zucchini": ["courgette"],
            "Shrimp": ["prawn", "king prawn", "tiger prawn"],
            "Bell Pepper": ["capsicum", "sweet pepper", "red pepper", "green pepper", "yellow pepper", "orange pepper"],
            "Celery Root": ["celeriac"],
            "Green Bean": ["string bean", "french bean", "haricot vert"],
            "White Fish": ["whitefish"],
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

    private static let itemKeysByType: [String: String] = {
        let types = [
            "white fish": ["cod", "tilapia", "halibut", "haddock", "flounder", "sole", "snapper", "catfish"],
            "nut": ["almond", "walnut", "pecan", "peanut", "cashew", "hazelnut", "pistachio"],
        ]
        return types.reduce(into: [:]) { result, entry in
            for type in entry.value { result[type] = entry.key }
        }
    }()

    // names whose catalogue words point at the wrong shelf
    private static let categoriesByKey: [String: IngredientCategory] = [
        "green bean": .produce,
        "string bean": .produce,
        "water chestnut": .produce,
        "french bean": .produce, "runner bean": .produce, "long bean": .produce, "wax bean": .produce, "snap bean": .produce,
        "cauliflower rice": .produce, "zucchini noodle": .produce, "pepper": .produce,
        "white pepper": .spices, "cayenne pepper": .spices, "cayenne": .spices, "lemon pepper": .spices, "ground red pepper": .spices,
        "aleppo pepper": .spices, "sichuan pepper": .spices, "sichuan peppercorn": .spices, "szechuan peppercorn": .spices,
        "white peppercorn": .spices, "pink peppercorn": .spices, "clove": .spices, "ground clove": .spices, "vanilla bean": .spices,
        "poblano": .aromatics, "poblano pepper": .aromatics, "serrano": .aromatics, "serrano pepper": .aromatics,
        "black eyed pea": .protein, "split pea": .protein, "celery salt": .spices, "celery seed": .spices,
        "corn flour": .carbs, "corn meal": .carbs, "corn chip": .carbs, "corn syrup": .enhancers,
        "almond milk": .liquids, "oat milk": .liquids, "soy milk": .liquids, "rice milk": .liquids, "cashew milk": .liquids,
        "cassava": .carbs, "duck fat": .fats, "galangal": .aromatics, "turmeric root": .aromatics, "fresno": .aromatics,
        "yuzu": .acids, "mushroom powder": .enhancers,
        "almond butter": .enhancers, "cashew butter": .enhancers,
    ]

    private static let categoriesByLastWord: [String: IngredientCategory] = [
        "vinegar": .acids, "oil": .fats, "cheese": .dairy, "broth": .liquids, "stock": .liquids, "wine": .liquids,
    ]
}
