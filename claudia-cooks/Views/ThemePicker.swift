//
//  ThemePicker.swift
//  claudia-cooks
//

import SwiftUI

struct ThemeSettingsView: View {
    var body: some View {
        Form {
            Section("Theme") {
                Text("Each theme has a light and a dark half, and your Mac's appearance picks which one shows.")
                    .foregroundStyle(Color.appSecondaryText)

                ThemePicker()

                Text("Point at a theme or use the arrow keys to try it. Click or press Return to keep it, and press Escape to go back.")
                    .font(.callout)
                    .foregroundStyle(Color.appSecondaryText)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(24)
    }
}

struct ThemePicker: View {
    @FocusState private var isFocused: Bool

    private var store: ThemeStore { .shared }

    var body: some View {
        let selection = store.selection

        VStack(spacing: 2) {
            ForEach(ThemeCatalog.all) { theme in
                Button {
                    store.keep(theme.id)
                    isFocused = true
                } label: {
                    ThemePickerRow(
                        theme: theme,
                        isKept: theme.id == selection.keptID,
                        isHighlighted: theme.id == selection.previewedID
                    )
                }
                .buttonStyle(.plain)
                .clickablePointer()
                .onHover { isHovering in
                    if isHovering {
                        store.preview(theme.id)
                    }
                }
                .accessibilityLabel(theme.name)
                .accessibilityValue(theme.id == selection.keptID ? "Current theme" : "")
                .accessibilityHint("Keeps this theme.")
                .accessibilityAddTraits(theme.id == selection.keptID ? .isSelected : [])
            }
        }
        .onHover { isHovering in
            if !isHovering {
                store.cancelPreview()
            }
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) {
            store.movePreview(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            store.movePreview(by: 1)
            return .handled
        }
        .onKeyPress(.return) {
            guard let previewedID = store.selection.previewedID else {
                return .ignored
            }
            store.keep(previewedID)
            return .handled
        }
        .onKeyPress(.escape) {
            guard store.selection.previewedID != nil else {
                return .ignored
            }
            store.cancelPreview()
            return .handled
        }
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused {
                store.cancelPreview()
            }
        }
        .onAppear {
            // the pane has no other control, so the arrow keys work as soon as it opens
            DispatchQueue.main.async {
                isFocused = true
            }
        }
        .onDisappear(perform: store.cancelPreview)
    }
}

private struct ThemePickerRow: View {
    let theme: AppTheme
    let isKept: Bool
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ThemeSwatch(palette: theme.light)
                    .environment(\.colorScheme, .light)
                ThemeSwatch(palette: theme.dark)
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityHidden(true)

            Text(theme.name)
                .fontWeight(isKept ? .semibold : .regular)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if isKept {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .contentShape(Rectangle())
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.tint.opacity(0.20))
            }
        }
    }
}

//* a small window in one half's colours, with its sidebar, a card and the dock
private struct ThemeSwatch: View {
    let palette: ThemePalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)

        HStack(spacing: 0) {
            color(palette.sidebarTint)
                .frame(width: 9)

            VStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color(palette.surface))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color(palette.dock))
                    .frame(height: 4)
            }
            .padding(3)
        }
        .frame(width: 34, height: 22)
        .background(color(palette.background))
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
        }
    }

    private func color(_ themeColor: ThemeColor) -> Color {
        Color(nsColor: themeColor.nsColor)
    }
}

#Preview {
    ThemeSettingsView()
        .frame(width: 780, height: 620)
}
