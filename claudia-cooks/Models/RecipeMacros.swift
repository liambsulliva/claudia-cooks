//
//  RecipeMacros.swift
//  claudia-cooks
//

import Foundation

struct RecipeMacros: Codable, Equatable, Sendable {
    var servings: Int?
    var calories: Int?
    var proteinGrams: Int?
    var carbsGrams: Int?
    var fatGrams: Int?
    //* nutrition lines for anything else, such as Fiber: 5 g
    var others: [String] = []

    enum CodingKeys: String, CodingKey {
        case servings
        case calories
        case proteinGrams = "protein_g"
        case carbsGrams = "carbs_g"
        case fatGrams = "fat_g"
        case protein
        case carbs
        case fat
        case others
    }

    init(
        servings: Int? = nil,
        calories: Int? = nil,
        proteinGrams: Int? = nil,
        carbsGrams: Int? = nil,
        fatGrams: Int? = nil,
        others: [String] = []
    ) {
        self.servings = servings
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.others = others
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        servings = Self.decodeInt(from: container, forKey: .servings)
        calories = Self.decodeInt(from: container, forKey: .calories)
        proteinGrams = Self.decodeInt(from: container, forKey: .proteinGrams)
            ?? Self.decodeInt(from: container, forKey: .protein)
        carbsGrams = Self.decodeInt(from: container, forKey: .carbsGrams)
            ?? Self.decodeInt(from: container, forKey: .carbs)
        fatGrams = Self.decodeInt(from: container, forKey: .fatGrams)
            ?? Self.decodeInt(from: container, forKey: .fat)
        others = (try? container.decode([String].self, forKey: .others)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(servings, forKey: .servings)
        try container.encodeIfPresent(calories, forKey: .calories)
        try container.encodeIfPresent(proteinGrams, forKey: .proteinGrams)
        try container.encodeIfPresent(carbsGrams, forKey: .carbsGrams)
        try container.encodeIfPresent(fatGrams, forKey: .fatGrams)
        if !others.isEmpty { try container.encode(others, forKey: .others) }
    }

    var hasAnyContent: Bool {
        servings != nil
            || calories != nil
            || proteinGrams != nil
            || carbsGrams != nil
            || fatGrams != nil
            || !others.isEmpty
    }

    var hasMinimumContent: Bool {
        guard let servings, servings > 0,
              let calories, calories > 0,
              let proteinGrams, proteinGrams >= 0,
              let carbsGrams, carbsGrams >= 0,
              let fatGrams, fatGrams >= 0 else {
            return false
        }

        return true
    }

    //* whether there is anything to show beside the serving count
    var hasNutrition: Bool {
        calories != nil || proteinGrams != nil || carbsGrams != nil || fatGrams != nil
    }

    var markdownLines: [String] {
        var lines: [String] = []

        if let servings {
            lines.append("Servings: \(servings)")
        }
        if let calories {
            lines.append("Calories: \(calories) kcal")
        }
        if let proteinGrams {
            lines.append("Protein: \(proteinGrams) g")
        }
        if let carbsGrams {
            lines.append("Carbs: \(carbsGrams) g")
        }
        if let fatGrams {
            lines.append("Fat: \(fatGrams) g")
        }

        return lines + others
    }

    mutating func merge(_ other: RecipeMacros) {
        if let servings = other.servings {
            self.servings = servings
        }
        if let calories = other.calories {
            self.calories = calories
        }
        if let proteinGrams = other.proteinGrams {
            self.proteinGrams = proteinGrams
        }
        if let carbsGrams = other.carbsGrams {
            self.carbsGrams = carbsGrams
        }
        if let fatGrams = other.fatGrams {
            self.fatGrams = fatGrams
        }
        others += other.others.filter { !others.contains($0) }
    }

    private static let pieceMark = ModelPattern(#",\s+|[;•·]|[.。]\s+"#)

    //* the first number under each label counts, and a line with none of the five stays as it is
    static func parse(markdownLines lines: [String]) -> RecipeMacros? {
        var macros = RecipeMacros()

        for line in lines {
            let normalized = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty else {
                continue
            }

            let body = normalized.hasPrefix("- ")
                ? String(normalized.dropFirst(2))
                : normalized

            let separator = body.firstIndex { $0 == ":" || $0 == "：" } ?? body.startIndex
            let label = body[..<separator]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let field: WritableKeyPath<RecipeMacros, Int?>? = switch label {
            case "servings", "serves", "yield": \.servings
            case "calories", "calorie", "kcal", "energy": \.calories
            case "protein": \.proteinGrams
            case "carbs", "carbohydrates", "carb": \.carbsGrams
            case "fat", "fats": \.fatGrams
            default: nil
            }
            let before = macros
            if let field, macros[keyPath: field] == nil {
                macros[keyPath: field] = RecipeNutritionReader.number(in: String(body[separator...]), isCount: field == \.servings)
            }

            // other languages, sentences and lines with several numbers
            let read = RecipeNutritionReader.read(body, countsBareNumber: false)
            for field in [\RecipeMacros.servings, \.calories, \.proteinGrams, \.carbsGrams, \.fatGrams] where macros[keyPath: field] == nil {
                macros[keyPath: field] = read?[keyPath: field]
            }
            if macros == before {
                macros.others.append(body)
            } else if field == nil {
                let pieces = pieceMark.replacing(in: body, with: "\n").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                macros.others += pieces.filter { piece in
                    piece.contains(where: \.isLetter) && RecipeNutritionReader.read(piece, countsBareNumber: false) == nil
                }
            }
        }

        return macros.hasAnyContent ? macros : nil
    }

    //* reads a serving count from a full or servings-only N: line in Arm D output
    static func parseServings(fromLineFormat text: String) -> Int? {
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.count >= 2,
                  line.prefix(2).caseInsensitiveCompare("N:") == .orderedSame else {
                continue
            }
            if let count = RecipeNutritionReader.read(String(line.dropFirst(2)))?.servings {
                return count
            }
        }
        return nil
    }

    //* reads whichever of the five numbers an object holds, under any usual key
    static func reading(_ value: ModelValue) -> RecipeMacros? {
        guard let members = value.members else {
            return nil
        }

        func number(_ names: String..., isCount: Bool = false) -> Int? {
            for member in members where names.contains(ModelText.squashed(member.key)) {
                let held = member.value["value", "amount", "grams"] ?? member.value
                if let count = held.text.flatMap({ RecipeNutritionReader.number(in: $0, isCount: isCount) }) {
                    return count
                }
            }
            return nil
        }

        var macros = RecipeMacros()
        macros.servings = number("servings", "serves", "yield", "portions", "servingcount", "numberofservings", isCount: true)
        macros.calories = number("calories", "kcal", "cal", "energy", "caloriesperserving", "calorieskcal", "energykcal")
        macros.proteinGrams = number("proteing", "protein", "proteins", "proteingrams")
        macros.carbsGrams = number("carbsg", "carbs", "carb", "carbohydrates", "carbohydratesg", "carbohydrate", "carbsgrams", "totalcarbs")
        macros.fatGrams = number("fatg", "fat", "fats", "totalfat", "totalfatg", "fatgrams")
        return macros.hasAnyContent ? macros : nil
    }

    private static func parseInt(from text: String) -> Int? {
        RecipeNutritionReader.number(in: text)
    }

    private static func decodeInt(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }

        if let value = try? container.decode(Double.self, forKey: key) {
            return Int(value.rounded())
        }

        if let string = try? container.decode(String.self, forKey: key) {
            return parseInt(from: string)
        }

        return nil
    }
}
