//
//  RecipeImportCheck.swift
//  claudia-cooks
//

import Foundation

//* compares the model's copy with the file, so only a line that differs from it asks for a review
struct RecipeImportCheck {
    struct Word: Equatable {
        var text: String
        var range: Range<String.Index>
        var isNumber: Bool { text.first?.isNumber == true }
    }

    //* what the page starts with, and the text the model wants there instead
    struct Verdict: Equatable {
        //* nil when the file has nothing like the line
        var sure: String?
        var proposed: String
        var place: Range<Int>?
    }

    private let source: String
    private let words: [Word]
    private let isScanned: Bool
    private let counts: [String: Int]
    private let lineOfWord: [Int]
    private let lines: [String]

    init(_ text: RecipeImportText) {
        source = text.text
        lines = text.lines
        isScanned = text.isScanned
        words = Self.words(in: source)
        counts = words.reduce(into: [:]) { $0[$1.text, default: 0] += 1 }
        var starts: [Int] = []
        for (index, line) in text.lines.enumerated() { starts += Array(repeating: index, count: Self.words(in: line).count) }
        lineOfWord = starts
    }

    // MARK: - Words

    private static let vulgar: [Character: String] = [
        "½": "1/2", "¼": "1/4", "¾": "3/4", "⅓": "1/3", "⅔": "2/3", "⅛": "1/8", "⅜": "3/8", "⅝": "5/8", "⅞": "7/8", "⅕": "1/5", "⅙": "1/6"
    ]

    //* words in lowercase with no accents, where a number is one word and so is each Chinese, Japanese or Thai letter
    static func words(in text: String) -> [Word] {
        var words: [Word] = []
        var index = text.startIndex
        func isUnspaced(_ letter: Character) -> Bool {
            letter.unicodeScalars.first.map { (0x3040...0x9FFF).contains($0.value) || (0x0E00...0x0E7F).contains($0.value) } ?? false
        }
        while index < text.endIndex {
            let start = index
            let letter = text[index]
            index = text.index(after: index)
            if let fraction = vulgar[letter] {
                words.append(Word(text: fraction, range: start..<index))
            } else if letter.isNumber {
                while index < text.endIndex, text[index].isNumber && vulgar[text[index]] == nil
                    || "/.,⁄".contains(text[index]) && text[text.index(after: index)...].first?.isNumber == true { index = text.index(after: index) }
                words.append(Word(text: text[start..<index].replacingOccurrences(of: "⁄", with: "/"), range: start..<index))
            } else if letter.isLetter {
                while !isUnspaced(letter), index < text.endIndex, text[index].isLetter && !isUnspaced(text[index])
                    || "'’".contains(text[index]) && text[text.index(after: index)...].first?.isLetter == true { index = text.index(after: index) }
                let word = text[start..<index].lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
                words.append(Word(text: word.replacingOccurrences(of: "’", with: "'"), range: start..<index))
            }
        }
        return words
    }

    private func isSame(_ word: String, _ read: String) -> Bool {
        word == read || isScanned && (word == "1" && ["i", "l"].contains(read) || word == "0" && read == "o")
    }

    //* a line full of misread letters still counts as the file's own
    private func isMisread(_ word: Word, _ read: Word) -> Bool {
        guard isScanned, !word.isNumber, !read.isNumber, word.text.count > 3 else { return false }
        return Self.distance(word.text, read.text) <= max(1, word.text.count / 3)
    }

    // MARK: - Checking a line

    func verdict(on line: String) -> Verdict {
        let written = Self.words(in: line)
        guard !written.isEmpty, let window = window(for: written) else { return Verdict(sure: nil, proposed: line) }
        let read = Array(words[window])
        let pairs = Self.align(written.map(\.text), with: read.map(\.text), isSame: isSame)
        let found = written.indices.count { index in
            let word = written[index]
            return pairs[index].map { isSame(word.text, read[$0].text) || isMisread(word, read[$0]) } == true || !word.isNumber && counts[word.text] != nil
        }
        guard found * 2 >= written.count else { return Verdict(sure: nil, proposed: line) }

        var sure = line, proposed = line
        // later words first, so the ranges of earlier ones hold
        for run in runs(written, read, pairs).reversed() {
            let range = written[run.written.lowerBound].range.lowerBound..<written[run.written.upperBound - 1].range.upperBound
            let original = run.read.isEmpty ? "" : String(source[read[run.read.lowerBound].range.lowerBound..<read[run.read.upperBound - 1].range.upperBound])
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            switch judge(written[run.written].map(\.text), read[run.read].map(\.text), nearby: read.map(\.text)) {
            case .fine: continue
            case .restore:
                Self.replace(range, in: &sure, with: original)
                Self.replace(range, in: &proposed, with: original)
            case .ask:
                Self.replace(range, in: &sure, with: original)
            }
        }
        let matched = pairs.compactMap(\.self)
        let place = matched.min().flatMap { low in matched.max().map { window.lowerBound + low..<window.lowerBound + $0 + 1 } }
        return Verdict(sure: sure, proposed: proposed, place: place)
    }

    //! ranges come from the untouched line, so each replacement is made by offset from its start
    private static func replace(_ range: Range<String.Index>, in text: inout String, with new: String) {
        let lower = range.lowerBound, upper = range.upperBound
        var head = text[..<lower], tail = text[upper...]
        if new.isEmpty {
            if head.last?.isWhitespace == true { head = head.dropLast() }
            if head.isEmpty { tail = tail.drop(while: \.isWhitespace) }
        }
        text = head + new + tail
    }

    private enum Judgement { case fine, restore, ask }

    private func judge(_ written: [String], _ read: [String], nearby: [String]) -> Judgement {
        if written.joined() == read.joined() { return written.count > read.count ? .restore : .fine }
        let numbers = written.filter { $0.first?.isNumber == true }
        if !numbers.isEmpty {
            // a number that stands a few words away only moved
            return numbers.allSatisfy { number in nearby.contains { isSame(number, $0) } } ? .fine : .ask
        }
        let unknown = written.filter { counts[$0] == nil && $0.count > 2 }
        guard !unknown.isEmpty else { return .fine }
        guard !read.isEmpty else { return .ask }
        guard isScanned else { return .restore }
        let isKnownWord = read.allSatisfy { counts[$0, default: 0] > 1 }
        if isKnownWord { return .restore }
        let old = read.joined(), new = written.joined()
        return Self.distance(old, new) <= max(1, min(old.count, new.count) / 3) ? .fine : .ask
    }

    //* the stretch of the file that shares the most words with the line
    private func window(for written: [Word]) -> Range<Int>? {
        guard !words.isEmpty else { return nil }
        let length = min(words.count, written.count + max(4, written.count / 3))
        var wanted = written.reduce(into: [String: Int]()) { $0[$1.text, default: 0] += 1 }
        var score = 0, best = 0, start = 0
        for end in words.indices {
            let count = wanted[words[end].text]
            if let count {
                if count > 0 { score += 1 }
                wanted[words[end].text] = count - 1
            }
            if end >= length {
                let leaving = words[end - length].text
                if let count = wanted[leaving] {
                    if count >= 0 { score -= 1 }
                    wanted[leaving] = count + 1
                }
            }
            if score > best {
                best = score
                start = max(0, end - length + 1)
            }
        }
        guard best > 0 else { return nil }
        return max(0, start - 3)..<min(words.count, start + length + 3)
    }

    private struct Run {
        var written: Range<Int>
        var read: Range<Int>
    }

    private func runs(_ written: [Word], _ read: [Word], _ pairs: [Int?]) -> [Run] {
        var runs: [Run] = []
        var index = 0
        while index < written.count {
            guard pairs[index] == nil || !isSame(written[index].text, read[pairs[index]!].text) else {
                index += 1
                continue
            }
            let start = index
            while index < written.count, pairs[index] == nil || !isSame(written[index].text, read[pairs[index]!].text) { index += 1 }
            let before = start > 0 ? pairs[start - 1].map { $0 + 1 } : nil
            let after = index < written.count ? pairs[index] : nil
            let paired = (start..<index).compactMap { pairs[$0] }
            let low = before ?? paired.min() ?? after ?? 0
            let high = after ?? paired.max().map { $0 + 1 } ?? low
            runs.append(Run(written: start..<index, read: low..<max(low, high)))
        }
        return runs
    }

    //* pairs each word with the one it was read from, where the ends of the file's stretch cost nothing to skip
    static func align(_ written: [String], with read: [String], isSame: (String, String) -> Bool) -> [Int?] {
        let (rows, columns) = (written.count, read.count)
        var cost = [[Int]](repeating: [Int](repeating: 0, count: columns + 1), count: rows + 1)
        for row in 1...rows {
            cost[row][0] = row * 2
            for column in stride(from: 1, through: columns, by: 1) {
                let change = isSame(written[row - 1], read[column - 1]) ? -1 : 2
                cost[row][column] = min(cost[row - 1][column - 1] + change, cost[row - 1][column] + 2, cost[row][column - 1] + 1)
            }
        }
        var pairs = [Int?](repeating: nil, count: rows)
        var row = rows
        var column = cost[rows].indices.min { cost[rows][$0] < cost[rows][$1] } ?? columns
        while row > 0 {
            if column > 0, cost[row][column] == cost[row - 1][column - 1] + (isSame(written[row - 1], read[column - 1]) ? -1 : 2) {
                pairs[row - 1] = column - 1
                row -= 1
                column -= 1
            } else if cost[row][column] == cost[row - 1][column] + 2 || column == 0 {
                row -= 1
            } else {
                column -= 1
            }
        }
        return pairs
    }

    static func distance(_ lhs: String, _ rhs: String) -> Int {
        let (left, right) = (Array(lhs), Array(rhs))
        var row = Array(0...right.count)
        for (i, letter) in left.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, other) in right.enumerated() {
                let next = min(row[j] + 1, row[j + 1] + 1, corner + (letter == other ? 0 : 1))
                corner = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[right.count]
    }

    // MARK: - Checking a recipe

    func hasNumber(_ number: Int) -> Bool { counts["\(number)"] != nil }

    //* a recipe that holds only what the file backs up, and the changes that wait for a review
    func review(_ copy: GeneratedRecipe) -> (recipe: GeneratedRecipe, changes: [RecipeEditAppliedChange]) {
        var recipe = copy
        var changes: [RecipeEditAppliedChange] = []

        recipe.title = verdict(on: copy.title).proposed
        if ModelText.isPlaceholder(copy.summary) {
            recipe.summary = ""
        } else {
            let verdict = verdict(on: copy.summary)
            recipe.summary = verdict.sure ?? ""
            if recipe.summary != verdict.proposed {
                changes.append(RecipeEditAppliedChange(section: .summary, before: recipe.summary, after: verdict.proposed))
            }
        }

        func check(_ lines: [String], _ section: RecipeEditSection) -> (kept: [String], places: [Range<Int>?]) {
            var kept: [String] = []
            var places: [Range<Int>?] = []
            var additions: [RecipeEditAppliedChange] = []
            for line in lines {
                let verdict = verdict(on: line)
                guard let sure = verdict.sure, !Self.words(in: sure).isEmpty else {
                    additions.append(RecipeEditAppliedChange(section: section, index: kept.count, after: verdict.proposed))
                    continue
                }
                if sure != verdict.proposed {
                    changes.append(RecipeEditAppliedChange(section: section, index: kept.count, before: sure, after: verdict.proposed))
                }
                kept.append(sure)
                places.append(verdict.place)
            }
            changes += additions
            return (kept, places)
        }

        let (ingredients, places) = check(copy.markdownIngredientLines, .ingredients)
        let entries = Dictionary(copy.ingredientEntries.map { ($0.displayLine, $0) }, uniquingKeysWith: { first, _ in first })
        recipe.applyStructuredIngredientEntries(ingredients.map { entries[$0] ?? .fromIngredientLine($0) })
        changes += skipped(places)
        recipe.steps = check(copy.steps, .steps).kept
        recipe.tips = check(copy.tips.filter { !ModelText.isPlaceholder($0) }, .tips).kept
        recipe.extras = copy.extras.filter { verdict(on: $0).sure != nil }

        // nutrition the file doesn't give is left for the app to work out
        if let macros = copy.macros {
            let numbers = [macros.calories, macros.proteinGrams, macros.carbsGrams, macros.fatGrams].compactMap(\.self)
            let isGiven = numbers.count > 1 && numbers.allSatisfy(hasNumber)
            recipe.macros = isGiven ? macros : RecipeMacros()
            recipe.macros?.servings = macros.servings.flatMap { hasNumber($0) || isSpelledOut($0) ? $0 : nil }
        }
        if recipe.macros?.servings == nil, let count = Self.servings(in: lines) {
            recipe.macros = recipe.macros ?? RecipeMacros()
            recipe.macros?.servings = count
        }
        // the page drops a line it can't show, so its text decides which index a change has
        changes = changes.map { change in
            var change = change
            if change.section == .ingredients, let before = change.before {
                change.index = recipe.ingredientEntries.firstIndex { $0.displayLine == GeneratedIngredient.fromIngredientLine(before).displayLine }
                change.before = change.index.map { recipe.ingredientEntries[$0].displayLine }
            }
            return change
        }.filter { $0.section != .ingredients || $0.before != nil || $0.after != nil && $0.index != nil }
        return (recipe, changes)
    }

    private func isSpelledOut(_ count: Int) -> Bool {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: count as NSNumber).map { counts[$0] != nil } ?? false
    }

    private static let servingCounts = [
        ModelPattern(#"(?<!per )\b(?:serves|servings?|yields?|makes|portions?|porciones|porzioni|portionen|porções)\W{0,4}(?:about\s+)?(\d{1,2})\b(?![./½¼¾]|\s*(?:g|oz|cups?|min))"#),
        ModelPattern(#"\b(\d{1,2})\s*(?:(?:to|-|–)\s*\d{1,2}\s*)?(?:generous\s+|large\s+)?(?:servings|portions|personas|personnes|personen|persone|pessoas|porciones|porzioni|porções|人分|人份|인분)"#)
    ]

    static func servings(in lines: [String]) -> Int? {
        for line in lines where line.count < 120 {
            if let count = servingCounts.lazy.compactMap({ $0.groups(in: line)?[1].flatMap(Int.init) }).first, count > 0 { return count }
        }
        return nil
    }

    //* ingredient lines of the file, between the first and the last the model copied, that it left out
    private func skipped(_ places: [Range<Int>?]) -> [RecipeEditAppliedChange] {
        let known = places.compactMap(\.self)
        guard let first = known.map(\.lowerBound).min(), let last = known.map(\.upperBound).max() else { return [] }
        var isCopied = Set<Int>()
        for place in known { isCopied.formUnion(place.map { lineOfWord[$0] }) }
        return (lineOfWord[first]...lineOfWord[last - 1]).compactMap { index in
            guard !isCopied.contains(index), let entry = Self.ingredient(in: lines[index]) else { return nil }
            let position = places.count { place in place.map { lineOfWord[$0.lowerBound] < index } ?? false }
            return RecipeEditAppliedChange(section: .ingredients, index: position, after: entry.displayLine, ingredientEntry: entry)
        }
    }

    private static let sentence = ModelPattern(#"[.!?]\s*$|[.!?]\s+\p{Lu}"#, options: [])
    private static let details = ModelPattern(#"^\W*[\d½¼¾⅓⅔⅛ ./-]+\s*(?:min|hours?|hrs?|servings?|ratings?|reviews?|cal|kcal|people|x\b)"#)

    static func ingredient(in line: String) -> GeneratedIngredient? {
        let text = RecipeLineReader.unmarked(line)
        guard text.count < 90, !sentence.matches(text), !details.matches(text) else { return nil }
        let entry = GeneratedIngredient.fromIngredientLine(text)
        guard entry.quantity?.contains(where: { $0.isNumber || vulgar[$0] != nil }) == true, entry.name.contains(where: \.isLetter) else { return nil }
        return entry
    }

    // MARK: - Filled gaps

    //* true when the steps never get to a good part of the ingredients, as on the first of two pages
    static func stopsEarly(_ recipe: GeneratedRecipe) -> Bool {
        let steps = Set(recipe.steps.flatMap(IngredientNameKey.words))
        let unused = recipe.ingredientEntries.count { Set(IngredientNameKey.words($0.name)).isDisjoint(with: steps) }
        return unused >= 3 && unused * 4 >= recipe.ingredientEntries.count
    }

    //* foods the steps use and the list leaves out, among the ones the picker knows
    static func unlisted(in recipe: GeneratedRecipe) -> [String] {
        let listed = Set(recipe.ingredientEntries.flatMap { IngredientNameKey.words($0.name) })
        let steps = recipe.steps.map { " " + IngredientNameKey.words($0).joined(separator: " ") + " " }
        let foods = IngredientCategory.allCases.flatMap(IngredientCatalog.defaultOptionGroups).flatMap(\.options) + ["Vinegar"]
        return foods.filter { food in
            let words = IngredientNameKey.words(food)
            return food != "Water" && !listed.isSuperset(of: words) && steps.contains { $0.contains(" " + words.joined(separator: " ") + " ") }
        }
    }

    //* the missing lines the model wrote, without the ones the recipe has
    static func fills(in reply: String, for recipe: GeneratedRecipe) -> [RecipeEditAppliedChange] {
        let lines = ModelText.cleaned(reply).components(separatedBy: "\n")
        var section: RecipeEditSection?
        var changes: [RecipeEditAppliedChange] = []
        let listed = recipe.ingredientEntries.map { Set(IngredientNameKey.words($0.name)) }
        var steps = recipe.steps.map { Set(words(in: $0).map(\.text)) }
        var added = Set<String>()

        for line in lines {
            var text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("I:") { section = .ingredients } else if text.hasPrefix("P:") { section = .steps }
            if text.hasPrefix("I:") || text.hasPrefix("P:") { text = String(text.dropFirst(2)) }
            text = section == .ingredients
                ? RecipeLineReader.unnumbered(text.trimmingCharacters(in: .whitespaces), inSteps: false) : RecipeLineReader.unmarked(text)
            guard text.contains(where: \.isLetter), !ModelText.isPlaceholder(text) else { continue }

            switch section {
            case .ingredients:
                let entry = GeneratedIngredient.fromIngredientLine(RecipeLineReader.unmarked(text))
                let name = Set(IngredientNameKey.words(entry.name))
                guard !name.isEmpty, added.insert(IngredientNameKey.key(entry.name)).inserted else { continue }
                if let index = listed.firstIndex(where: { $0.isSubset(of: name) || name.isSubset(of: $0) }) {
                    let old = recipe.ingredientEntries[index]
                    guard old.quantity == nil, entry.quantity != nil, listed[index] == name else { continue }
                    changes.append(RecipeEditAppliedChange(
                        section: .ingredients, index: index, before: old.displayLine, after: entry.displayLine, ingredientEntry: entry
                    ))
                } else {
                    changes.append(RecipeEditAppliedChange(
                        section: .ingredients, index: recipe.ingredientEntries.count, after: entry.displayLine, ingredientEntry: entry
                    ))
                }
            case .steps:
                let step = Set(words(in: text).map(\.text))
                guard !steps.contains(where: { $0.intersection(step).count * 5 >= min($0.count, step.count) * 4 }) else { continue }
                steps.append(step)
                changes.append(RecipeEditAppliedChange(section: .steps, index: recipe.steps.count, after: text))
            default: continue
            }
        }
        return changes
    }
}
