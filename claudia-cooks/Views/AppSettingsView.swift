//
//  AppSettingsView.swift
//  claudia-cooks
//

import SwiftUI

struct AppSettingsView: View {
    var body: some View {
        TabView {
            ModelSettingsView()
                .tabItem {
                    Label("Models", systemImage: "cpu")
                }

            GeneralSettingsView()
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            ThemeSettingsView()
                .tabItem {
                    Label("Themes", systemImage: "paintpalette")
                }
        }
        .frame(width: 780, height: 620)
        .background(Color.appBackground)
        .themedWindowBackground()
    }
}

private struct GeneralSettingsView: View {
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?
    @AppStorage(RecipeGenerationLanguagePreferenceStore.userDefaultsKey)
    private var recipeLanguage = RecipeGenerationLanguagePreferenceStore.defaultChoice
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @AppStorage(PriceEstimatesPreferenceStore.userDefaultsKey) private var priceEstimatesEnabled = false
    @State private var savedPreferences: [String] = RecipePreferenceCache.cachedPreferenceBullets()
    @State private var showClearPreferencesConfirm = false
    @State private var preferenceError: String?

    var body: some View {
        Form {
            Section("Saved Preferences") {
                Text("Claudia learns up to \(RecipePreferenceCache.maxPromptBullets) cooking notes from your recipe edits and includes them in future generations.")
                    .foregroundStyle(Color.appSecondaryText)

                if savedPreferences.isEmpty {
                    Text("No saved preferences yet.")
                        .foregroundStyle(Color.appSecondaryText)
                } else {
                    ForEach(Array(savedPreferences.enumerated()), id: \.offset) { index, bullet in
                        HStack(alignment: .top, spacing: 10) {
                            Text(bullet)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button(role: .destructive) {
                                removePreference(at: index)
                            } label: {
                                Label("Remove Preference", systemImage: "xmark.circle.fill")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .clickablePointer()
                            .foregroundStyle(Color.appSecondaryText)
                            .help("Remove this preference note")
                        }
                    }

                    HStack {
                        Text("\(savedPreferences.count) / \(RecipePreferenceCache.maxPromptBullets) cached notes")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.appSecondaryText)

                        Spacer()

                        Button("Clear Preferences", role: .destructive) {
                            showClearPreferencesConfirm = true
                        }
                        .clickablePointer()
                        .controlSize(.small)
                    }
                }

                if let preferenceError {
                    Label(preferenceError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }

            Section("Nutrition") {
                Text("When enabled, Claudia estimates per-serving calories, protein, carbs, and fat after generating the recipe.")
                    .foregroundStyle(Color.appSecondaryText)

                Toggle("Macro calculations", isOn: $macroCalculationsEnabled)

                FoodDataRow(set: .nutrition)
            }

            Section("Prices") {
                Text("Claudia estimates what a recipe costs from US average grocery prices.")
                    .foregroundStyle(Color.appSecondaryText)

                let hasPrices = FoodDataStore.shared.has(.prices)
                Toggle("Price estimates", isOn: hasPrices ? $priceEstimatesEnabled : .constant(false))
                    .disabled(!hasPrices)

                FoodDataRow(set: .prices)
            }

            Section("Recipe Language") {
                Text("Claudia writes recipes in this language, even when you type a request in another one.")
                    .foregroundStyle(Color.appSecondaryText)

                RecipeLanguagePicker(selection: $recipeLanguage)
                    .onChange(of: recipeLanguage) {
                        RecipeGenerationService.recipeLanguageDidChange()
                    }
            }

            Section("Recipe Measurements") {
                Text("Choose the units for new recipes and for the recipe open in the editor.")
                    .foregroundStyle(Color.appSecondaryText)

                Picker("Measurement units", selection: $preferredMeasurementSystem) {
                    Text("No preference").tag(Optional<CookingMeasurementSystem>.none)

                    ForEach(CookingMeasurementSystem.allCases) { system in
                        Text(system.settingsTitle).tag(Optional(system))
                    }
                }
                .pickerStyle(.radioGroup)

                if let preferredMeasurementSystem {
                    Text(preferredMeasurementSystem.settingsDetail)
                        .font(.callout)
                        .foregroundStyle(Color.appSecondaryText)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(24)
        .onAppear {
            savedPreferences = RecipePreferenceCache.cachedPreferenceBullets()
            FoodDataStore.shared.clearResults()
        }
        .confirmationDialog(
            "Clear Saved Preferences?",
            isPresented: $showClearPreferencesConfirm,
            titleVisibility: .visible
        ) {
            Button("Clear Preferences", role: .destructive) {
                clearAllPreferences()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes all saved cooking preference notes from cache.md.")
        }
    }

    private func removePreference(at index: Int) {
        do {
            try RecipePreferenceCache.removePreferenceBullet(at: index)
            savedPreferences = RecipePreferenceCache.cachedPreferenceBullets()
            preferenceError = nil
        } catch {
            preferenceError = error.localizedDescription
        }
    }

    private func clearAllPreferences() {
        do {
            try RecipePreferenceCache.clearPreferences()
            savedPreferences = []
            preferenceError = nil
        } catch {
            preferenceError = error.localizedDescription
        }
    }
}

#Preview {
    AppSettingsView()
}
