//
//  GhostButtonStyle.swift
//  claudia-cooks
//

import SwiftUI

struct GhostButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var activeTint: Color = .accentColor
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return configuration.label
            .background(backgroundFill(isPressed: configuration.isPressed), in: shape)
            .contentShape(shape)
            .pointerStyle(isEnabled ? .link : .default)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private func backgroundFill(isPressed: Bool) -> Color {
        if isPressed {
            return Color.primary.opacity(0.14)
        }
        if isActive {
            return activeTint.opacity(isHovered && isEnabled ? 0.22 : 0.14)
        }
        if isHovered && isEnabled {
            return Color.primary.opacity(0.08)
        }
        return .clear
    }
}
