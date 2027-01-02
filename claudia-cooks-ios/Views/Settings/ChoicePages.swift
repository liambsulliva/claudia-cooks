//
//  ChoicePages.swift
//  claudia-cooks-ios
//

import SwiftUI

struct ThemePage: View {
    private let store = ThemeStore.shared

    var body: some View {
        Page(title: "Theme", back: "Settings") {
            VStack(spacing: 8) {
                ForEach(ThemeCatalog.all) { theme in
                    row(theme)
                }
            }
        }
    }

    private func row(_ theme: AppTheme) -> some View {
        let isPicked = store.selection.keptID == theme.id

        return Button { store.keep(theme.id) } label: {
            HStack(spacing: 14) {
                // the light half of the theme beside the dark one
                HStack(spacing: 0) {
                    Color(nsColor: theme.light.sidebarTint.nsColor)
                    Color(nsColor: theme.dark.surface.nsColor)
                }
                .background(.white)
                .frame(width: 72, height: 48)
                .clipShape(.leaf(4, 14))
                .overlay { UnevenRoundedRectangle.leaf(4, 14).strokeBorder(Color.appText.opacity(0.18), lineWidth: 1) }
                Text(theme.name)
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                PickedMark(isPicked: isPicked)
            }
            .padding(.leading, 8)
            .padding(.trailing, 16)
            .frame(minHeight: 64)
            .background(Color.appSurface, in: .leaf(6, 20))
            .contentShape(.leaf(6, 20))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

struct UnitsPage: View {
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var units: CookingMeasurementSystem?

    var body: some View {
        Page(title: "Measurement units", back: "Settings") {
            // the size class is the sheet's own here
            Text(UIDevice.current.userInterfaceIdiom == .pad
                 ? "Choose the units for new recipes and for the recipe open in the editor."
                 : "Choose units for new recipes here or change them on a saved recipe.")
                .font(.subheadline)
                .foregroundStyle(Color.appSecondaryText)
                .padding(.bottom, 16)
            Card {
                CardChoice(title: "No preference", isPicked: units == nil) { units = nil }
                ForEach(CookingMeasurementSystem.allCases) { system in
                    CardChoice(
                        title: system.settingsTitle,
                        detail: system == .metric ? "Grams, milliliters and °C" : "Cups, tablespoons, ounces and °F",
                        isPicked: units == system
                    ) { units = system }
                }
            }
        }
    }
}

struct LanguagePage: View {
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey)
    private var picked = RecipeGenerationLanguagePreferenceStore.defaultChoice
    @State private var search = ""

    var body: some View {
        let languages = RecipeGenerationLanguage.menuOrder.filter { $0.matches(search) }

        Page(title: "Recipe language", back: "Settings") {
            SearchField(text: $search)
                .padding(.bottom, 14)

            if languages.isEmpty {
                Text("No matching languages")
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.horizontal, 16)
            } else {
                Card {
                    if search.isEmpty {
                        CardChoice(
                            title: "Same as this \(UIDevice.current.model)",
                            detail: RecipeLanguageChoice.mac.language.nativeName,
                            isPicked: picked == .mac
                        ) { picked = .mac }
                    }
                    ForEach(languages) { language in
                        CardChoice(
                            title: language.nativeName,
                            detail: language.nativeName == language.promptLanguageName ? nil : language.promptLanguageName,
                            isPicked: picked == .language(language)
                        ) { picked = .language(language) }
                    }
                }
            }
        }
        .onChange(of: picked) { RecipeGenerationService.recipeLanguageDidChange() }
    }
}

struct SearchField: View {
    @Binding var text: String
    var fill = Color.appSidebarTint

    var body: some View {
        HStack(spacing: 8) {
            SolarIcon("solar-magnifer", size: 18)
                .accessibilityHidden(true)
            TextField("Search", text: $text, prompt: Text("Search").foregroundStyle(Color.appSecondaryText))
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 32, height: 40)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Clear search")
            }
        }
        .motion(Motion.color, value: text.isEmpty)
        .foregroundStyle(Color.appSecondaryText)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background(fill, in: .capsule)
    }
}
