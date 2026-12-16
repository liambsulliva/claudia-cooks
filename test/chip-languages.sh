#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

var failures: [String] = []
func check<Value: Equatable>(_ what: String, _ value: Value, _ expected: Value) {
    if value != expected { failures.append("\(what) gave \(value), not \(expected)") }
}
func details(_ kind: InspectedChip.Kind, _ text: String, _ line: String? = nil, scale: String? = nil, gramsPerCup: Double? = nil) -> ChipDetails {
    ChipDetails(chip: InspectedChip(kind: kind, text: text, line: line ?? text, scale: scale)) { _ in gramsPerCup }
}
func show(_ rows: [ChipRow]) -> String { rows.map { "\($0.label): \($0.value)" }.joined(separator: " | ") }

// every unit word reads as its unit after a number, with and without a space, and ends a chip where it ends
for (unit, words) in RecipeTimeWords.units {
    for word in words {
        for text in ["2 \(word)", "2\(word)", "２\(word)"] { check(text, ChipDuration(text)?.low, 2 * unit.seconds) }
        check("the end of 2 \(word)", RecipeTimeWords.leading("2 \(word)")?.count, word.count + 2)
    }
}
for (value, words) in RecipeTimeWords.numbers { for word in words { check(word, ChipDuration("\(word) min")?.low, value * 60) } }
for (word, value, unit) in RecipeTimeWords.compounds { check(word, ChipDuration(word)?.low, value * unit.seconds) }
for word in RecipeTimeWords.ranges { check("range \(word)", ChipDuration("2 \(word) 4 min")?.high, 240) }

// per language: minutes, a range, an hour and a half, and half an hour
let minute = 60.0, hour = 3600.0
let samples: [(language: String, minutes: String, range: String, long: [String], half: [String])] = [
    ("spanish", "10 minutos", "10 a 15 minutos", ["1 hora y media", "una hora y media", "1 hora 30", "1 hora y 30 minutos", "1,5 horas"], ["media hora"]),
    ("french", "10 minutes", "10 à 15 minutes", ["1 heure 30", "une heure et demie", "1 h 30 min", "1h30", "1,5 heure"], ["une demi-heure", "demi heure"]),
    ("german", "10 Minuten", "10 bis 15 Minuten", ["1 Stunde 30 Minuten", "anderthalb Stunden", "eineinhalb Stunden", "1,5 Stunden", "1½ Stunden", "1 Std. 30 Min."], ["eine halbe Stunde", "halbe Stunde"]),
    ("italian", "10 minuti", "10-15 minuti", ["1 ora e mezza", "un'ora e mezza", "un’ora e mezzo", "1 ora e 30 minuti"], ["mezz'ora", "mezza ora"]),
    ("portuguese", "10 minutos", "10 a 15 minutos", ["1 hora e meia", "uma hora e meia", "1 hora e 30 minutos"], ["meia hora"]),
    ("dutch", "10 minuten", "10 tot 15 minuten", ["anderhalf uur", "1,5 uur", "1 uur en 30 minuten", "een en een half uur"], ["een half uur", "half uur"]),
    ("korean", "10분", "10~15분", ["1시간 30분", "1시간 반", "한 시간 반"], ["30분간", "반 시간"]),
    ("japanese", "10分", "10〜15分", ["1時間30分", "1時間半", "1.5時間"], ["30分間"]),
    ("simplifiedChinese", "10分钟", "10到15分钟", ["1小时30分钟", "一个半小时", "1个半小时", "1.5小时"], ["半小时", "半个小时", "三十分钟"]),
    ("traditionalChinese", "10 分鐘", "10至15分鐘", ["1小時30分鐘", "一個半小時"], ["半小時", "半個小時"]),
    ("polish", "10 minut", "10–15 minut", ["1 godzina 30 minut", "półtorej godziny", "1,5 godziny", "1 godz. 30 min"], ["pół godziny"]),
    ("swedish", "10 minuter", "10 till 15 minuter", ["1 timme och 30 minuter", "en och en halv timme", "1,5 timme"], ["en halv timme", "en halvtimme"]),
    ("danish", "10 minutter", "10 til 15 minutter", ["1 time og 30 minutter", "halvanden time", "en og en halv time", "1½ time"], ["en halv time"]),
    ("norwegian", "10 minutter", "10 eller 15 minutter", ["1 time og 30 minutter", "halvannen time", "1,5 timer"], ["en halv time"]),
    ("finnish", "10 minuuttia", "10–15 minuutin", ["1 tunti 30 minuuttia", "puolitoista tuntia", "1,5 tuntia"], ["puoli tuntia"]),
    ("czech", "10 minut", "10 až 15 minut", ["1 hodina 30 minut", "hodinu a půl", "1 hodinu a půl", "1 hodinu a 30 minut", "1,5 hodiny"], ["půl hodiny", "půlhodinu"]),
    ("romanian", "10 minute", "10 până la 15 minute", ["1 oră și 30 de minute", "o oră și jumătate", "1,5 ore"], ["o jumătate de oră", "jumătate de oră"]),
    ("turkish", "10 dakika", "10 veya 15 dakika", ["1 saat 30 dakika", "bir buçuk saat", "1,5 saat"], ["yarım saat"]),
    ("russian", "10 минут", "10–15 минут", ["1 час 30 минут", "полтора часа", "1,5 часа", "1 ч 30 мин"], ["полчаса"]),
    ("ukrainian", "10 хвилин", "10 до 15 хвилин", ["1 година 30 хвилин", "півтори години", "1,5 години"], ["пів години", "півгодини"]),
    ("indonesian", "10 menit", "10 hingga 15 menit", ["1 jam 30 menit", "satu setengah jam", "1,5 jam"], ["setengah jam"]),
    ("vietnamese", "10 phút", "10 đến 15 phút", ["1 giờ 30 phút", "1 tiếng rưỡi", "1 giờ 30"], ["nửa tiếng", "nửa giờ"]),
    ("thai", "10 นาที", "10 ถึง 15 นาที", ["1 ชั่วโมง 30 นาที", "1 ชั่วโมงครึ่ง", "๑ ชั่วโมงครึ่ง"], ["ครึ่งชั่วโมง"]),
    ("hindi", "10 मिनट", "10 से 15 मिनट", ["1 घंटा 30 मिनट", "डेढ़ घंटा", "१ घंटा ३० मिनट"], ["आधा घंटा", "आधे घंटे"])
]
check("languages with samples", Set(samples.map(\.language) + ["english"]), Set(RecipeGenerationLanguage.allCases.map { "\($0)" }))
for sample in samples {
    check(sample.minutes, ChipDuration(sample.minutes)?.low, 10 * minute)
    check("\(sample.minutes) high", ChipDuration(sample.minutes)?.high, nil)
    check(sample.range, ChipDuration(sample.range).map { [$0.low, $0.high ?? 0] }, [10 * minute, 15 * minute])
    for text in sample.long { check("\(sample.language) \(text)", ChipDuration(text)?.low, 1.5 * hour) }
    for text in sample.half { check("\(sample.language) \(text)", ChipDuration(text)?.low, 0.5 * hour) }
}

for (text, seconds) in [
    ("15 Minuten", 900), ("30 de secunde", 30), ("25 de minute", 1500), ("1 Minute", 60), ("1分間", 60), ("2 a 2 horas y media", 7200), ("un cuarto de hora", 900),
    ("un quart d'heure", 900), ("trois quarts d’heure", 2700), ("tre quarti d'ora", 2700), ("eine Dreiviertelstunde", 2700), ("een kwartier", 900),
    ("3 kwartier", 2700), ("1 uur en een kwartier", 4500), ("1 time og et kvarter", 4500), ("to timer", 7200), ("2 til 2,5 timer", 7200), ("2 až 2,5 hodiny", 7200),
    ("une à deux heures", 3600), ("zwei Stunden", 7200), ("hora y media", 5400), ("heure et demie", 5400), ("to til tre timer", 7200), ("en till två timmar", 3600), ("1 o 2 ore", 3600), ("2日", 172_800), ("2 giorni", 172_800),
    ("三個月", 7_776_000), ("30 minutes à 1 heure", 1800), ("1 minuto e 30 secondi", 90), ("삼십분", 1800), ("10-минут", 600), ("1 hora a 2 horas", 3600)
] as [(String, Double)] {
    check(text, ChipDuration(text)?.low, seconds)
}
check("2 a 2 horas y media", ChipDuration("2 a 2 horas y media")?.high, 9000)
check("30 minutes à 1 heure", ChipDuration("30 minutes à 1 heure")?.high, 3600)
check("1 à 2 heures", ChipDuration("1 à 2 heures")?.otherForm, "60 to 120 minutes")
check("1 heure 30", details(.time, "1 heure 30").rows, [ChipRow(label: "Same as", value: "90 minutes")])
check("eine halbe Stunde", details(.time, "eine halbe Stunde").rows, [ChipRow(label: "Same as", value: "30 minutes")])

// times that only look like one
for text in ["2分の1", "10分の1", "2분의 1", "3分熟", "2分割", "十分", "三分", "半分", "4人分", "4인분", "3 tomates", "minutos", "1 ч. л.", "hora", "15 a 10 minutos", "10 minutos 2 horas",
             "1 heure 90", "5 dientes", "2 cucharadas", "3月", "1 tiếng 30 phút nữa"] {
    check("\(text) as a time", ChipDuration(text) == nil, true)
}
// where a time ends inside a sentence, which is what the paper marks
for (text, chip) in [
    ("10 minutos hasta que", "10 minutos"), ("10 Minuten und dann", "10 Minuten"), ("1 heure 30, puis", "1 heure 30"), ("1 ora e mescola", "1 ora"), ("45分間煮込む", "45分間"),
    ("3〜5分、焼く", "3〜5分"), ("10분 정도", "10분"), ("10 นาทีจนสุก", "10 นาที"), ("20 分钟，然后", "20 分钟"), ("1 hodinu a míchejte", "1 hodinu"), ("10 мин), добавьте", "10 мин"),
    ("2 horas o más", "2 horas"), ("1 hora y 30 minutos a fuego lento", "1 hora y 30 minutos"), ("10 minutos a fuego lento", "10 minutos"), ("8 मिनट तक", "8 मिनट"), ("15 minute până se", "15 minute"), ("une demi-heure à couvert", "une demi-heure")
] {
    check("the chip in \(text)", RecipeTimeWords.leading(text).map { String(text.prefix($0.count)) }, chip)
}

// amounts
for (text, rows) in [
    ("2 cucharadas", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2 EL", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2 c. à soupe", "US: 6 tsp · 1 fl oz | Metric: 30 ml"),
    ("大さじ2", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2큰술", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2汤匙", "US: 6 tsp · 1 fl oz | Metric: 30 ml"),
    ("2 ст. л.", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2 ช้อนโต๊ะ", "US: 6 tsp · 1 fl oz | Metric: 30 ml"), ("2 बड़े चम्मच", "US: 6 tsp · 1 fl oz | Metric: 30 ml"),
    ("1 cdta", "Metric: 5 ml"), ("500 г", "US: 1 lb | Metric: 0.5 kg"), ("500克", "US: 1 lb | Metric: 0.5 kg"), ("2 dientes", "Half: 1 dientes | Double: 4 dientes"),
    ("1 a 2 cucharadas", show(details(.measure, "1 to 2 tbsp").rows)), ("1 bis 2 EL", show(details(.measure, "1 to 2 tbsp").rows)),
    ("2,5 dl", show(details(.measure, "2.5 dl").rows)), ("0,5 l", show(details(.measure, "0.5 l").rows)), ("0,250 l", show(details(.measure, "0.25 l").rows)),
    ("2 Pfund", show(details(.measure, "1000 g").rows)), ("1 bis 2 pond", show(details(.measure, "500 to 1000 g").rows)), ("2 x 1 Pfund", show(details(.measure, "1000 g").rows)),
    ("大さじ1と1/2", show(details(.measure, "1 1/2 tbsp").rows)), ("1,000 g", show(details(.measure, "1000 g").rows))
] {
    check(text, show(details(.measure, text).rows), rows)
}
for (line, name) in [
    ("2 cucharadas de aceite", "aceite"), ("1 c. à soupe d'huile", "huile"), ("2 EL Öl, zum Braten", "Öl"), ("2 Zehen Knoblauch", "Knoblauch"), ("大さじ2 醤油", "醤油"),
    ("200 г муки", "муки"), ("2 dientes de ajo", "ajo"), ("200 g Mehl", "Mehl"), ("2큰술 간장", "간장"), ("2 ช้อนโต๊ะ น้ำมัน", "น้ำมัน"), ("Añade 2 cucharadas de aceite.", nil),
    ("大さじ2の油を熱する。", nil)
] as [(String, String?)] {
    check("the food in \(line)", ChipDetails.ingredientName(in: line), name)
}
check("flour by weight", show(details(.measure, "2 tazas", "2 tazas de harina", gramsPerCup: 120).rows.suffix(1)), "Weight: 240 g · 8 1/2 oz")

// temperatures
let oven = "Fahrenheit: 350°F | Celsius: 180°C | Gas mark: 4 | Oven heat: Moderate"
for text in ["180 grados", "180 Grad", "180 Grad Celsius", "180 degrés", "180 gradi", "180 graus", "180 graden", "180度", "180도", "섭씨 180도", "180 stopni", "180 grader",
             "180 astetta", "180 stupňů", "180 grade", "180 derece", "180 градусов", "180 градусів", "180 derajat", "180 độ", "180 độ C", "180 องศา", "180 องศาเซลเซียส",
             "180 डिग्री", "१८० डिग्री", "180 °С", "350 grados Fahrenheit", "350 grados", "350 градусов по Фаренгейту", "화씨 350도"] {
    check(text, show(details(.temp, text, "x").rows), oven)
}
check("160-180 Grad", details(.temp, "160 bis 180 Grad").rows.first?.value, "325-350°F")
check("225 grados on a Fahrenheit page", details(.temp, "225 grados", scale: "F").rows.first?.value, "225°F")
for (line, rows) in [("Erhitze das Öl auf 180 °C.", 2), ("Im Ofen mit Öl bei 180 °C garen.", 4), ("Calienta el aceite a 180 °C.", 2), ("油を180 °Cに熱する。", 2), ("Bei 180 °C garen.", 4)] {
    check(line, details(.temp, "180 °C", line).rows.count, rows)
}

precondition(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
print("Times, amounts and temperatures read in \(samples.count) languages, with \(RecipeTimeWords.units.values.joined().count) time words")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdownIngredientsParser.swift Utilities/RecipeMarkdownFrontmatter.swift \
    Utilities/RecipeMarkdownRecipeParser.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Services/Inference/RecipeLineFormatParser.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"
