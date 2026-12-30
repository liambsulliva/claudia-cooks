//
//  PreferencesPage.swift
//  claudia-cooks-ios
//

import SwiftUI

struct PreferencesPage: View {
    @State private var notes = RecipePreferenceCache.cachedPreferenceBullets()
    @State private var isClearing = false
    @State private var error: String?
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                PageTitle(title: "Saved preferences", back: "Settings")
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                if !textSize.isAccessibilitySize {
                    explanation.padding(.bottom, 16)
                }
            }
            .padding(.horizontal, 16)
            .background(Color.appBand)
            List {
                if textSize.isAccessibilitySize {
                    explanation
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                // the button is in the footer, since a row is clipped to the rounded corners of its section
                Section {
                    ForEach(RecipePreferenceCache.listed(notes)) { note in
                        Text(note.text)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .listRowInsets(EdgeInsets())
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                    }
                    .onDelete { rows in
                        change { for row in rows.reversed() { try RecipePreferenceCache.removePreferenceBullet(at: row) } }
                    }
                    .listRowBackground(Color.appSurface)
                    .listRowSeparatorTint(Color.appText.opacity(0.09))
                } footer: {
                    VStack(alignment: .leading, spacing: 14) {
                        if !notes.isEmpty {
                            Button("Clear preferences") { isClearing = true }
                                .buttonStyle(.slim(.destructive))
                                .confirmationDialog("Clear saved preferences?", isPresented: $isClearing, titleVisibility: .visible) {
                                    Button("Clear preferences", role: .destructive) {
                                        change { try RecipePreferenceCache.clearPreferences() }
                                    }
                                }
                        }
                        if let error {
                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(Color.appWarning)
                        }
                    }
                    .padding(.top, 14)
                    .listRowInsets(EdgeInsets())
                }
            }
            .motion(value: error)
            .listStyle(.insetGrouped)
            .contentMargins(.horizontal, 16)
            .contentMargins(.top, 16, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
        .fixedBand(height: 1)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var explanation: some View {
        Text("Claudia learns up to \(RecipePreferenceCache.maxPromptBullets) notes from your edits and uses them in new recipes.")
            .font(.subheadline)
            .foregroundStyle(Color.appSecondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        withAnimation(reduceMotion ? nil : .default) { notes = RecipePreferenceCache.cachedPreferenceBullets() }
    }
}
