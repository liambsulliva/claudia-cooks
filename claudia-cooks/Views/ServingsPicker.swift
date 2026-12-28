//
//  ServingsPicker.swift
//  claudia-cooks
//

import SwiftUI

struct ServingsPicker: View {
    let servings: Int
    //* the count the recipe was written for, offered even when it isn't a usual one
    var original: Int? = nil
    var tint: Color = .appHighlight
    let onSelect: (Int) -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isMenuOpen = false

    static func options(servings: Int, original: Int?) -> [Int] {
        Set([1, 2, 3, 4, 6, 8, 10, 12, servings, original ?? servings]).sorted()
    }

    var body: some View {
        PopupMenuButton(
            items: Self.options(servings: servings, original: original).map {
                PopupMenuItem(value: $0, title: Self.title($0))
            },
            selection: Binding(get: { servings }, set: onSelect),
            isPresented: $isMenuOpen,
            tint: tint
        ) {
            HStack(spacing: 5) {
                Text(Self.title(servings))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(isMenuOpen ? Color.appInk : Color.appSecondaryText)
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .frame(height: 28)
        }
        .buttonStyle(GhostButtonStyle(isActive: isMenuOpen))
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel("Servings")
        .accessibilityValue("\(servings)")
    }

    private static func title(_ count: Int) -> String {
        count == 1 ? "1 serving" : "\(count) servings"
    }
}

#Preview {
    ServingsPicker(servings: 4) { _ in }
        .padding()
}
