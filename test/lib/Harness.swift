import Foundation
@testable import ClaudiaCore

//* gathers every failure of a script before it exits, so one run shows them all
enum Check {
    private(set) static var count = 0
    private(set) static var failures: [String] = []

    static func equal<Value: Equatable>(_ value: Value, _ expected: Value, _ what: String) {
        count += 1
        if value != expected { failures.append("\(what)\n      gave     \(value)\n      expected \(expected)") }
    }

    static func that(_ condition: Bool, _ what: @autoclosure () -> String) {
        count += 1
        if !condition { failures.append(what()) }
    }

    static func finish(_ what: String) -> Never {
        for failure in failures.prefix(40) { print("FAIL  \(failure)") }
        print(failures.isEmpty ? "\(what): \(count) checks pass" : "\(what): \(failures.count) of \(count) checks fail")
        exit(failures.isEmpty ? 0 : 1)
    }
}

//* one line per part, so a whole recipe compares as text
func outline(_ recipe: GeneratedRecipe?) -> String {
    guard let recipe else { return "nothing" }
    let entries = recipe.ingredientEntries.map { [$0.quantity ?? "", $0.name, $0.variant ?? ""].joined(separator: "|") }
    let macros = recipe.macros.map { macros in
        [macros.servings, macros.calories, macros.proteinGrams, macros.carbsGrams, macros.fatGrams]
            .map { $0.map(String.init) ?? "-" }.joined(separator: "/")
    }
    return ["title: \(recipe.title)", "summary: \(recipe.summary)", "ingredients: \(entries)", "steps: \(recipe.steps)",
            "tips: \(recipe.tips)", "extras: \(recipe.extras)", "macros: \(macros ?? "none")"].joined(separator: "\n        ")
}

//* a sentence for each call, such as "replace_step 2 Stir"
func outline(_ calls: [RecipeEditToolCall]) -> [String] {
    calls.map { call in
        [call.name, call.arguments.index.map(String.init), call.arguments.to ?? call.arguments.text ?? call.arguments.value ?? call.arguments.title]
            .compactMap { $0 }.joined(separator: " ")
    }
}
