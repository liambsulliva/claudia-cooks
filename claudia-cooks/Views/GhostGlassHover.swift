//
//  GhostGlassHover.swift
//  claudia-cooks
//

import SwiftUI

extension View {
    //* leaves the view bare at rest and puts liquid glass behind it while hovered
    func ghostGlassHover(
        _ isHovered: Bool,
        tint: Color = Color.primary.opacity(0.1),
        in shape: some Shape
    ) -> some View {
        modifier(GhostGlassHover(isHovered: isHovered, tint: tint, shape: shape))
    }
}

private struct GhostGlassHover<Outline: Shape>: ViewModifier {
    let isHovered: Bool
    let tint: Color
    let shape: Outline

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .glassEffect(isHovered ? .regular.tint(tint).interactive() : .identity, in: shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
    }
}
