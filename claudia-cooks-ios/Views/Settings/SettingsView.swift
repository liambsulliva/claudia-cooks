//
//  SettingsView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct SettingsView: View {
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var units: CookingMeasurementSystem?
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey)
    private var language = RecipeGenerationLanguagePreferenceStore.defaultChoice
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var countsMacros = true
    @State private var preferenceCount = 0
    @State private var models = MLXModelSettingsViewModel.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        Page(title: "Settings", back: "Recipes") {
            Card {
                CardLink(title: "Model", icon: RowIcon(name: "solar-cpu", color: .produce), value: MLXModelCatalog.option(for: models.selectedModelName).shortName, screen: .model)
                CardLink(title: "Theme", icon: RowIcon(name: "solar-palette", color: .aromatics), value: ThemeStore.shared.selection.active.name, screen: .theme)
            }
            Card {
                CardLink(title: "Recipe language", icon: RowIcon(name: "solar-global", color: .dairy), value: language.language.nativeName, screen: .language)
                CardLink(title: "Measurement units", icon: RowIcon(name: "solar-ruler", color: .carbs), value: units?.settingsTitle ?? "No preference", screen: .units)
                CardToggle(title: "Macro calculations", icon: RowIcon(name: "solar-pie-chart", color: .fats), isOn: $countsMacros)
                CardLink(title: "Saved preferences", icon: RowIcon(name: "solar-heart", color: .protein), value: "\(preferenceCount)", screen: .preferences)
            }
            Card {
                Button { openURL(URL(string: "https://buymeacoffee.com/liambsulliva")!) } label: {
                    CardRow(title: "Buy me a coffee", icon: RowIcon(name: "solar-cup-hot", color: .acids)) {}
                }
                .buttonStyle(.cardRow)
                CardLink(title: "Credits", icon: RowIcon(name: "solar-document-text", color: .liquids), screen: .credits)
            }
        }
        .onAppear { preferenceCount = RecipePreferenceCache.cachedPreferenceBullets().count }
    }
}

struct CardToggle: View {
    let title: String
    var icon: RowIcon?
    @Binding var isOn: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                if let icon, !textSize.isAccessibilitySize { RowIconView(icon: icon) }
                Text(title)
            }
        }
        .tint(.appControl)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
    }
}

extension MLXModelOption {
    //* the name without the engine it runs on, which is always the same one
    var shortName: String { isCustom ? displayName : "Gemma 4 26B" }
}

//* the pages settings leads to, wherever settings itself is shown
struct SettingsDestination: View {
    let screen: AppScreen
    let session: RecipeSessionController

    var body: some View {
        switch screen {
        case .settings: SettingsView()
        case .model: ModelPage(setup: session.mlxSetup)
        case .theme: ThemePage()
        case .language: LanguagePage()
        case .units: UnitsPage()
        case .preferences: PreferencesPage()
        case .credits: CreditsPage()
        case .newRecipe, .recipe: EmptyView()
        }
    }
}
