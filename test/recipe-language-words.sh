#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

var failures: [String] = []
func check(_ isRight: Bool, _ what: @autoclosure () -> String) { if !isRight { failures.append(what()) } }

// every word in the lists reads as what it names
for (field, list) in RecipeLanguageWords.labels {
    for name in list.split(whereSeparator: \.isWhitespace) {
        check(RecipeFieldLabel.match("\(name):", isHeading: false)?.field == field, "label \(name) is \(String(describing: RecipeFieldLabel.match("\(name):", isHeading: false)?.field))")
    }
}
for (unit, names) in RecipeLanguageWords.units {
    for name in names {
        for line in ["2 \(name) x", "2 \(name). x", "1/2 \(name)"] {
            check(RecipeAmount.leading(line[...])?.unit?.unit == unit, "\(line) reads \(String(describing: RecipeAmount.leading(line[...])?.unit?.unit))")
        }
    }
}

// one amount line and one nutrition line per language, as a recipe writes them
let lines: [(String, String, RecipeUnit, Double, String)] = [
    ("spanish", "2 cucharadas de aceite", .tablespoon, 2, "4 porciones, 520 kcal, proteínas 38 g, carbohidratos 42 g, grasas 22 g"),
    ("french", "1,5 c. à soupe d'huile", .tablespoon, 1.5, "4 portions, 520 kcal, protéines 38 g, glucides 42 g, lipides 22 g"),
    ("german", "2 EL Öl", .tablespoon, 2, "4 Portionen, 520 kcal, Eiweiß 38 g, Kohlenhydrate 42 g, Fett 22 g"),
    ("italian", "2 cucchiai di olio", .tablespoon, 2, "4 porzioni, 520 kcal, proteine 38 g, carboidrati 42 g, grassi 22 g"),
    ("portuguese", "2 colheres de sopa de azeite", .tablespoon, 2, "4 porções, 520 kcal, proteínas 38 g, carboidratos 42 g, gorduras 22 g"),
    ("dutch", "2 eetlepels olie", .tablespoon, 2, "4 porties, 520 kcal, eiwitten 38 g, koolhydraten 42 g, vetten 22 g"),
    ("korean", "2큰술 간장", .tablespoon, 2, "4인분, 520 kcal, 단백질 38 g, 탄수화물 42 g, 지방 22 g"),
    ("japanese", "200グラム 米", .gram, 200, "4人分, 520 kcal, タンパク質 38 g, 炭水化物 42 g, 脂質 22 g"),
    ("simplifiedChinese", "2汤匙 酱油", .tablespoon, 2, "4份, 520 千卡, 蛋白质 38 克, 碳水化合物 42 克, 脂肪 22 克"),
    ("traditionalChinese", "2大匙 醬油", .tablespoon, 2, "4人份, 520 大卡, 蛋白質 38 克, 碳水化合物 42 克, 脂肪 22 克"),
    ("polish", "około 2 łyżki oliwy", .tablespoon, 2, "4 porcje, 520 kcal, białko 38 g, węglowodany 42 g, tłuszcze 22 g"),
    ("swedish", "2 msk olja", .tablespoon, 2, "4 portioner, 520 kcal, protein 38 g, kolhydrater 42 g, fett 22 g"),
    ("danish", "2 spsk olie", .tablespoon, 2, "4 portioner, 520 kcal, protein 38 g, kulhydrater 42 g, fedt 22 g"),
    ("norwegian", "2 ss olje", .tablespoon, 2, "4 porsjoner, 520 kcal, protein 38 g, karbohydrater 42 g, fett 22 g"),
    ("finnish", "2 rkl öljyä", .tablespoon, 2, "4 annosta, 520 kcal, proteiinia 38 g, hiilihydraatit 42 g, rasvaa 22 g"),
    ("czech", "1 až 3 lžíce oleje", .tablespoon, 2, "4 porce, 520 kcal, bílkoviny 38 g, sacharidy 42 g, tuky 22 g"),
    ("hungarian", "2 evőkanál olaj", .tablespoon, 2, "4 adag, 520 kcal, fehérje 38 g, szénhidrát 42 g, zsír 22 g"),
    ("romanian", "2 linguri de ulei", .tablespoon, 2, "4 porții, 520 kcal, proteine 38 g, carbohidrați 42 g, grăsimi 22 g"),
    ("greek", "2 κ.σ. ελαιόλαδο", .tablespoon, 2, "4 μερίδες, 520 kcal, πρωτεΐνες 38 g, υδατάνθρακες 42 g, λιπαρά 22 g"),
    ("turkish", "2 yemek kaşığı zeytinyağı", .tablespoon, 2, "4 porsiyon, 520 kcal, protein 38 g, karbonhidrat 42 g, yağ 22 g"),
    ("russian", "2 ст. л. масла", .tablespoon, 2, "4 порции, 520 ккал, белки 38 г, углеводы 42 г, жиры 22 г"),
    ("ukrainian", "2 ст. л. олії", .tablespoon, 2, "4 порції, 520 ккал, білки 38 г, вуглеводи 42 г, жири 22 г"),
    ("indonesian", "2 sdm minyak", .tablespoon, 2, "4 porsi, 520 kkal, protein 38 g, karbohidrat 42 g, lemak 22 g"),
    ("vietnamese", "2 muỗng canh dầu", .tablespoon, 2, "4 phần, 520 kcal, chất đạm 38 g, carbohydrat 42 g, chất béo 22 g"),
    ("thai", "2 ช้อนโต๊ะ น้ำมัน", .tablespoon, 2, "4 ที่, 520 กิโลแคลอรี่, โปรตีน 38 กรัม, คาร์โบไฮเดรต 42 กรัม, ไขมัน 22 กรัม"),
    ("hindi", "2 बड़े चम्मच तेल", .tablespoon, 2, "4 सर्विंग, 520 कैलोरी, प्रोटीन 38 ग्राम, कार्बोहाइड्रेट 42 ग्राम, वसा 22 ग्राम")
]
check(Set(RecipeGenerationLanguage.allCases.map { "\($0)" }).isSubset(of: lines.map(\.0) + ["english"]), "a language has no sample line")
for (language, line, unit, value, nutrition) in lines {
    let amount = RecipeAmount.leading(RecipeAmount.afterLead(line[...]))
    check(amount?.unit?.unit == unit && amount?.value == value, "\(language) \(line) reads \(String(describing: amount?.value)) \(String(describing: amount?.unit?.unit))")
    let macros = RecipeNutritionReader.read(nutrition)
    let found = [macros?.servings, macros?.calories, macros?.proteinGrams, macros?.carbsGrams, macros?.fatGrams]
    check(found == [4, 520, 38, 42, 22], "\(language) \(nutrition) reads \(found)")
}

// words that only start like a unit or a label in another language stay what they are
for line in ["2 eggs", "1 tin tomatoes", "2 skinless thighs", "3 carrots", "2 kkk", "2 elbows", "1 tkemali", "2 ponderosa lemons", "1 eko lemon", "3 litchis",
             "2 stalks celery", "1 steak", "2 kopi", "1 funnel cake", "2 sdmx", "5 гранатов", "2 лука", "3 см", "2 ссылки"] {
    check(RecipeAmount.leading(line[...])?.unit.map { $0.unit.isLength } ?? true, "\(line) has a unit")
}

// the amount and the food of lines where a word means one thing in one language and another in the next
for (line, amount, name) in [
    ("1 bundt cake", "1", "bundt cake"), ("1 bundt persille", "1 bundt", "persille"), ("2 fed hvidløg", "2 fed", "hvidløg"), ("1 fed chicken", "1", "fed chicken"),
    ("2 buah naga", "2", "buah naga"), ("2 buah tomat", "2 buah", "tomat"), ("2 củ cải", "2", "củ cải"), ("2 củ hành", "2 củ", "hành"), ("1 trái cây", "1", "trái cây"),
    ("2 lb ribs", "2 lb", "ribs"), ("2 tbsp conserve", "2 tbsp", "conserve"), ("200 g fillets", "200 g", "fillets"), ("2 tbsp apricot conserve", "2 tbsp", "apricot conserve"),
    ("2 conserve ton", "2 conserve", "ton"), ("5 cloves", nil, "5 cloves"), ("2 plaster ham", "2 plaster", "ham"), ("3 cans beans", "3 cans", "beans"),
    ("2 tatlı kaşığı tuz", "2", "tatlı kaşığı tuz"), ("1 до 2 ст. л. масла", "1 до 2 ст. л.", "масла"), ("1 eller 2 løk", "1 eller 2", "løk"),
    ("4 pork chops", "4", "pork chops"), ("2 eggs", "2", "eggs"), ("2 do 3 łyżki oliwy", "2 do 3 łyżki", "oliwy"), ("asian pears", nil, "asian pears"),
    ("2 limes", "2", "limes"), ("3 leeks", "3", "leeks"), ("1 kale", "1", "kale"), ("2 to 3 cups rice", "2 to 3 cups", "rice"), ("about 2 cups rice", "about 2 cups", "rice")
] as [(String, String?, String)] {
    let parsed = IngredientLineParser.parse(line)
    check(parsed.amount == amount && parsed.name == name, "\(line) reads \(parsed)")
}
// a Pfund, pond, pund or livre is 500 g, while a funt and an English pound are 453.592 g
for (line, customary) in [
    ("2 Pfund Kartoffeln", "2 1/4 lb Kartoffeln"), ("1 Pfund Mehl", "1 lb Mehl"), ("1/2 Pfund Butter", "9 oz Butter"), ("2 pond aardappelen", "2 1/4 lb aardappelen"),
    ("2 pund kartofler", "2 1/4 lb kartofler"), ("2 livres de pommes", "2 1/4 lb de pommes")
] {
    check(RecipeUnitConverter.convertAmount(in: line, to: .usCustomary) == customary, "\(line) becomes \(RecipeUnitConverter.convertAmount(in: line, to: .usCustomary))")
    check(RecipeUnitConverter.convertAmount(in: line, to: .metric) == line, "\(line) becomes \(RecipeUnitConverter.convertAmount(in: line, to: .metric))")
    let doubled = RecipeServingsScaler.scaleLine(line, by: 2)
    check(RecipeAmount.leading(doubled[...])?.unit?.unit == .metricPound && RecipeAmount.leading(doubled[...])?.value == RecipeAmount.leading(line[...])!.value * 2, "\(line) doubles to \(doubled)")
}
for line in ["2 funty ziemniaków", "2 pounds potatoes", "2 lb potatoes"] {
    check(RecipeUnitConverter.convertAmount(in: line, to: .metric).hasPrefix("900 g "), "\(line) becomes \(RecipeUnitConverter.convertAmount(in: line, to: .metric))")
    check(RecipeUnitConverter.convertAmount(in: line, to: .usCustomary) == line, "\(line) changes in US units")
}

check(RecipeAmount.measured("200ミリ") == nil, "200ミリ reads as a measure")

// English labels and lines that look like a label elsewhere
for (line, field) in [("Title:", .title), ("Steps:", .steps), ("Tips:", .tips), ("Time:", .detail), ("Servings:", .servings)] as [(String, RecipeField)] {
    check(RecipeFieldLabel.match(line, isHeading: false)?.field == field, "\(line) reads as another label")
}
for line in ["Saran wrap: cover it", "Steak: rest it", "Sauce:", "Idli: steam them", "Trim: cut the fat", "Radish: slice it", "Case: none"] {
    check(RecipeFieldLabel.match(line, isHeading: false) == nil, "\(line) reads as \(String(describing: RecipeFieldLabel.match(line, isHeading: false)?.field))")
}
// pieces count as servings, also where their name starts like a label or is one in another language
for text in ["8 fatias, 340 kcal, 5 P, 52 C, 13 F", "8 fatias (100 g), 340 kcal, 5 P, 52 C, 13 F", "8 fette, 340 kcal, 5 P, 52 C, 13 F", "8 Stücke, 340 kcal, 5 P, 52 C, 13 F",
             "8 protein bars, 340 kcal, 5 P, 52 C, 13 F", "8 energy balls; 340 kcal; 5 g protein; 52 g carbs; 13 g fat", "8 slices, 340 kcal, 5 P, 52 C, 13 F", "8 porções, 340 kcal, 5 P, 52 C, 13 F"] {
    let macros = RecipeNutritionReader.read(text)
    check([macros?.servings, macros?.calories, macros?.proteinGrams, macros?.carbsGrams, macros?.fatGrams] == [8, 340, 5, 52, 13], "\(text) reads \(String(describing: macros))")
}
for text in ["13 F, 340 kcal, 5 P, 52 C", "13 fat, 340 kcal, 5 P, 52 C", "6 fiber, 340 kcal, 5 P, 52 C, 13 F", "13 g fat, 340 kcal, 5 P, 52 C"] {
    let macros = RecipeNutritionReader.read(text)
    check([macros?.servings, macros?.calories, macros?.proteinGrams, macros?.carbsGrams, macros?.fatGrams] == [nil, 340, 5, 52, 13], "\(text) reads \(String(describing: macros))")
}
// saturated fat, fiber and sugar never stand in for the five numbers
for text in ["4 portioner, 520 kcal, fett 22 g, varav mättat fett 8 g, kolhydrater 42 g, varav socker 6 g, protein 38 g", "4 porsiyon, 520 kcal, yağ 22 g, doymuş yağ 8 g, karbonhidrat 42 g, protein 38 g",
             "4 porcje, 520 kcal, tłuszcze 22 g, w tym nasycone 8 g, węglowodany 42 g, błonnik 6 g, białko 38 g", "4 servings, 520 kcal, fat 22 g, saturated fat 8 g, carbs 42 g, fiber 6 g, protein 38 g"] {
    let macros = RecipeNutritionReader.read(text)
    check([macros?.servings, macros?.calories, macros?.proteinGrams, macros?.carbsGrams, macros?.fatGrams] == [4, 520, 38, 42, 22], "\(text) reads \(String(describing: macros))")
}

// half of a unit, a portion, a range or an "about" never shows as a food while its row streams in
func streams(_ row: String) {
    let whole = RecipeLineFormatParser.parse("T: Bowl\nI:\n1. 1 lb beef\n2. \(row)\n").recipe?.ingredientEntries.last
    for end in row.indices.dropFirst() {
        let entries = RecipeLineFormatParser.parse("T: Bowl\nI:\n1. 1 lb beef\n2. \(row[..<end])").recipe?.ingredientEntries ?? []
        guard entries.count == 2, let last = entries.last, let whole else { continue }
        let isOnItsWay = (last.quantity ?? "") == (whole.quantity ?? "") && whole.name.hasPrefix(last.name)
        if !isOnItsWay { return check(false, "\(row[..<end]) shows \(last.quantity ?? "no amount"), \(last.name) on the way to \(whole.quantity ?? "no amount"), \(whole.name)") }
    }
}
for (unit, names) in RecipeLanguageWords.units where ![.centimeter, .millimeter].contains(unit) {
    for name in names { streams("2 \(name) zzz") }
}
for name in RecipeLanguageWords.portions.union(RecipeLanguageWords.containers) { streams("2 \(name) zzz") }
for (_, line, _, _, _) in lines { streams(line) }
for word in RecipeLanguageWords.about + ["about", "up to", "circa"] { streams("\(word) 2 cups rice") }
for word in RecipeLanguageWords.to + ["to", "or", "bis"] { streams("1 \(word) 3 cups rice") }
for row in ["大さじ2 醤油", "2 | muỗng canh | dầu", "2 | ช้อนโต๊ะ | น้ำมัน", "2 | बड़े चम्मच | तेल", "2 | ст. л. | масла"] { streams(row) }

guard failures.isEmpty else {
    print(failures.joined(separator: "\n"))
    exit(1)
}
print("Language words checks passed for \(RecipeLanguageWords.units.values.joined().count) unit names")
SWIFT
. test/lib/build-core.sh
run_with_core "$out/main.swift"
