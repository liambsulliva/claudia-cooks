//
//  GhostButtonStyle.swift
//  claudia-cooks
//

import SwiftUI

struct GhostButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var activeTint: Color = .appOn
    var shape: UnevenRoundedRectangle = .leafChip
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(backgroundFill(isPressed: configuration.isPressed), in: shape)
            .motion(Motion.color, value: isActive)
            .motion(Motion.color, value: isHovered)
            .contentShape(shape)
            .contentShape(.focusEffect, shape)
            .modifier(PressScale(isPressed: configuration.isPressed))
            .pointerStyle(isEnabled ? .link : .default)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private func backgroundFill(isPressed: Bool) -> Color {
        if isActive {
            return activeTint.opacity(isHovered && isEnabled ? 0.8 : 1)
        }
        if isPressed {
            return Color.appText.opacity(0.16)
        }
        if isHovered && isEnabled {
            return .appFaint
        }
        return .clear
    }
}
