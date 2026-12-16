#!/bin/sh
set -eu
. "$(dirname "$0")/lib/build-core.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
@testable import ClaudiaCore

//* the text with each chip as kind[text], drawn from a page and typed on the paper, which must agree
func chips(_ text: String, page: String? = nil) -> String {
    let source = text as NSString
    var typed = ""
    var end = 0
    for chip in RecipeMarkdownRichChips.chips(in: text, page: page) {
        typed += source.substring(with: NSRange(location: end, length: chip.start - end))
        typed += "\(chip.kind)[\(source.substring(with: NSRange(location: chip.start, length: chip.end - chip.start)))]"
        end = chip.end
    }
    typed += source.substring(from: end)
    let rest = page.map { "<p>\($0)</p>" } ?? ""
    let drawn = RecipeMarkdownRichChips.annotate("<p>\(text)</p>" + rest).replacingOccurrences(
        of: #"<span class="rich-chip rich-chip--(\w+)" data-chip-kind="\1">([^<]*)</span>"#, with: "$1[$2]", options: .regularExpression
    )
    Check.that(drawn.hasPrefix("<p>\(typed)</p>"), "\(text) is drawn as \(drawn) and typed as \(typed)")
    return typed
}
func text(_ input: String, _ expected: String, page: String? = nil) { Check.equal(chips(input, page: page), expected, input) }
func plain(_ samples: [String], page: String? = nil) { samples.forEach { text($0, $0, page: page) } }
func rows(_ kind: InspectedChip.Kind, _ text: String, in line: String? = nil, scale: String? = nil) -> String {
    ChipDetails(chip: InspectedChip(kind: kind, text: text, line: line ?? text, scale: scale)).rows
        .map { "\($0.label): \($0.value)" }.joined(separator: " | ")
}

// MARK: - Cups, Celsius, Fahrenheit, carbs and fat

text("Chill at 4 C.", "Chill at temp[4 C].")
text("Store below 4 C for up to 3 days", "Store below temp[4 C] for up to time[3 days]")
text("Keep in the fridge (4 C)", "Keep in the fridge (temp[4 C])")
text("Freeze at -18 C", "Freeze at temp[-18 C]")
text("Chill 2 C stock", "Chill measure[2 C] stock")
text("Add the chilled butter to 2 C flour", "Add the chilled butter to measure[2 C] flour")
text("Warm the milk to 40 C.", "Warm the milk to temp[40 C].")
text("Proof at 75 F until doubled", "Proof at temp[75 F] until doubled")
text("Keep the fridge under 40 F", "Keep the fridge under temp[40 F]")
text("Cook to 165 F", "Cook to temp[165 F]")
text("Bake at 350 F / 180 C / 160 C fan", "Bake at temp[350 F] / temp[180 C] / temp[160 C] fan")
plain(["32 P / 45 C / 22 F", "32P/45C/22F", "30 P, 9 C, 12 F", "30 P | 120 C | 110 F", "22 F of fat", "40 C water", "5 F"])
text("30g P 9g C 12g F", "measure[30g] P measure[9g] C measure[12g] F")

// MARK: - Numbers that are names

plain([
    "Step 2", "Repeat step 2 cans", "Batch 2 heads into the oven", "Part 2 cups", "Option 1 can wait", "No. 2 cans", "#10 cans", "Stage 2 C",
    "Use 2 can openers", "That 1 can be skipped", "Cook 1 pound cake", "Line 1 sheet pan", "Grease 2 sheet pans", "Use 1 stick blender", "Take 1 box grater",
    "Slice 1 day-old loaf", "Add 2 head-on prawns", "Sear 1 rib-eye", "Sear 2 rib eyes", "Grill 1 strip steak", "Fill 1 pint glass", "A 3-in-1 pot", "Grill 1 T-bone steak",
    "Use 2 can here", "one day", "an hour or two"
])
text("Layer 2 sheets of pasta", "Layer measure[2 sheets] of pasta")
text("Use 1 pound cake flour", "Use measure[1 pound] cake flour")
text("Use 2 sheets", "Use measure[2 sheets]")
text("2 clove garlic, minced", "measure[2 clove] garlic, minced")
text("Use a 2-can batch", "Use a measure[2-can] batch")
text("Pulse in 2 second bursts", "Pulse in time[2 second] bursts")
text("Use 3-day-old rice", "Use time[3-day]-old rice")
text("Add 1/2 can beans, then 1 or 1 1/2 sticks butter", "Add measure[1/2 can] beans, then measure[1 or 1 1/2 sticks] butter")

// MARK: - Temperatures without a scale

text("Bake at 350 for 20 minutes", "Bake at temp[350] for time[20 minutes]")
text("Bake at 350 degrees for 20 minutes", "Bake at temp[350 degrees] for time[20 minutes]")
text("Preheat the oven to 400.", "Preheat the oven to temp[400].")
text("Preheat oven to 375-400", "Preheat oven to temp[375-400]")
text("Heat the oil to 350, then fry", "Heat the oil to temp[350], then fry")
plain([
    "Bake at 180", "Roast at 200 until golden", "350 degrees for a while", "350 for 20", "Bake 300 cookies", "Roast to 350 calories", "Serve at 350", "Bake at 351",
    "Add baking powder to 350", "Cook to 165"
])
text("Return to the oven at 180 for 5 minutes", "Return to the oven at temp[180] for time[5 minutes]", page: "Heat the oven to 200°C.")
text("Roast at 200", "Roast at temp[200]", page: "Finish at 400 F.")
text("Roast at 200", "Roast at 200", page: "Heat the oven to 400°F (200°C).")
text("Bake at gas mark 6 for 1h30", "Bake at temp[gas mark 6] for time[1h30]")
text("350°F/180°C/Gas 4", "temp[350°F]/temp[180°C]/temp[Gas 4]")
plain(["Light the gas", "Mark 6 circles", "gas mark 12"])

// the Metric and US toggle reads a bare temperature the same way
for (line, metric) in [
    ("Bake at 350 for 20 minutes", "Bake at 180°C for 20 minutes"), ("Bake at 350 degrees.", "Bake at 180°C."), ("Roast at 375-400", "Roast at 190-200°C"),
    ("Heat the oven to 350, then lower to 325°F", "Heat the oven to 180°C, then lower to 160°C"), ("Bake at 350/180°C", "Bake at 350/180°C"), ("Bake at 350°F/180°C", "Bake at 350°F/180°C"), ("1/2 C milk", "1/2 C milk"),
    ("Bake 300 cookies", "Bake 300 cookies"), ("350 for 20", "350 for 20"), ("Bake at 200", "Bake at 200"), ("Bake at 350–375°F", "Bake at 180–190°C")
] { Check.equal(RecipeUnitConverter.convertTemperatures(in: line, to: .metric), metric, "\(line) in metric") }
Check.equal(RecipeUnitConverter.convertTemperatures(in: "Bake at 350", to: .usCustomary), "Bake at 350", "a bare 350 in US units")
Check.equal(RecipeUnitConverter.convertTemperatures(in: "Bake at 180", to: .usCustomary, scale: "C"), "Bake at 350°F", "a bare 180 in a Celsius recipe")
Check.equal(RecipeUnitConverter.convertTemperatures(in: "Bake at 180", to: .usCustomary), "Bake at 180", "a bare 180 with no scale")

// MARK: - Spoons, dozens and pans

text("2 T butter", "measure[2 T] butter")
text("1 t salt", "measure[1 t] salt")
text("1 1/2 T oil and 1-2 t sugar", "measure[1 1/2 T] oil and measure[1-2 t] sugar")
text("1 doz eggs", "measure[1 doz] eggs")
text("2 dozen eggs.", "measure[2 dozen] eggs.")
text("Grease a 9x13 in pan", "Grease a measure[9x13 in] pan")
text("Use a 9 x 13 in baking dish", "Use a measure[9 x 13 in] baking dish")
text("Butter a 9 in pan", "Butter a measure[9 in] pan")
plain(["Place 6 in baking dish", "1 in the pan", "Put a 9x13 in the oven"])

// MARK: - Inches before a cut

text("2 large 1 in cubes sweet potato", "2 large measure[1 in] cubes sweet potato")
text("2 medium 1/2 in slices zucchini", "2 medium measure[1/2 in] slices zucchini")
for cut in ["cubes", "cube", "slices", "pieces", "strips", "rounds", "chunks", "dice", "wedges", "lengths", "thick", "thick slices", "long strips", "long", "apart"] {
    text("Cut into 1 in \(cut)", "Cut into measure[1 in] \(cut)")
}
text("Cut into 1 in. cubes", "Cut into measure[1 in]. cubes")
text("Cut into 1in cubes", "Cut into measure[1in] cubes")
text("Cut into 1-in cubes", "Cut into measure[1-in] cubes")
text("Cut into 1 1/2 to 2 in pieces", "Cut into measure[1 1/2 to 2 in] pieces")
text("Cut into 2 x 1 in strips", "Cut into measure[2 x 1 in] strips")
text("Roll it ½ in thick, then rest", "Roll it measure[½ in] thick, then rest")
plain([
    "Place 6 in round pan", "Put 2 in wide bowls", "Fry 4 in long batches", "Serve 4 in bowls", "Dip 1 in the cubes", "Set 2 in a piece of foil",
    "Repeat step 1 in pieces", "Fry 1 in slicester"
])

// MARK: - Chinese, Japanese and Korean beside a unit

text("닭가슴살은 74°C가 되면", "닭가슴살은 temp[74°C]가 되면")
text("오븐을 180℃로 예열", "오븐을 temp[180℃]로 예열")
text("설탕 200g을 넣고 10 min간 끓인다", "설탕 measure[200g]을 넣고 time[10 min]간 끓인다")
text("2 cups를 붓고 1h 30m동안", "measure[2 cups]를 붓고 time[1h 30m]동안")
text("烤箱预热至180°C，烤20 min后取出", "烤箱预热至temp[180°C]，烤time[20 min]后取出")
text("加入200g面粉和2 tbsp油", "加入measure[200g]面粉和measure[2 tbsp]油")
text("鶏肉は74°Cになるまで", "鶏肉はtemp[74°C]になるまで")
text("バター50gを加え、2 cupsカレー", "バターmeasure[50g]を加え、measure[2 cups]カレー")
text("180-200°C로 굽기", "temp[180-200°C]로 굽기")
plain([
    "200gx", "74°Cx", "2 cupsboard", "10 minx", "200gé", "74°Cя", "200gｘ", "200g_1", "200g5", "x200g", "é200g", "350가 되면", "Bake at 350가"
])

// MARK: - Times in words

for (time, seconds) in [
    ("1h30", 5400), ("1h 30m", 5400), ("1h 30 min", 5400), ("2h", 7200), ("half an hour", 1800), ("half hour", 1800), ("half-hour", 1800), ("a half hour", 1800),
    ("an hour", 3600), ("an hour and a half", 5400), ("2 hours and a half", 9000), ("one and a half hours", 5400), ("1 and a half hours", 5400),
    ("a quarter of an hour", 900), ("three quarters of an hour", 2700), ("ten minutes", 600), ("ten-minute", 600), ("twenty-five minutes", 1500), ("forty five minutes", 2700),
    ("two days", 172_800), ("one hour", 3600), ("one hour thirty minutes", 5400), ("a minute and a half", 90), ("2 second", 2)
] as [(String, Double)] {
    text("Rest \(time), then serve", "Rest time[\(time)], then serve")
    Check.equal(ChipDuration(time)?.low, seconds, "the length of \(time)")
}
text("Cook five to seven minutes", "Cook time[five to seven minutes]")
Check.equal(ChipDuration("five to seven minutes")?.high, 420, "the end of five to seven minutes")
text("Rest 2 hours and half the sauce", "Rest time[2 hours] and half the sauce")
text("Wait an hour and a quarter cup", "Wait time[an hour] and a quarter cup")
plain(["a few minutes", "in a minute", "ten people", "half the minutes"])

// MARK: - What the modal shows for the new forms

Check.equal(rows(.measure, "2 T"), rows(.measure, "2 tbsp"), "2 T")
Check.equal(rows(.measure, "1 t"), rows(.measure, "1 tsp"), "1 t")
Check.that(rows(.measure, "2 T") != rows(.measure, "2 t"), "T and t read the same")
Check.equal(rows(.measure, "1 doz"), "Count: 12", "1 doz")
Check.equal(rows(.measure, "1 1/2 dozen"), "Count: 18", "1 1/2 dozen")
Check.equal(rows(.measure, "9x13 in"), "Metric: 23 x 33 cm", "9x13 in")
Check.equal(ChipDetails.ingredientName(in: "1 doz eggs"), "eggs", "the food after a dozen")
Check.equal(ChipDetails.ingredientName(in: "2 T butter"), "butter", "the food after T")
Check.equal(rows(.temp, "350", in: "Bake at 350"), rows(.temp, "350°F", in: "Bake at 350°F"), "a bare 350")
Check.equal(rows(.temp, "350 degrees", in: "Bake at 350 degrees"), rows(.temp, "350°F", in: "Bake at 350°F"), "350 degrees")
Check.equal(rows(.temp, "180", in: "Bake at 180", scale: "C"), rows(.temp, "180°C", in: "Bake at 180°C"), "a bare 180 in Celsius")
Check.equal(rows(.temp, "gas mark 6"), "Fahrenheit: 400°F | Celsius: 200°C | Oven heat: Hot", "gas mark 6")
Check.equal(rows(.temp, "Gas 1/2"), "Fahrenheit: 250°F | Celsius: 130°C | Oven heat: Very low", "Gas 1/2")
Check.that(rows(.temp, "4 C", in: "Chill at 4 C").hasSuffix("Celsius: 4°C"), "4 C gave \(rows(.temp, "4 C"))")

// a gas mark belongs to an oven, whatever else the line mentions
for (line, isOven) in [
    ("Bake at 350°F", true), ("Preheat to 350°F", true), ("Toss with oil and roast at 350°F", true), ("Roast the potatoes in oil at 350°F", true),
    ("Bake the sugar cookies at 350°F", true), ("Heat the oil, then bake at 350°F", true), ("Preheat the oven and oil a tray, 350°F", true),
    ("Heat the oil to 350°F", false), ("Preheat the grill to 350°F", false), ("Preheat the oil to 350°F", false), ("Mix the baking powder, then fry at 350°F", false),
    ("Add the roasted garlic and heat the oil to 350°F", false), ("Heat oil in an oven-safe pan to 350°F", false), ("Air fry at 350°F", false), ("Air-fryer at 350°F", false),
    ("Bake until the middle reaches 350°F", false), ("Heat the oven, then deep-fry at 350°F", false)
] { Check.equal(rows(.temp, "350°F", in: line).contains("Gas mark"), isOven, "a gas mark for \(line)") }
let both = "Heat the oven to 400°F. Bake until it reaches 250°F inside."
Check.that(rows(.temp, "400°F", in: both).contains("Gas mark"), "no gas mark for the oven")
Check.that(!rows(.temp, "250°F", in: both).contains("Gas mark"), "a gas mark for the inside of meat")

Check.finish("chips in recipe text")
SWIFT
run_with_core "$out/main.swift"
