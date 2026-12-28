//
//  PreferencesPage.swift
//  claudia-cooks-ios
//

import SwiftUI

struct PreferencesPage: View {
    @State private var notes = RecipePreferenceCache.cachedPreferenceBullets()
    @State private var isClearing = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                PageTitle(title: "Saved preferences", back: "Settings")
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Claudia learns up to \(RecipePreferenceCache.maxPromptBullets) notes from your edits and uses them in new recipes.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appSecondaryText)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .background(Color.appBand)
            List {
                // the button is in the footer, since a row is clipped to the rounded corners of its section
                Section {
                    ForEach(notes, id: \.self) { note in
                        Text(note)
                            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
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
            .listStyle(.insetGrouped)
            .contentMargins(.horizontal, 16)
            .contentMargins(.top, 16, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
        .fixedBand(height: 1)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        withAnimation { notes = RecipePreferenceCache.cachedPreferenceBullets() }
    }
}
