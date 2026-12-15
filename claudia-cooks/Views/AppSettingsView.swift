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
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @AppStorage(CookingMeasurementPreferenceStore.userDefaultsKey)
    private var preferredMeasurementSystem: CookingMeasurementSystem?
    @State private var preferredGenerationLanguage = RecipeGenerationLanguagePreferenceStore.preferredLanguage
    @AppStorage(MacroCalculationsPreferenceStore.userDefaultsKey) private var macroCalculationsEnabled = true
    @AppStorage(RecipeAnimationsPreferenceStore.userDefaultsKey) private var showsRecipeAnimations = true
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
            }

            Section("Recipe Animations") {
                Text("Draws each recipe's main ingredients as a small scene above the ingredient list.")
                    .foregroundStyle(Color.appSecondaryText)

                Toggle("Show recipe animations", isOn: $showsRecipeAnimations)
            }

            Section("Recipe Language") {
                Text("Choose the language Claudia uses for titles, ingredients, steps, and tips.")
                    .foregroundStyle(Color.appSecondaryText)

                SettingsMenuPicker(
                    title: "Generation language",
                    items: RecipeGenerationLanguage.allCases.map { PopupMenuItem(value: $0, title: $0.settingsTitle) },
                    selection: $preferredGenerationLanguage
                )
                .onChange(of: preferredGenerationLanguage) { _, newValue in
                    RecipeGenerationLanguagePreferenceStore.preferredLanguage = newValue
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

            Section("Ingredient Catalog") {
                Text("Catalog edits are saved locally and update the builder, variant menus, recipe prompts, and ingredient graph matching.")
                    .foregroundStyle(Color.appSecondaryText)

                Button("Reset Entire Catalog", role: .destructive) {
                    ingredientCatalog.resetCatalog()
                }
                .clickablePointer()
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(24)
        .onAppear {
            savedPreferences = RecipePreferenceCache.cachedPreferenceBullets()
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
        .environment(IngredientCatalogStore())
}
