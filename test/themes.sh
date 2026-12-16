#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
{
    cat Models/AppTheme.swift Models/IngredientCategory.swift Utilities/ThemeStore.swift Utilities/AppPalette.swift \
        Views/IngredientCategory+Style.swift
    cat <<'SWIFT'

struct RGBA { var red, green, blue, alpha: Double }

func resolved(_ color: ThemeColor) -> RGBA {
    RGBA(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
}

func over(_ top: RGBA, _ bottom: RGBA) -> RGBA {
    RGBA(
        red: top.red * top.alpha + bottom.red * (1 - top.alpha),
        green: top.green * top.alpha + bottom.green * (1 - top.alpha),
        blue: top.blue * top.alpha + bottom.blue * (1 - top.alpha),
        alpha: 1
    )
}

func luminance(_ color: RGBA) -> Double {
    func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
}

func contrast(_ first: RGBA, _ second: RGBA) -> Double {
    let lighter = max(luminance(first), luminance(second))
    let darker = min(luminance(first), luminance(second))
    return (lighter + 0.05) / (darker + 0.05)
}

// the system label colours, the app draws its main text in the first and no longer draws the second
let primaryText = (light: RGBA(red: 0, green: 0, blue: 0, alpha: 0.85), dark: RGBA(red: 1, green: 1, blue: 1, alpha: 0.85))
let systemSecondaryText = (light: RGBA(red: 0, green: 0, blue: 0, alpha: 0.5), dark: RGBA(red: 1, green: 1, blue: 1, alpha: 0.55))

//* every opaque colour text can sit on, the see-through fills laid over the window colour
func surfaces(_ palette: ThemePalette) -> [(name: String, color: RGBA)] {
    let background = resolved(palette.background)
    return [
        ("background", background),
        ("surface", resolved(palette.surface)),
        ("inset", resolved(palette.inset)),
        ("raised", resolved(palette.raised)),
        ("sidebar", over(resolved(palette.sidebarTint), background)),
        ("dock", over(resolved(palette.dock), background)),
    ]
}

func lowestContrast(_ text: RGBA, on palette: ThemePalette) -> (name: String, ratio: Double) {
    surfaces(palette)
        .map { ($0.name, contrast(over(text, $0.color), $0.color)) }
        .min { $0.1 < $1.1 }!
}

func rounded(_ ratio: Double) -> String { String(format: "%.2f", ratio) }

let themes = ThemeCatalog.all
precondition(themes.count >= 5, "the catalogue holds \(themes.count) themes")
precondition(Set(themes.map(\.id)).count == themes.count && Set(themes.map(\.name)).count == themes.count)
precondition(themes[0] == ThemeCatalog.standard && themes[0].id == "default")
precondition(themes.contains { $0.name == "Midnight Blue" })

// the default theme is white and grey in its light half
precondition(
    ThemeCatalog.standard.light == ThemePalette(
        background: .hex(0xFFFFFF), surface: .hex(0xFFFFFF), inset: .hex(0xFFFFFF), raised: .hex(0xFFFFFF),
        sidebarTint: .hex(0xEDEDED, alpha: 0.5), dock: .hex(0xF4F4F4),
        secondaryText: ThemeColor(red: 0, green: 0, blue: 0, alpha: 0.6)
    )
)
precondition(
    ThemeCatalog.standard.dark == ThemePalette(
        background: .hex(0x111111), surface: .hex(0x222222), inset: .hex(0x0C0C0C), raised: .hex(0x1C1C1C),
        sidebarTint: .hex(0x111111, alpha: 0.7), dock: .hex(0x1C1C1C),
        secondaryText: ThemeColor(red: 1, green: 1, blue: 1, alpha: 0.55)
    )
)

let slots: [(name: String, path: KeyPath<ThemePalette, ThemeColor>, opaque: Bool)] = [
    ("background", \.background, true), ("surface", \.surface, true), ("inset", \.inset, true),
    ("raised", \.raised, true), ("sidebarTint", \.sidebarTint, false), ("dock", \.dock, true),
    ("secondaryText", \.secondaryText, false),
]
// the system's light secondary label is black at half strength, which stops at 3.98 to 1 on white
let white = RGBA(red: 1, green: 1, blue: 1, alpha: 1)
precondition(contrast(over(systemSecondaryText.light, white), white) < 4.5)

//* any light colour with more red than blue, however faint, since cream, beige and yellow all have that
func isWarm(_ color: RGBA) -> Bool {
    color.red - color.blue > 0.001
}

// the creams the app once drew, and what its sidebar and Protein card turned into over them
for cream: UInt32 in [0xFAF5EC, 0xFAF8F4, 0xF8F7F3, 0xEDE8DF, 0xFEFCFB, 0xF7FAF5] {
    precondition(isWarm(resolved(.hex(cream))), "\(String(cream, radix: 16)) passes as neutral")
}
precondition(!isWarm(white) && !isWarm(resolved(.hex(0xE6EEFB))))
var washes = 0
var lowestPrimary = Double.infinity
var lowestDarkSecondary = Double.infinity
var lowestLightSecondary = Double.infinity
var colours = 0

for theme in themes {
    for (half, palette, isDark) in [("light", theme.light, false), ("dark", theme.dark, true)] {
        let label = "\(theme.name) \(half)"

        for slot in slots {
            let color = palette[keyPath: slot.path]
            let value = resolved(color)
            precondition(
                [value.red, value.green, value.blue, value.alpha].allSatisfy { (0...1).contains($0) },
                "\(label) \(slot.name) is out of range"
            )
            precondition(!slot.opaque || value.alpha == 1, "\(label) \(slot.name) must be opaque")
            colours += 1
        }

        let window = luminance(resolved(palette.background))
        precondition(isDark ? window < 0.02 : window > 0.8, "\(label) window colour sits in the wrong half")

        let primary = lowestContrast(isDark ? primaryText.dark : primaryText.light, on: palette)
        precondition(primary.ratio >= 4.5, "\(label) text on \(primary.name) is \(primary.ratio) to 1")
        lowestPrimary = min(lowestPrimary, primary.ratio)

        let secondary = lowestContrast(resolved(palette.secondaryText), on: palette)
        precondition(secondary.ratio >= 4.5, "\(label) secondary text on \(secondary.name) is \(secondary.ratio) to 1")
        precondition(secondary.ratio < primary.ratio, "\(label) secondary text is as strong as the main text")
        if isDark {
            // the dark halves keep the strength the system label had
            precondition(palette.secondaryText == ThemeColor(red: 1, green: 1, blue: 1, alpha: 0.55), "\(label) secondary text moved")
            lowestDarkSecondary = min(lowestDarkSecondary, secondary.ratio)
        } else {
            // a theme other than the default has a colour of its own, and only espresso's is brown
            let background = resolved(palette.background)
            let channels = [background.red, background.green, background.blue]
            precondition(theme == ThemeCatalog.standard || channels.max()! - channels.min()! > 0.02, "\(label) looks grey")
            if theme == ThemeCatalog.espresso {
                precondition(surfaces(palette).allSatisfy { isWarm($0.color) }, "\(label) is not brown")
                lowestLightSecondary = min(lowestLightSecondary, secondary.ratio)
                continue
            }
            for surface in surfaces(palette) {
                precondition(!isWarm(surface.color), "\(label) \(surface.name) is warm")
            }
            // the content behind the sidebar shows through, so the tint's own hue is checked as well as its mix
            let tint = resolved(palette.sidebarTint)
            precondition(!isWarm(tint), "\(label) sidebar tint is warm")
            precondition((0.4...0.65).contains(tint.alpha), "\(label) sidebar tint is \(tint.alpha) strong")

            // only the carbs card may look cream
            for category in IngredientCategory.allCases where category != .carbs {
                var wash = resolved(category.surfaceTint(isDark: false))
                wash.alpha = 0.05
                precondition(!isWarm(over(wash, resolved(palette.background))), "\(label) \(category.title) card is warm")
                washes += 1
            }
            lowestLightSecondary = min(lowestLightSecondary, secondary.ratio)
        }
    }
}

// carbs keep their own accent, and the dark halves keep every accent
precondition(IngredientCategory.carbs.surfaceTint(isDark: false) == IngredientCategory.carbs.accent)
precondition(isWarm(resolved(IngredientCategory.carbs.accent)))
for category in IngredientCategory.allCases {
    precondition(category.surfaceTint(isDark: true) == category.accent)
}

// no two themes share a window colour in either half
for half in [\AppTheme.light, \AppTheme.dark] {
    let windows = themes.map { theme -> String in
        let color = resolved(theme[keyPath: half].background)
        return "\(color.red) \(color.green) \(color.blue)"
    }
    precondition(Set(windows).count == themes.count, "two themes share a window colour")
}

// these three set the sidebar apart with a darker one
for theme in [ThemeCatalog.midnightBlue, ThemeCatalog.sage, ThemeCatalog.plum] {
    for (half, palette, least) in [("light", theme.light, 1.2), ("dark", theme.dark, 1.05)] {
        let background = resolved(palette.background)
        let sidebar = over(resolved(palette.sidebarTint), background)
        let ratio = contrast(sidebar, background)
        precondition(luminance(sidebar) < luminance(background) && ratio >= least, "\(theme.name) \(half) sidebar is \(ratio) to 1")
        print(theme.name, half, "sidebar", rounded(ratio), "to 1")
    }
}

// a missing or unknown stored id falls back to the default
precondition(ThemeSelection(storedID: nil).active == ThemeCatalog.standard)
precondition(ThemeSelection(storedID: "retired-theme").keptID == "default")
precondition(ThemeSelection(storedID: "plum").active == ThemeCatalog.plum)

// a preview shows without being kept, and cancelling puts the kept theme back
var selection = ThemeSelection(storedID: "espresso")
selection.preview("midnight-blue")
precondition(selection.active == ThemeCatalog.midnightBlue && selection.keptID == "espresso")
selection.cancelPreview()
precondition(selection.active == ThemeCatalog.espresso && selection.previewedID == nil)
selection.preview("no-such-theme")
precondition(selection.active == ThemeCatalog.standard && selection.keptID == "espresso")
selection.keep("sage")
precondition(selection.active == ThemeCatalog.sage && selection.keptID == "sage" && selection.previewedID == nil)

// the arrow keys start from the theme showing and stop at both ends
selection = ThemeSelection(storedID: "default")
selection.movePreview(by: -1)
precondition(selection.active == themes[0] && selection.keptID == "default")
for index in 1..<themes.count {
    selection.movePreview(by: 1)
    precondition(selection.active == themes[index])
}
selection.movePreview(by: 1)
precondition(selection.active == themes[themes.count - 1] && selection.keptID == "default")
selection.movePreview(by: -1)
precondition(selection.active == themes[themes.count - 2])

print(
    "Themes \(themes.count), colours \(colours), neutral card washes \(washes), lowest text contrast \(rounded(lowestPrimary)),",
    "secondary \(rounded(lowestDarkSecondary)) dark and \(rounded(lowestLightSecondary)) light"
)
SWIFT
} | swift -
