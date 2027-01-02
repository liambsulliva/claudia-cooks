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
func details(_ kind: InspectedChip.Kind, _ text: String, _ line: String? = nil, gramsPerCup: Double? = nil) -> ChipDetails {
    ChipDetails(chip: InspectedChip(kind: kind, text: text, line: line ?? text)) { _ in gramsPerCup }
}
func show(_ rows: [ChipRow]) -> String { rows.map { "\($0.label): \($0.value)" }.joined(separator: " | ") }
func measure(_ text: String, _ expected: String) { check(text, show(details(.measure, text).rows), expected) }

// the same amount in both systems
measure("1/2 cup", "US: 8 tbsp · 4 fl oz | Metric: 120 ml")
measure("½ cup", "US: 8 tbsp · 4 fl oz | Metric: 120 ml")
measure("1 tbsp", "US: 3 tsp · 1/2 fl oz | Metric: 15 ml")
measure("1 tsp", "Metric: 5 ml")
measure("4 cups", "US: 32 fl oz · 2 pints · 1 quart | Metric: 950 ml · 0.95 l")
measure("250 ml", "US: 1 cup")
measure("500 g", "US: 1 lb | Metric: 0.5 kg")
measure("8 oz", "US: 1/2 lb | Metric: 225 g")
measure("1 lb 4 oz", "US: 1 1/4 lb | Metric: 575 g")
measure("2-3 tbsp", "US: 6-9 tsp · 1-1 1/2 fl oz | Metric: 30-45 ml")
measure("1 to 2 cups", "US: 8-16 fl oz | Metric: 240-475 ml")
measure("1-1/2 cups", "US: 12 fl oz | Metric: 350 ml")
measure("2 x 400 g", "US: 1 3/4 lb · 28 oz | Metric: 0.8 kg")
measure("1,000 g", "US: 2 1/4 lb · 36 oz | Metric: 1 kg")
measure("1-inch", "Metric: 2.5 cm · 25 mm")
measure("9 x 13 inch", "Metric: 23 x 33 cm")
measure("5 cm", "US: 2 inches | Metric: 50 mm")
measure("2 cloves", "Half: 1 clove | Double: 4 cloves")
measure("1 can", "Half: 1/2 can | Double: 2 cans")

// a known ingredient's density turns volume into weight and back
check("flour", show(details(.measure, "2 cups", "2 cups flour", gramsPerCup: 120).rows.suffix(1)), "Weight: 240 g · 8 1/2 oz")
check("flour back", show(details(.measure, "240 g", "240 g flour", gramsPerCup: 120).rows.suffix(1)), "Volume: 2 cups · 475 ml")
check("a step has no density", details(.measure, "2 cups", "Add 2 cups of the stock.", gramsPerCup: 120).rows.count, 2)

// the ingredient a line names, and none for a step
for (line, name) in [
    ("1/2 cup soy sauce", "soy sauce"), ("2 cloves garlic, minced", "garlic"), ("1 (14 oz) can diced tomatoes", "diced tomatoes"),
    ("1 cup (240 ml) milk", "milk"), ("8 oz / 225 g pasta", "pasta"), ("1 1/2 cups fresh basil leaves", "fresh basil leaves"),
    ("2-inch piece ginger", "ginger"), ("1 cup plus 2 tbsp flour", "flour"), ("200g flour", "flour"), ("2 to 3 tbsp oil", "oil"),
    ("2 cans of beans", "beans"), ("8 fl. oz cream", "cream"), ("½ cup rice", "rice"), ("1 lb 80/20 ground beef", "ground beef")
] as [(String, String?)] + [
    ("Add 1/2 cup water and stir.", nil), ("1 cup at a time, add the stock.", nil), ("Stir in 2 tbsp butter", nil), ("2 cups", nil)
] {
    check(line, ChipDetails.ingredientName(in: line), name)
}

func heat(_ text: String, _ expected: String, in line: String = "Bake until golden.") {
    check(text, show(details(.temp, text, line).rows), expected)
}
heat("350°F", "Fahrenheit: 350°F | Celsius: 180°C | Gas mark: 4 | Oven heat: Moderate")
heat("180°C", "Fahrenheit: 350°F | Celsius: 180°C | Gas mark: 4 | Oven heat: Moderate")
heat("425 degrees Fahrenheit", "Fahrenheit: 425°F | Celsius: 220°C | Gas mark: 7 | Oven heat: Hot")
heat("200 C", "Fahrenheit: 400°F | Celsius: 200°C | Gas mark: 6 | Oven heat: Hot")
heat("300°F", "Fahrenheit: 300°F | Celsius: 150°C | Gas mark: 2 | Oven heat: Low")
heat("225℉", "Fahrenheit: 225°F | Celsius: 110°C | Gas mark: 1/4 | Oven heat: Very low")
heat("500°F", "Fahrenheit: 500°F | Celsius: 260°C | Gas mark: 10 | Oven heat: Very hot")
heat("350-400°F", "Fahrenheit: 350-400°F | Celsius: 180-200°C | Gas mark: 4-6 | Oven heat: Moderate to hot")
heat("350°F to 375°F", "Fahrenheit: 350-375°F | Celsius: 180-190°C | Gas mark: 4-5 | Oven heat: Moderate")
heat("165°F", "Fahrenheit: 165°F | Celsius: 74°C")
heat("-18°C", "Fahrenheit: 0°F | Celsius: -18°C")
heat("350°F", "Fahrenheit: 350°F | Celsius: 180°C", in: "Heat the oil to 350°F.")
heat("200°C", "Fahrenheit: 400°F | Celsius: 200°C", in: "Cook in the air fryer at 200°C.")
// every gas mark on the dial, from both scales
let marks = ["1/4", "1/2", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10"]
for (index, degrees) in stride(from: 225, through: 500, by: 25).enumerated() {
    check("\(degrees)°F", details(.temp, "\(degrees)°F").rows.first { $0.label == "Gas mark" }?.value, marks[index])
}
for (degrees, mark) in [(110, "1/4"), (130, "1/2"), (140, "1"), (150, "2"), (160, "3"), (170, "3"), (190, "5"), (220, "7"), (230, "8"), (240, "9")] {
    check("\(degrees)°C", details(.temp, "\(degrees)°C").rows.first { $0.label == "Gas mark" }?.value, mark)
}

func time(_ text: String, _ low: Double, _ high: Double? = nil, _ other: String? = nil) {
    guard let duration = ChipDuration(text) else { failures.append("\(text) has no duration"); return }
    check(text, duration.low, low)
    check("\(text) high", duration.high, high)
    check("\(text) other form", duration.otherForm, other)
}
time("10 minutes", 600)
time("10-minute", 600)
time("90 minutes", 5400, nil, "1 hour 30 minutes")
time("1 hour 30 minutes", 5400, nil, "90 minutes")
time("1 hr, 30 mins", 5400, nil, "90 minutes")
time("1 1/2 hours", 5400, nil, "1 hour 30 minutes")
time("1½ hours", 5400, nil, "1 hour 30 minutes")
time("1.5 hrs", 5400, nil, "1 hour 30 minutes")
time("1 hour", 3600, nil, "60 minutes")
time("90 seconds", 90, nil, "1 minute 30 seconds")
time("1 minute and 30 seconds", 90, nil, "90 seconds")
time("10-12 minutes", 600, 720)
time("1 to 2 hours", 3600, 7200, "60 to 120 minutes")
time("60 to 90 minutes", 3600, 5400, "1 hour to 1 hour 30 minutes")
time("36 hours", 129_600, nil, "1 day 12 hours")
time("2 days", 172_800, nil, "48 hours")
time("2 weeks", 1_209_600, nil, "14 days")
time("3 months", 7_776_000)
check("a chip with no number", ChipDuration("minutes") == nil, true)
check("a day counts down", ChipDuration("24 hours")?.canCountDown, true)
check("two days don't", ChipDuration("2 days")?.canCountDown, false)

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/New_York")!
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18, minute: 35))!
func ends(_ seconds: [Double]) -> String {
    ChipDuration.endText(after: seconds, from: now, calendar: calendar, locale: Locale(identifier: "en_US"))
        .replacingOccurrences(of: "\u{202F}", with: " ")
}
check("ends", ends([600]), "6:45 PM")
check("ends in a range", ends([600, 720]), "6:45 PM to 6:47 PM")
check("ends tomorrow", ends([36_000]), "Wed 4:35 AM")
check("ends next week", ends([1_209_600]), "Dec 29 at 6:35 PM")
check("clock", [600, 59.2, 5400, 0].map(ChipDuration.clock), ["10:00", "1:00", "1:30:00", "0:00"])

// the countdown's own arithmetic, on a clock the test moves
var countdown = ChipCountdown(duration: 600)
check("idle", countdown.remaining(at: now), 600)
countdown.pause(at: now)
check("pause before start", countdown.state, .idle)
countdown.start(at: now)
countdown.start(at: now + 60)
check("a minute in", countdown.remaining(at: now + 60), 540)
countdown.pause(at: now + 60)
check("paused", countdown.remaining(at: now + 500), 540)
countdown.start(at: now + 500)
check("resumed", countdown.remaining(at: now + 530), 510)
check("past the end", countdown.remaining(at: now + 5000), 0)
countdown.state = .finished
countdown.start(at: now)
check("started again", countdown.remaining(at: now), 600)
precondition(failures.isEmpty, "\n" + failures.joined(separator: "\n"))

// running timers go on by themselves, ring once each, and stay apart by recipe and line
func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
var rings = 0
let timers = ChipTimers(ring: { rings += 1 })
let chip = InspectedChip(kind: .time, text: "10 minutes", line: "Simmer for 10 minutes.")
let recipe = UUID()
let key = ChipTimers.Key(chip, recipeID: recipe)
let other = ChipTimers.Key(chip, recipeID: UUID())
timers.start(key, duration: 0.4)
timers.start(key, duration: 0.4)
await pause(0.1)
let reopened = timers.countdown(for: ChipTimers.Key(chip, recipeID: recipe), duration: 0.4)
precondition(reopened.isRunning && reopened.remaining(at: .now) < 0.35 && rings == 0)
precondition(timers.countdown(for: other, duration: 0.4).state == .idle)
timers.pause(key)
await pause(0.6)
precondition(rings == 0, "a paused countdown rang")
timers.start(key, duration: 0.4)
timers.start(other, duration: 0.2)
await pause(0.8)
precondition(rings == 2 && timers.countdown(for: key, duration: 0.4).state == .finished, "rang \(rings) times")
timers.reset(key)
precondition(timers.countdown(for: key, duration: 0.4).state == .idle)
timers.start(key, duration: 0.2)
timers.reset(key)
await pause(0.5)
precondition(rings == 2, "a reset countdown rang")

// the started timers come back in the order they need someone, and each opens its own recipe's chip
let staged = ChipTimers(ring: {})
func timer(_ line: String) -> ChipTimers.Key { ChipTimers.Key(InspectedChip(kind: .time, text: "5 minutes", line: line), recipeID: recipe) }
staged.start(timer("late"), duration: 60)
staged.start(timer("soon"), duration: 30)
staged.start(timer("paused"), duration: 5)
staged.pause(timer("paused"))
staged.start(timer("finished"), duration: 0.05)
await pause(0.4)
check("the timers in order", staged.started.map(\.line), ["finished", "soon", "late", "paused"])
staged.reset(timer("finished"))
check("the timers after a reset", staged.started.map(\.line), ["soon", "late", "paused"])
staged.start(timer("paused"), duration: 5)
let seen = staged.started
staged.pause(timer("paused"))
check("the timers under the pointer", staged.started(keeping: seen).map(\.line), ["paused", "soon", "late"])
staged.reset(timer("soon"))
staged.start(timer("new"), duration: 90)
check("a timer gone and one added", staged.started(keeping: seen).map(\.line), ["paused", "late", "new"])
staged.reset(timer("new"))
check("the timers once the pointer leaves", staged.started(keeping: []).map(\.line), ["late", "paused"])
check("the key of a timer's own chip", ChipTimers.Key(timer("late").chip, recipeID: UUID()), timer("late"))

// tags share a column while it fits above the paper, then pile up until the pointer opens the pile
let column = TimerStackLayout(count: 2, clearHeight: 120, isOpen: false)
precondition(!column.isPile && column.frame(1, width: 1000) == CGRect(x: 774, y: 52, width: 210, height: 38) && column.height == 82)
let pile = TimerStackLayout(count: 5, clearHeight: 120, isOpen: false)
precondition(pile.isPile && pile.height == 52 && pile.frame(4, width: 1000).minY == 22 && pile.isVisible(2) && !pile.isVisible(3))
let opened = TimerStackLayout(count: 5, clearHeight: 120, isOpen: true)
precondition(!opened.isPile && opened.frame(4, width: 1000).minY == 184 && opened.isVisible(4))
precondition(!TimerStackLayout(count: 1, clearHeight: 0, isOpen: false).isPile)
precondition(failures.isEmpty, "\n" + failures.joined(separator: "\n"))

print("Units, density, ingredient names, oven heats, durations, end times and countdowns pass")
SWIFT
if rg -q '^import (SwiftUI|AppKit)' Models/ChipDetails.swift; then echo "ChipDetails.swift imports a view framework"; exit 1; fi
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdownIngredientsParser.swift Utilities/RecipeMarkdownFrontmatter.swift \
    Utilities/RecipeMarkdownRecipeParser.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Services/Inference/RecipeLineFormatParser.swift \
    "$out/main.swift" -o "$out/test"
"$out/test"

# the tags in a window that is off the screen
mkdir "$out/view"
cat > "$out/view/main.swift" <<'SWIFT'
import AppKit
import SwiftUI

extension EnvironmentValues {
    @Entry var ingredientContextRecipeID: UUID?
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let recipe = UUID()
let timers = ChipTimers.shared
func key(_ line: String) -> ChipTimers.Key {
    ChipTimers.Key(InspectedChip(kind: .time, text: "10 minutes", line: line), recipeID: recipe)
}
func screen(clearHeight: CGFloat) -> some View {
    Color.white.chipModalHost(timerClearHeight: clearHeight).environment(\.ingredientContextRecipeID, recipe)
}
let hosting = NSHostingView(rootView: screen(clearHeight: 300))
hosting.appearance = NSAppearance(named: .aqua)
let window = NSWindow(
    contentRect: CGRect(x: -3000, y: 0, width: 900, height: 600), styleMask: [.borderless], backing: .buffered, defer: false
)
window.contentView = hosting
window.orderFrontRegardless()
//! SwiftUI fills in its accessibility tree only for an assistive app, and its nodes don't declare NSAccessibilityProtocol
app.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))

struct Element {
    let node: NSObject
    private func read(_ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        return node.responds(to: selector) ? node.perform(selector)?.takeUnretainedValue() : nil
    }
    var label: String? { read("accessibilityLabel") as? String }
    var isButton: Bool { read("accessibilityRole") as? String == NSAccessibility.Role.button.rawValue }
    var all: [Element] {
        [self] + (read("accessibilityChildren") as? [NSObject] ?? []).flatMap { Element(node: $0).all }
    }
    func press() {
        typealias Press = @convention(c) (NSObject, Selector) -> Bool
        let selector = NSSelectorFromString("accessibilityPerformPress")
        precondition(unsafeBitCast(node.method(for: selector), to: Press.self)(node, selector), "\(label ?? "a button") did not take the press")
    }
}
func buttons(_ label: String) -> [Element] { Element(node: hosting).all.filter { $0.isButton && $0.label == label } }
func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    precondition(condition(), what + ", buttons: \(Element(node: hosting).all.filter(\.isButton).compactMap(\.label))")
}
func left(_ line: String) -> TimeInterval { timers.countdown(for: key(line), duration: 600).remaining(at: .now) }

// the ring pauses its timer and goes on from the time left, and the X ends it at any time
timers.start(key("Simmer"), duration: 600)
await until("a running tag has both buttons") { buttons("Pause").count == 1 && buttons("Dismiss").count == 1 }
try? await Task.sleep(for: .milliseconds(300))
buttons("Pause")[0].press()
await until("the ring offers to resume") { buttons("Resume").count == 1 && buttons("Pause").isEmpty }
let held = left("Simmer")
precondition(held < 599.8)
try? await Task.sleep(for: .milliseconds(400))
precondition(left("Simmer") == held, "a paused timer went on")
buttons("Resume")[0].press()
await until("the timer runs again") { buttons("Pause").count == 1 }
precondition(left("Simmer") <= held && left("Simmer") > held - 5, "the timer did not go on from the time left")
precondition(buttons("Close").isEmpty, "the ring opened the modal")

// the tag itself still opens the modal, which takes its place
buttons("Timer, Simmer")[0].press()
await until("the modal opens") { buttons("Close").count == 1 }
precondition(buttons("Timer, Simmer").isEmpty)
buttons("Close")[0].press()
await until("the tag comes back") { buttons("Timer, Simmer").count == 1 && buttons("Close").isEmpty }
buttons("Dismiss")[0].press()
await until("the X takes the tag away") { buttons("Timer, Simmer").isEmpty }
precondition(timers.started.isEmpty && timers.countdown(for: key("Simmer"), duration: 600).state == .idle)

// in a pile only the first tag has buttons over it
for line in ["First", "Second", "Third", "Fourth"] { timers.start(key(line), duration: 600) }
await until("a column gives every tag its buttons") { buttons("Pause").count == 4 && buttons("Dismiss").count == 4 }
hosting.rootView = screen(clearHeight: 60)
await until("the pile leaves only the first tag's buttons") { buttons("Pause").count == 1 && buttons("Dismiss").count == 1 }
timers.started.forEach(timers.reset)

// a timer from a German page speaks German on its tag and in its modal
hosting.rootView = screen(clearHeight: 300)
var german = InspectedChip(kind: .time, text: "10 Minuten", line: "Köcheln", recipeID: recipe)
german.language = .german
timers.start(ChipTimers.Key(german, recipeID: recipe), duration: 600)
await until("the tag speaks German") { buttons("Pausieren").count == 1 && buttons("Entfernen").count == 1 && buttons("Pause").isEmpty }
buttons("Timer, Köcheln")[0].press()
await until("the modal speaks German") { buttons("Schließen").count == 1 && buttons("Zurücksetzen").count == 1 && buttons("Close").isEmpty }
buttons("Schließen")[0].press()
await until("the German tag comes back") { buttons("Timer, Köcheln").count == 1 }
timers.started.forEach(timers.reset)
print("Timer tags pause, resume, open, dismiss, pile up and speak the page's language")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Models/*.swift Utilities/RecipeMarkdownIngredientsParser.swift Utilities/RecipeMarkdownFrontmatter.swift \
    Utilities/RecipeMarkdownRecipeParser.swift Utilities/MarkdownToHTML.swift Utilities/IngredientLineParser.swift \
    Utilities/RecipeFigure.swift Services/Inference/RecipeLineFormatParser.swift \
    Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Views/IngredientCategory+Style.swift Utilities/ThemeStore.swift Views/ChipModal.swift Views/SecondTicks.swift Views/HangingTimers.swift \
    Views/SolarIcon.swift Views/GhostButtonStyle.swift Views/ClickablePointer.swift \
    "$out/view/main.swift" -o "$out/view/test"
"$out/view/test"
