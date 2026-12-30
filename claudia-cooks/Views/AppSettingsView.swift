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
        .foregroundStyle(Color.appText)
        .tint(.appControl)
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
    @State private var savedPreferences: [String] = RecipePreferenceCache.cachedPreferenceBullets()
    @State private var showClearPreferencesConfirm = false
    @State private var preferenceError: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsPage {
            SettingsSection("Saved Preferences") {
                Text("Claudia learns up to \(RecipePreferenceCache.maxPromptBullets) cooking notes from your recipe edits and includes them in future generations.")
                    .foregroundStyle(Color.appSecondaryText)

                if savedPreferences.isEmpty {
                    Text("No saved preferences yet.")
                        .foregroundStyle(Color.appSecondaryText)
                } else {
                    ForEach(RecipePreferenceCache.listed(savedPreferences)) { bullet in
                        HStack(alignment: .top, spacing: 10) {
                            Text(bullet.text)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button(role: .destructive) {
                                removePreference(at: bullet.index)
                            } label: {
                                Label("Remove Preference", systemImage: "xmark.circle.fill")
                                    .labelStyle(.iconOnly)
                                    .modifier(HoverInk())
                            }
                            .buttonStyle(.press)
                            .clickablePointer()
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
                        .buttonStyle(.leaf(.destructive))
                        .clickablePointer()
                    }
                }

                if let preferenceError {
                    Label(preferenceError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(Color.appWarning)
                }
            }

            SettingsSection("Nutrition") {
                Text("When enabled, Claudia estimates per-serving calories, protein, carbs, and fat after generating the recipe.")
                    .foregroundStyle(Color.appSecondaryText)

                Toggle("Macro calculations", isOn: $macroCalculationsEnabled)
            }

            SettingsSection("Recipe Language") {
                Text("Claudia writes recipes in this language, even when you type a request in another one.")
                    .foregroundStyle(Color.appSecondaryText)

                RecipeLanguagePicker(selection: $recipeLanguage)
                    .onChange(of: recipeLanguage) {
                        RecipeGenerationService.recipeLanguageDidChange()
                    }
            }

            SettingsSection("Recipe Measurements") {
                Text("Choose the units for new recipes and for the recipe open in the editor.")
                    .foregroundStyle(Color.appSecondaryText)

                HStack(alignment: .top, spacing: 12) {
                    Text("Measurement units")
                        .accessibilityHidden(true)
                    Spacer(minLength: 12)
                    Picker("Measurement units", selection: $preferredMeasurementSystem) {
                        Text("No preference").tag(Optional<CookingMeasurementSystem>.none)

                        ForEach(CookingMeasurementSystem.allCases) { system in
                            Text(system.settingsTitle).tag(Optional(system))
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                }

                if let preferredMeasurementSystem {
                    Text(preferredMeasurementSystem.settingsDetail)
                        .font(.callout)
                        .foregroundStyle(Color.appSecondaryText)
                }
            }
        }
        .motion(value: preferredMeasurementSystem)
        .motion(value: preferenceError)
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
            withAnimation(reduceMotion ? nil : Motion.swap) {
                savedPreferences = RecipePreferenceCache.cachedPreferenceBullets()
            }
            preferenceError = nil
        } catch {
            preferenceError = error.localizedDescription
        }
    }

    private func clearAllPreferences() {
        do {
            try RecipePreferenceCache.clearPreferences()
            withAnimation(reduceMotion ? nil : Motion.swap) { savedPreferences = [] }
            preferenceError = nil
        } catch {
            preferenceError = error.localizedDescription
        }
    }
}

#Preview {
    AppSettingsView()
}
