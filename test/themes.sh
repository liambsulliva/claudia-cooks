#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
{
    cat Models/AppTheme.swift Models/IngredientCategory.swift Utilities/ThemeStore.swift Utilities/AppPalette.swift \
        Views/IngredientCategory+Style.swift Models/IngredientCategory+HTML.swift Models/RecipeFramework.swift \
        Views/RecipeFramework+Style.swift Models/RecipeFramework+HTML.swift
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

let mainText = (light: resolved(.ink), dark: resolved(.cream))

//* every opaque colour text can sit on, the see-through fills laid over the window colour
func surfaces(_ palette: ThemePalette, isDark: Bool) -> [(name: String, color: RGBA)] {
    let background = resolved(palette.background)
    return [
        ("background", background),
        ("surface", resolved(palette.surface)),
        ("inset", resolved(palette.inset)),
        ("raised", resolved(palette.raised)),
        ("sidebar", over(resolved(palette.sidebarTint), background)),
        ("dock", over(resolved(palette.dock), background)),
    ] + IngredientCategory.allCases.map {
        ("\($0.title) card", resolved(palette.categoryCard($0.accent, isDark: isDark)))
    }
}

func lowestContrast(_ text: RGBA, on surfaces: [(name: String, color: RGBA)]) -> (name: String, ratio: Double) {
    surfaces
        .map { ($0.name, contrast(over(text, $0.color), $0.color)) }
        .min { $0.1 < $1.1 }!
}

func rounded(_ ratio: Double) -> String { String(format: "%.2f", ratio) }

let themes = ThemeCatalog.all
precondition(themes.count >= 5, "the catalogue holds \(themes.count) themes")
precondition(Set(themes.map(\.id)).count == themes.count && Set(themes.map(\.name)).count == themes.count)
precondition(themes[0] == ThemeCatalog.standard && themes[0].id == "default")
precondition(themes.contains { $0.name == "Midnight Blue" })

precondition(
    ThemeCatalog.standard.light == ThemePalette(
        background: .hex(0xF6EFDE), surface: .hex(0xFFF8E8), inset: .hex(0xFFFAEE), raised: .hex(0xFFF8E8),
        sidebarTint: .hex(0xDCE2CA), dock: .hex(0xFFF8E8), secondaryText: .hex(0x263E32, alpha: 0.86)
    )
)
precondition(
    ThemeCatalog.standard.dark == ThemePalette(
        background: .hex(0x0F0F0F), surface: .hex(0x1C1C1C), inset: .hex(0x0F0F0F), raised: .hex(0x1C1C1C),
        sidebarTint: .hex(0x1A1A1A), dock: .hex(0x212121), secondaryText: .hex(0xF0E6CF, alpha: 0.86),
        cardBase: .hex(0x191919)
    )
)

let slots: [(name: String, path: KeyPath<ThemePalette, ThemeColor>, opaque: Bool)] = [
    ("background", \.background, true), ("surface", \.surface, true), ("inset", \.inset, true),
    ("raised", \.raised, true), ("sidebarTint", \.sidebarTint, false), ("dock", \.dock, true),
    ("secondaryText", \.secondaryText, false),
]
let white = RGBA(red: 1, green: 1, blue: 1, alpha: 1)
let chip = (light: ThemeColor.hex(0xFFFAEE), dark: ThemeColor.hex(0xF0E6CF, alpha: 0.08))
var lowestSign = Double.infinity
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

        let surfaces = surfaces(palette, isDark: isDark)
        let primary = lowestContrast(isDark ? mainText.dark : mainText.light, on: surfaces)
        precondition(primary.ratio >= 4.5, "\(label) text on \(primary.name) is \(primary.ratio) to 1")
        lowestPrimary = min(lowestPrimary, primary.ratio)

        let secondary = lowestContrast(resolved(palette.secondaryText), on: surfaces)
        precondition(secondary.ratio >= 4.5, "\(label) secondary text on \(secondary.name) is \(secondary.ratio) to 1")
        precondition(secondary.ratio < primary.ratio, "\(label) secondary text is as strong as the main text")
        if isDark {
            lowestDarkSecondary = min(lowestDarkSecondary, secondary.ratio)
        } else {
            lowestLightSecondary = min(lowestLightSecondary, secondary.ratio)
        }

        // a category's own color writes on its card, and main text on a chip there
        for category in IngredientCategory.allCases {
            let card = resolved(palette.categoryCard(category.accent, isDark: isDark))
            let sign = contrast(resolved(isDark ? category.accent : category.deep), card)
            precondition(sign >= 4.5, "\(label) \(category.title) heading is \(sign) to 1")
            lowestSign = min(lowestSign, sign)
            let fill = over(resolved(isDark ? chip.dark : chip.light), card)
            let text = contrast(isDark ? mainText.dark : mainText.light, fill)
            precondition(text >= 4.5, "\(label) \(category.title) chip is \(text) to 1")
        }
    }
}

// ink writes on every filled chip and card, and the deep colors on the paper
var lowestInk = Double.infinity
let fills = IngredientCategory.allCases.map { ($0.title, $0.accent) } + RecipeFramework.allCases.map { ("\($0)", $0.accent) }
    + [("selected row", .hex(0xCBBB81)), ("selected switch", .hex(0xB9C49C)), ("dark selected switch", .hex(0xA7B48C))]
for (name, fill) in fills {
    let ratio = contrast(mainText.light, resolved(fill))
    precondition(ratio >= 4.5, "ink on \(name) is \(ratio) to 1")
    lowestInk = min(lowestInk, ratio)
}
for deep in IngredientCategory.allCases.map(\.deep) + RecipeFramework.allCases.map(\.deep) {
    precondition(contrast(resolved(deep), white) >= 4.5)
}

// the recipe page repeats the app's colors, apart from the three stronger ones in the macro ring
func hex(_ color: ThemeColor) -> String {
    String(format: "#%02X%02X%02X", Int((color.red * 255).rounded()), Int((color.green * 255).rounded()), Int((color.blue * 255).rounded()))
}
for framework in RecipeFramework.allCases {
    precondition(framework.htmlAccentHex == hex(framework.deep), "\(framework) differs on the recipe page")
}
let ring: Set<IngredientCategory> = [.protein, .carbs, .fats]
for category in IngredientCategory.allCases where !ring.contains(category) {
    precondition(category.htmlAccentHex == hex(category.accent), "\(category.title) differs on the recipe page")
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
    "Themes \(themes.count), colours \(colours), lowest text contrast \(rounded(lowestPrimary)),",
    "secondary \(rounded(lowestDarkSecondary)) dark and \(rounded(lowestLightSecondary)) light,",
    "headings on cards \(rounded(lowestSign)), ink on fills \(rounded(lowestInk))"
)
SWIFT
} | swift -
