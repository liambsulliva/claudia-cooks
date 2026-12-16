//
//  RecipeEditPrompt.swift
//  claudia-cooks
//

import Foundation

//* what the local model reads before an edit: the rules, edits of an example recipe as turns of the same chat, then the recipe
enum RecipeEditPrompt {
    struct Turn: Equatable, Sendable {
        let request: String
        let reply: String
    }

    static func rules(language: RecipeGenerationLanguage, measurementSystem: CookingMeasurementSystem?) -> String {
        var lines = [
            language.promptOpening,
            """
            You edit recipes. Reply with edit lines only, one for each line that changes, and never with a sentence or the whole recipe.
            A label such as I2 or P3 means that line of the recipe as shown, even after an add or a remove, and it gets one edit line at most. An add goes right after the line it names.
            When a food is swapped or removed, edit every line listed for it, from the title to the tips.
            When the number of servings changes, reply with set servings. When the units change, reply with set units. The app works out the new amounts, so never write them yourself.
            Answer a vague request with two or three small improvements.
            """
        ]
        if let measurementSystem {
            lines.append("Write a new amount in \(measurementSystem == .metric ? "metric" : "US customary") units.")
        }
        lines.append(language.editLineReminder)
        return lines.joined(separator: "\n")
    }

    //! none of these requests is in scripts/sample-model/edit-sets.json, which times and scores the prompt
    static func examples(includeMacros: Bool) -> [Turn] {
        let nutrition = includeMacros ? "\nN: 1 servings, 420 kcal, 29 P, 8 C, 30 F" : "\nN: 1 servings"
        let swapped = includeMacros ? "\nset N: 1 servings, 340 kcal, 21 P, 9 C, 25 F" : ""
        let recipe = """
        T: Ham and Pea Omelette
        S: A soft omelette filled with ham and sweet peas.
        I1: 3 | eggs | beaten
        I2: 2 oz | ham | diced
        I3: 1/4 cup | peas
        I4: 1 tbsp | butter
        P1: Brown the ham in butter over medium heat.
        P2: Pour in the eggs and stir until nearly set.
        P3: Scatter over the ham and peas, then fold and serve.
        K1: Dice the ham small so the omelette folds.\(nutrition)

        Lines that name each food:
        eggs: I1 P2
        ham: T S I2 P1 P3 K1
        peas: T S I3 P3
        butter: I4 P1
        """
        let again = "The omelette as first shown."
        return [
            Turn(request: self.request("mushrooms instead of ham", recipe: recipe), reply: """
            set T: Mushroom and Pea Omelette
            set S: A soft omelette filled with mushrooms and sweet peas.
            replace I2: 2 oz | mushrooms | sliced
            replace P1: Brown the mushrooms in butter over medium heat.
            replace P3: Scatter over the mushrooms and peas, then fold and serve.
            replace K1: Slice the mushrooms thin so the omelette folds.\(swapped)
            """),
            Turn(request: self.request("I'm out of peas", recipe: again), reply: """
            set T: Ham Omelette
            set S: A soft omelette filled with ham.
            remove I3
            replace P3: Scatter over the ham, then fold and serve.
            """),
            Turn(request: self.request("there are 3 of us", recipe: again), reply: "set servings: 3"),
            Turn(request: self.request("I only have a metric scale", recipe: again), reply: "set units: metric"),
            Turn(request: self.request("put chives in, and how do I store it?", recipe: again), reply: """
            add I3: 1 tbsp | chives | chopped
            replace P3: Scatter over the ham, peas and chives, then fold.
            add P3: Slide it onto a warm plate and serve.
            set X: Storage: Best eaten right away.
            """),
            Turn(request: self.request("surprise me", recipe: again), reply: """
            replace P1: Brown the ham in butter over medium heat until crisp at the edges.
            add K1: Finish with a pinch of flaky salt.
            """)
        ]
    }

    static func request(_ edit: String, recipe: String) -> String {
        "\(recipe)\n\nEdit request: \(edit)"
    }

    //* the recipe with each line under the label an edit calls it by, then the labels of the lines that name each food, so the model has nothing to count or look for
    static func shown(_ recipe: GeneratedRecipe) -> String {
        let lines = RecipeEditReply.labelled(recipe).components(separatedBy: "\n")
        let foods = recipe.ingredientEntries.map(\.name).filter { !$0.isEmpty }
        let index = foods.enumerated().compactMap { offset, food -> String? in
            guard !foods[..<offset].contains(food) else { return nil }
            let others = Set(foods.filter { $0 != food }.flatMap { words(in: $0).count == 1 ? words(in: $0).map(stem) : [] })
            let labels = lines.compactMap { line -> String? in
                guard let colon = line.firstIndex(of: ":") else { return nil }
                let label = String(line[..<colon])
                guard label != "N" else { return nil }
                return names(food, in: String(line[colon...]), isIngredient: label.hasPrefix("I"), apartFrom: others) ? label : nil
            }
            return "\(food): \(labels.joined(separator: " "))"
        }
        return (lines + ["", "Lines that name each food:"] + index).joined(separator: "\n")
    }

    // MARK: - Finding a food

    private static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter }.map(String.init)
    }

    private static func stem(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s") else { return word }
        return String(word.dropLast(word.hasSuffix("oes") ? 2 : 1))
    }

    //* "chicken broth" is found by "broth", since "chicken" alone means the chicken where the recipe lists one
    private static func names(_ food: String, in line: String, isIngredient: Bool, apartFrom others: Set<String>) -> Bool {
        if line.localizedCaseInsensitiveContains(food) { return true }
        let phrase = words(in: String(food.prefix { !",(（、".contains($0) }))
        let stems = phrase.map(stem)
        let written = words(in: line).map(stem)
        guard !isIngredient else { return !stems.isEmpty && stems.allSatisfy(written.contains) }
        return stems.contains { stem in
            (stems.count == 1 || stem.count > 3 && !others.contains(stem)) && written.contains(stem)
        }
    }
}
