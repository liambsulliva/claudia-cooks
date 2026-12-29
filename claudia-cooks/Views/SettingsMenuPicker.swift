//
//  SettingsMenuPicker.swift
//  claudia-cooks
//

import SwiftUI

struct SettingsMenuPicker<Value: Hashable>: View {
    let title: String
    let items: [PopupMenuItem<Value>]
    @Binding var selection: Value
    var fallbackTitle = ""

    @Environment(\.isEnabled) private var isEnabled
    @State private var isMenuOpen = false

    var body: some View {
        let selectedTitle = items.first { $0.value == selection }?.title ?? fallbackTitle

        LabeledContent(title) {
            PopupMenuButton(items: items, selection: $selection, isPresented: $isMenuOpen) {
                SettingsMenuLabel(title: selectedTitle)
                    .foregroundStyle(isMenuOpen ? Color.appInk : Color.appText)
            }
            .buttonStyle(GhostButtonStyle(isActive: isMenuOpen))
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityLabel(title)
            .accessibilityValue(selectedTitle)
        }
    }
}

struct SettingsMenuLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)

            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.bold))
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .frame(height: 24)
    }
}
