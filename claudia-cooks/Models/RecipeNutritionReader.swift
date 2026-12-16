//
//  RecipeNutritionReader.swift
//  claudia-cooks
//

import Foundation

//* reads nutrition from a sentence, a list or a table, with each number beside its label on either side
nonisolated enum RecipeNutritionReader {
    private enum Field {
        case servings, calories, protein, carbs, fat
        //* fiber, sodium and the rest, whose numbers must not land in the five
        case other
    }

    private enum Token {
        case number(Int, low: Int)
        case label(Field, opens: Bool)
        case stop
    }

    private static let perServing = ModelPattern(
        #"[(\[]?\b(?:per|each|a|by|por|par|pro|per)\s+(?:serving|portion|porci[oó]n|ración|portion|porzione|porção|portie)s?\b[)\]]?|1食あたり|1인분당|每份"#
    )
    private static let unitNote = ModelPattern(#"[(\[]\s*(?:g|grams?|kcal|cal)\s*[)\]]"#)
    private static let ignoredNumber = ModelPattern(#"[(\[]?\d+(?:[.,]\d+)?\s*(?:%|kj\b|mg\b|mcg\b|µg\b|milligrams?\b)(?:\s*(?:dv|daily value|rda))?[)\]]?"#)
    private static let servingWords = #"servings?|serves|yields?|makes|portions?|people|persons|raciones|porciones|porción|porzioni|porções|portionen|personen|porties|人前|人分|인분|份(?:数|量)?|\#(RecipeLanguageWords.servings)"#
    private static let servingCount = ModelPattern(
        #"^(?:(?:\#(servingWords))\s*[:：]?\s*\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?(?:\s*(?:\#(servingWords)))?|\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?\s*(?:\#(servingWords)))\s*[.。]?$"#
    )
    private static let token = ModelPattern(
        #"(\d{1,3}(?:[,.]\d{3})+(?!\d)|\d+(?:[.,]\d+)?)(?:\s*(?:-|–|—|to|~)\s*(\d+(?:[.,]\d+)?))?(?:\s*(?:g|gr|grams?|gramos|grammes?|グラム|그램|克)(?![\p{L}]))?"#
            + #"|(vitamins?\s+[a-k]\d{0,2}\b|(?:saturated|sat\.?|trans|unsaturated)\s*fats?|of which \w+|(?:dietary\s+)?fib(?:er|re)|(?:added\s+)?sugars?|sodium|salt|cholesterol|potassium|iron|calcium|ballaststoffe|fibra|fibres|azúcar(?:es)?|zucker|食物繊維|食塩|나트륨|당류|钠|糖)"#
            + #"|(\#(servingWords))"#
            + #"|(kcals?|calories?|calor[ií]as?|kalorien|calorie[ëe]n|energy|energie|energ[ií]a|cals?\b|大卡|千卡|カロリー|エネルギー|칼로리|열량|热量|卡路里|\#(RecipeLanguageWords.calories))"#
            + #"|(prote[ií]nas?|proteins?|prot[ée]ines?|proteine|eiwei(?:ß|ss|tten)|eiwit(?:ten)?|prot\b\.?|タンパク質|たんぱく質|단백질|蛋白质|蛋白質|\#(RecipeLanguageWords.protein)|(?<![\p{L}])p(?![\p{L}]))"#
            + #"|((?:total\s+|net\s+)?carb(?:ohydrate)?s?|carbohidratos|hidratos(?: de carbono)?|carboidrat[oi]s?|glucides|kohlenhydrate|koolhydraten|炭水化物|탄수화물|碳水(?:化合物)?|\#(RecipeLanguageWords.carbs)|(?<![\p{L}])c(?![\p{L}]))"#
            + #"|((?:total\s+)?fats?|grasas?|lipides|fett(?:e)?|grassi|gorduras?|vet(?:ten)?|脂質|지방|脂肪|\#(RecipeLanguageWords.fat)|(?<![\p{L}])f(?![\p{L}]))"#
            + #"|([,;\n•·()]|[.。](?=\s|$))"#
    )

    private static let openingCount = ModelPattern(#"^\s*(\d{1,2})\s+(\p{L}[^\d,;|•·()]{1,30}?)\s*(?:\([^()]*\)\s*)?(?:[,;|•·]|\.\s)\s*(.+)$"#)

    //* a bare number counts the servings, unless the line may be about something else
    static func read(_ raw: String, countsBareNumber: Bool = true) -> RecipeMacros? {
        var text = perServing.replacing(in: raw.lowercased(), with: " ")
        text = unitNote.replacing(in: text, with: " ")
        text = ignoredNumber.replacing(in: text, with: " ")
            .replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: "、", with: ",")

        // a count of anything serves that many when the rest holds all four numbers, so "8 fatias" is not 8 g of fat
        if let groups = openingCount.groups(in: text), let count = groups[1].flatMap({ Int($0) }), count > 0, let name = groups[2], let rest = groups[3],
           !tokens(in: name).contains(where: { if case .label(.other, _) = $0 { true } else { false } }),
           var found = read(rest, countsBareNumber: false), found.servings == nil,
           found.calories != nil, found.proteinGrams != nil, found.carbsGrams != nil, found.fatGrams != nil {
            found.servings = count
            return found
        }

        var macros = RecipeMacros()
        // a table names its columns in one row and fills them in the next
        var columns: [Field] = []
        var unnamed: [Int] = []
        var hasLabel = false

        for segment in segments(of: tokens(in: text)) {
            let labels = segment.compactMap { if case .label(let field, _) = $0 { field } else { nil } }
            let numbers = segment.compactMap { token -> (Int, Int)? in if case .number(let value, let low) = token { (value, low) } else { nil } }
            hasLabel = hasLabel || !labels.isEmpty
            if numbers.isEmpty {
                columns = columns.isEmpty || labels.count > 1 ? labels : columns + labels
                continue
            }
            if labels.filter({ $0 != .calories }).isEmpty, numbers.count == columns.count, columns.count > 1 {
                for (field, number) in zip(columns, numbers) { set(field, number, in: &macros) }
                columns = []
                continue
            }
            if labels.isEmpty {
                if columns.count == 1, numbers.count == 1 { set(columns[0], numbers[0], in: &macros) } else { unnamed += numbers.map(\.1) }
                columns = []
                continue
            }
            columns = []

            var pendingLabel: Field?
            var pendingNumber: (Int, Int)?
            var opensWithLabel = false
            if case .label? = segment.first { opensWithLabel = true }
            for token in segment {
                switch token {
                case .number(let value, let low):
                    if let field = pendingLabel {
                        set(field, (value, low), in: &macros)
                        pendingLabel = nil
                    } else {
                        if let lone = pendingNumber { unnamed.append(lone.1) }
                        pendingNumber = (value, low)
                    }
                case .label(let field, let opens):
                    if let number = pendingNumber, !opens {
                        set(field, number, in: &macros)
                        pendingNumber = nil
                    } else if opens || opensWithLabel || pendingLabel == nil {
                        pendingLabel = field
                    }
                case .stop: break
                }
            }
            if let lone = pendingNumber { unnamed.append(lone.1) }
        }

        // five bare numbers come in the order the prompt asks for, and one before any label counts the servings
        if !hasLabel, unnamed.count == 5 {
            macros = RecipeMacros(
                servings: unnamed[0], calories: unnamed[1], proteinGrams: unnamed[2], carbsGrams: unnamed[3], fatGrams: unnamed[4]
            )
        } else if countsBareNumber, macros.servings == nil, let first = unnamed.first, (1...24).contains(first) {
            macros.servings = first
        }
        return macros.hasAnyContent ? macros : nil
    }

    //* whether a whole line only counts the servings, as "2 servings" and "Serves 4" do
    static func isServingCount(_ line: String) -> Bool { servingCount.matches(line.trimmingCharacters(in: .whitespaces)) }

    //* the numbers of a nutrition line a model wrote as a section or a list item, as in "X: N: 2 servings", or nil for any other text
    static func misplaced(in raw: String) -> String? {
        let text = ModelText.withoutEmphasis(raw.trimmingCharacters(in: .whitespaces))
        if isServingCount(text) { return text }
        guard let label = RecipeFieldLabel.match(text, isHeading: false), label.field == .nutrition else { return nil }
        let isMarker = text.lowercased().hasPrefix("n") && text.dropFirst().first?.isLetter != true
        if label.value.isEmpty { return isMarker ? "" : nil }
        return read(label.value, countsBareNumber: isMarker).map { _ in label.value }
    }

    //* the first number in the text, rounded, with the middle of a range or its low end
    static func number(in text: String, isCount: Bool = false) -> Int? {
        for token in tokens(in: text.lowercased()) {
            if case .number(let value, let low) = token { return isCount ? low : value }
        }
        return nil
    }

    private static func set(_ field: Field, _ number: (Int, Int), in macros: inout RecipeMacros) {
        switch field {
        // a recipe that serves 4 to 6 is scaled from the smaller count, which its amounts cover
        case .servings: macros.servings = macros.servings ?? (number.1 > 0 ? number.1 : nil)
        case .calories: macros.calories = macros.calories ?? number.0
        case .protein: macros.proteinGrams = macros.proteinGrams ?? number.0
        case .carbs: macros.carbsGrams = macros.carbsGrams ?? number.0
        case .fat: macros.fatGrams = macros.fatGrams ?? number.0
        case .other: break
        }
    }

    private static func segments(of tokens: [Token]) -> [[Token]] {
        tokens.split { if case .stop = $0 { true } else { false } }.map(Array.init)
    }

    private static func tokens(in text: String) -> [Token] {
        token.allGroups(in: text).compactMap { groups in
            if let written = groups.texts[1] {
                guard let low = value(written) else { return nil }
                let high = groups.texts[2].flatMap(value) ?? low
                return .number(Int(((low + high) / 2).rounded()), low: Int(low.rounded()))
            }
            if groups.texts[9] != nil { return .stop }
            let fields: [Field] = [.other, .servings, .calories, .protein, .carbs, .fat]
            guard let index = (3...8).first(where: { groups.texts[$0] != nil }) else { return nil }
            // "protein: 38" reads forward whatever came before it
            let after = text[groups.range.upperBound...].drop { $0 == " " || $0 == "*" }.first
            let next = text[groups.range.upperBound...].first
            return .label(fields[index - 3], opens: after == ":" || after == "=" || next?.isNumber == true)
        }
    }

    private static func value(_ text: String) -> Double? {
        // 1,234 and 1.234 are both a thousand and some when three digits follow
        let isGrouped = text.count > 4 && text.dropLast(3).last.map { ",.".contains($0) } == true
        return Double(isGrouped ? text.filter(\.isNumber) : text.replacingOccurrences(of: ",", with: ".")).flatMap { $0 < 1_000_000 ? $0 : nil }
    }
}
