//
//  RecipeEditLeftovers.swift
//  claudia-cooks
//

import Foundation

//* the lines an edit left behind: ones that still name a food it took out, and foods still listed that its steps stopped using
struct RecipeEditLeftovers: Equatable, Sendable {
    private(set) var foods: [String] = []
    //* the lines that name those foods, each under its label in the edited recipe
    private(set) var naming: [String] = []
    private(set) var unused: [String] = []

    //* nil when nothing was left behind, or when so many foods changed that the edit wrote another recipe
    init?(before: GeneratedRecipe, after: GeneratedRecipe) {
        let old = Self.listed(in: before), new = Self.listed(in: after)
        let removed = old.filter { food in !new.contains { $0.words == food.words } }
        guard !removed.isEmpty, removed.count <= max(3, old.count / 2) else { return nil }
        let added = new.filter { food in !old.contains { $0.words == food.words } }
        let kept = new.filter { food in old.contains { $0.words == food.words } }

        let lines = RecipeEditReply.labelled(after).components(separatedBy: "\n").filter { !$0.hasPrefix("N") }
        var found = Set<String>()
        for food in removed {
            guard let mention = Mention(of: food, kept: kept, added: added) else { continue }
            let named = lines.filter { mention.isFound(in: Self.text(of: $0)) }
            guard !named.isEmpty else { continue }
            foods.append(food.name)
            found.formUnion(named)
        }
        naming = lines.filter(found.contains)

        for food in kept {
            guard let mention = Mention(of: food, kept: kept.filter { $0.words != food.words }, added: added),
                  before.steps.contains(where: mention.isFound), !after.steps.contains(where: mention.isFound) else { continue }
            unused += lines.filter { line in
                line.hasPrefix("I") && !found.contains(line) && Self.name(in: line).map { IngredientNameKey.words($0) == food.words } == true
            }
        }
        guard !naming.isEmpty || !unused.isEmpty else { return nil }
    }

    //* the one follow-up the model gets, which it can turn down
    func request(asking reply: String) -> String {
        var parts: [String] = []
        if !naming.isEmpty {
            parts.append("That edit took out \(foods.joined(separator: ", ")), but these lines still name it:\n" + naming.joined(separator: "\n"))
        }
        if !unused.isEmpty {
            parts.append("The steps stopped using these ingredients, but they are still listed:\n" + unused.joined(separator: "\n"))
        }
        return (parts + [reply]).joined(separator: "\n\n")
    }

    static let lineReply =
        "The labels count the recipe as it is now. Reply with one edit line for each of these lines that the request should change, and leave every other line alone. Reply keep if they should all stay."
    static let toolReply =
        "The labels count the recipe as it is now. Call one replace or remove tool for each of these lines that the request should change, and leave every other line alone. Reply keep if they should all stay."

    //* the calls that change one of these lines, so the follow-up can't touch the rest of the recipe
    func answering(_ calls: [RecipeEditToolCall]) -> [RecipeEditToolCall] {
        let labels = Set((naming + unused).map { String($0.prefix { $0 != ":" }) })
        return calls.filter { call in
            let name = call.name.lowercased().filter(\.isLetter)
            guard !name.hasPrefix("add") else { return false }
            let index = call.arguments.index.map(String.init) ?? ""
            if name.hasSuffix("title") { return labels.contains("T") }
            if name.hasSuffix("summary") { return labels.contains("S") }
            if name.hasSuffix("ingredient") { return labels.contains("I" + index) }
            if name.hasSuffix("step") { return labels.contains("P" + index) }
            if name.hasSuffix("tip") { return labels.contains("K" + index) }
            return (name.hasSuffix("section") || name.hasSuffix("layers")) && labels.contains { $0.hasPrefix("X") }
        }
    }

    // MARK: - Finding a food

    private struct Food {
        let name: String
        let words: [String]
    }

    private static func listed(in recipe: GeneratedRecipe) -> [Food] {
        var recipe = recipe
        if recipe.ingredientEntries.isEmpty { recipe.syncEntriesFromIngredients() }
        return recipe.ingredientEntries.compactMap { entry in
            let name = String(entry.name.prefix { !",(（、".contains($0) }).trimmingCharacters(in: .whitespaces)
            let words = IngredientNameKey.words(name)
            return words.isEmpty ? nil : Food(name: name, words: words)
        }
    }

    private static func text(of line: String) -> String {
        line.firstIndex(of: ":").map { String(line[line.index(after: $0)...]) } ?? line
    }

    private static func name(in line: String) -> String? {
        let cells = text(of: line).components(separatedBy: "|")
        return (cells.count > 1 ? cells[1] : cells[0]).prefix { !",(（、".contains($0) }.trimmingCharacters(in: .whitespaces)
    }

    //* the words that mean one food and no other in the recipe
    private struct Mention {
        private let name: String
        private let phrase: [String]
        private let words: Set<String>
        //* other foods that end in the same word, as bell pepper does when the pepper goes
        private let others: [[String]]
        private let isUnspaced: Bool

        init?(of food: Food, kept: [Food], added: [Food]) {
            name = food.name
            isUnspaced = food.name.unicodeScalars.contains { (0x0E00...0x0EFF).contains($0.value) || (0x2E80...0x9FFF).contains($0.value) }
            phrase = food.words
            var words = Set(food.words).subtracting(added.flatMap(\.words))
            guard !words.isEmpty else { return nil }
            if food.words.count > 1 {
                words.subtract(kept.compactMap(\.words.last))
                words.subtract(Self.shared)
                words = words.filter { $0.count > 2 }
            }
            self.words = words
            others = (kept + added).map(\.words).filter { $0.count > 1 && words.contains($0.last ?? "") }
        }

        func isFound(in text: String) -> Bool {
            if isUnspaced { return text.contains(name) }
            var written = IngredientNameKey.words(text)
            for other in others {
                while let start = written.indices.first(where: { written[$0...].starts(with: other) }) {
                    written.removeSubrange(start..<start + other.count)
                }
            }
            return written.contains(where: words.contains) || written.indices.contains { written[$0...].starts(with: phrase) }
        }

        //* words that go with many foods, so one of them alone names none
        private static let shared: Set<String> = [
            "fresh", "dried", "dry", "ground", "whole", "large", "small", "medium", "extra", "virgin", "all", "purpose", "low", "sodium", "unsalted", "salted",
            "white", "red", "green", "black", "yellow", "brown", "dark", "light", "hot", "sweet", "baby", "raw", "cooked", "frozen", "canned",
            "sauce", "juice", "powder", "paste", "seed", "leaf", "flake", "zest", "clove", "water", "and", "the", "for", "with"
        ]
    }
}
