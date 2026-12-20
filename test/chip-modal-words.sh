#!/bin/sh
# checks the chip modal's own words in every language, and that a page's language reaches the modal and its timer
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

func fields(_ words: ChipWords) -> [(name: String, text: String)] {
    Mirror(reflecting: words).children.compactMap { child in (child.value as? String).map { (child.label ?? "", $0) } }
        .filter { !["to", "spacedTo", "timeGap"].contains($0.name) }
}
//* French puts a no-break space between a number and its unit
func show(_ rows: [ChipRow]) -> String {
    rows.map { "\($0.label): \($0.value)" }.joined(separator: " | ").replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
}
func details(_ kind: InspectedChip.Kind, _ text: String, _ language: RecipeGenerationLanguage, line: String? = nil, gramsPerCup: Double? = nil) -> ChipDetails {
    var chip = InspectedChip(kind: kind, text: text, line: line ?? text)
    chip.language = language
    return ChipDetails(chip: chip) { _ in gramsPerCup }
}

// every language has every word, each its own, and none left in English where the language has a word of its own
let english = RecipeGenerationLanguage.english.chipWords
let sharedWithEnglish: Set = ["fahrenheit", "celsius", "us", "timer", "pause", "start", "volume", "double", "metric"]
let rowLabels: Set = ["sameAs", "ends", "us", "metric", "volume", "weight", "count", "half", "double", "fahrenheit", "celsius", "gasMark", "ovenHeat"]
for language in RecipeGenerationLanguage.allCases {
    let words = language.chipWords
    let list = fields(words)
    Check.equal(list.count, 28, "\(language) word count")
    Check.equal(Set(list.map(\.text)).count, list.count, "\(language) words that repeat")
    for (name, text) in list {
        Check.that(!text.isEmpty && text == text.trimmingCharacters(in: .whitespaces), "\(language) \(name) is \"\(text)\"")
        let englishText = fields(english).first { $0.name == name }?.text
        if language != .english, !sharedWithEnglish.contains(name) {
            Check.that(text != englishText, "\(language) \(name) is still English: \(text)")
        }
        // a label shares the 280 point card with its value, and the finished tag fits its clock's place
        if rowLabels.contains(name) { Check.that(text.count <= 15, "\(language) \(name) is too long for a row label: \(text)") }
    }
    Check.that(words.done.count <= 12, "\(language) done is too long for a tag: \(words.done)")

    // every unit the modal writes has a name, and the spoons always have the language's own
    for unit in ChipWords.unitOrder {
        for value in [0.5, 1, 1.5, 2, 3, 5, 12, 21, 22] {
            let text = words.amount("7", unit, value: value)
            Check.that(text.contains("7") && text.count > 1 && !text.contains("#") && !text.contains("/"), "\(language) \(unit) \(value) is \(text)")
        }
    }
    if language != .english {
        for unit in [ChipMeasure.Unit.teaspoon, .tablespoon] {
            Check.that(words.amount("2", unit, value: 2) != english.amount("2", unit, value: 2), "\(language) \(unit) is still English")
        }
    }

    // the rows of each kind of chip carry the language's labels and units
    let measure = details(.measure, "2 cups", language, line: "2 cups flour", gramsPerCup: 120).rows
    Check.equal(measure.map(\.label), [words.us, words.metric, words.weight], "\(language) amount labels")
    let heat = details(.temp, "350°F", language, line: "Bake until golden.").rows
    Check.equal(heat.map(\.label), [words.fahrenheit, words.celsius, words.gasMark, words.ovenHeat], "\(language) heat labels")
    Check.equal(heat.last?.value, words.moderate, "\(language) heat")
    Check.equal(details(.measure, "2 cloves", language).rows.map(\.label), [words.half, words.double], "\(language) count labels")
    Check.equal(details(.time, "90 minutes", language).rows.map(\.label), [words.sameAs], "\(language) time label")
    if language != .english {
        for row in measure + heat + details(.time, "1 to 2 hours", language).rows + details(.measure, "9 x 13 inch", language).rows {
            for word in [" tsp", " tbsp", "cups", "inch", "hour", " to "] where !words.amount("2", .inch, value: 2).contains(word.trimmingCharacters(in: .whitespaces)) {
                Check.that(!row.value.contains(word), "\(language) \(row.label) still says \(word): \(row.value)")
            }
        }
    }
}

// amounts, temperatures and times as a cook in the language writes them
for (language, kind, text, rows) in [
    (RecipeGenerationLanguage.german, InspectedChip.Kind.measure, "1/2 cup", "US: 8 EL · 4 fl oz | Metrisch: 120 ml"),
    (.german, .measure, "2 EL", "US: 6 TL · 1 fl oz | Metrisch: 30 ml"),
    (.french, .measure, "4 cups", "É.-U.: 32 fl oz · 2 pintes · 1 quart | Métrique: 950 ml · 0,95 l"),
    (.french, .measure, "1 1/2 cups", "É.-U.: 12 fl oz | Métrique: 350 ml"),
    (.spanish, .measure, "1 tbsp", "EE. UU.: 3 cdta · 1/2 fl oz | Métrico: 15 ml"),
    (.japanese, .measure, "大さじ1", "米国: 小さじ3 · 1/2 fl oz | メートル法: 15ml"),
    (.korean, .measure, "500 g", "미국식: 1파운드 | 미터법: 0.5kg"),
    (.russian, .measure, "2-3 tbsp", "США: 6-9 ч. л. · 1-1 1/2 жидк. унц. | Метрические: 30-45 мл"),
    (.russian, .measure, "4 cups", "США: 32 жидк. унц. · 2 пинты · 1 кварта | Метрические: 950 мл · 0,95 л"),
    (.russian, .measure, "250 мл", "США: 1 стакан"),
    (.polish, .measure, "5 cm", "USA: 2 cale | Metryczne: 50 mm"),
    (.polish, .measure, "500 g", "USA: 1 funt | Metryczne: 0,5 kg"),
    (.czech, .measure, "8 oz", "USA: 1/2 libry | Metrické: 225 g"),
    (.simplifiedChinese, .measure, "9 x 13 inch", "公制: 23 x 33厘米"),
    (.thai, .measure, "1 tsp", "เมตริก: 5 มล."),
    (.german, .temp, "180 Grad", "Fahrenheit: 350°F | Celsius: 180°C | Gasstufe (UK): 4 | Ofenhitze: Mittel"),
    (.french, .temp, "350-400°F", "Fahrenheit: 350-400°F | Celsius: 180-200°C | Gaz (R.-U.): 4-6 | Four: Moyen – chaud"),
    (.german, .time, "90 Minuten", "Entspricht: 1 Stunde 30 Minuten"),
    (.french, .time, "1,5 heure", "Soit: 1 heure 30 minutes"),
    (.spanish, .time, "1 hora", "Equivale a: 60 minutos"),
    (.japanese, .time, "1時間30分", "換算: 90分"),
    (.simplifiedChinese, .time, "90分钟", "换算: 1小时30分钟"),
    (.russian, .time, "1–2 часа", "То есть: 60–120 минут"),
    (.russian, .time, "60–90 минут", "То есть: 1 час – 1 час 30 минут"),
    (.polish, .time, "36 godzin", "Czyli: 1 dzień 12 godzin")
] {
    Check.equal(show(details(kind, text, language).rows), rows, "\(language) \(text)")
}

// the timer's spoken time left and its end
let german = RecipeGenerationLanguage.german.chipWords
Check.equal(ChipDuration.split(5400, words: german), "1 Stunde 30 Minuten", "German time left")
Check.equal(ChipDuration.split(5400, words: RecipeGenerationLanguage.japanese.chipWords), "1時間30分", "Japanese time left")
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/New_York")!
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18, minute: 35))!
Check.equal(ChipDuration.endText(after: [600, 720], from: now, calendar: calendar, locale: german.locale, joiner: german.spacedTo), "18:45 – 18:47", "German ends")

// a page's language reaches the chip it opens, the modal's rows and the timer the chip starts
for language in RecipeGenerationLanguage.allCases {
    let recipe = GeneratedRecipe(title: "Rice", summary: "Quick.", ingredients: ["2 cups rice"], steps: ["Simmer for 90 minutes."], tips: ["Rest it."], language: language)
    let page = RecipeMarkdownRenderer.render(recipe: recipe, framework: .bowls)
    let payload = ["kind": "time", "text": "90 minutes", "line": "Simmer for 90 minutes."]
    guard let chip = MarkdownRecipePreview.inspectedChip(payload, markdown: page) else {
        Check.that(false, "\(language) opened no chip")
        continue
    }
    Check.equal(chip.language, language, "\(language) chip")
    Check.equal(ChipDetails(chip: chip).rows.first?.label, language.chipWords.sameAs, "\(language) modal")
    let key = ChipTimers.Key(chip, recipeID: UUID())
    Check.equal(key.chip.language, language, "\(language) timer")
    var other = chip
    other.language = language == .english ? .german : .english
    Check.equal(ChipTimers.Key(other, recipeID: key.recipeID), key, "\(language) timer under another heading")
}
Check.equal(MarkdownRecipePreview.inspectedChip(["kind": "time", "text": "5 min"], markdown: "")?.language, .english, "a page with no headings")

Check.finish("Chip modal words")
SWIFT
. test/lib/build-core.sh
run_with_core "$out/main.swift"
