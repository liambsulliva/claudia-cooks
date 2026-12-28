//
//  LeafShape.swift
//  claudia-cooks
//

import SwiftUI

extension Shape where Self == UnevenRoundedRectangle {
    //* one tight corner at the top left and three round ones
    static func leaf(_ tight: CGFloat, _ round: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: tight, bottomLeadingRadius: round, bottomTrailingRadius: round, topTrailingRadius: round,
            style: .continuous
        )
    }

    //* a step number, creased at the top left and the bottom right
    static var stepTile: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 3, bottomLeadingRadius: 8, bottomTrailingRadius: 3, topTrailingRadius: 8, style: .continuous
        )
    }

    static var leafChip: UnevenRoundedRectangle { .leaf(4, 11) }
    static var leafPill: UnevenRoundedRectangle { .leaf(3, 11) }
    static var leafBadge: UnevenRoundedRectangle { .leaf(3, 8) }
    static var leafTile: UnevenRoundedRectangle { .leaf(4, 12) }
    static var leafAction: UnevenRoundedRectangle { .leaf(5, 16) }
    static var leafMenu: UnevenRoundedRectangle { .leaf(5, 14) }
    static var leafMenuRow: UnevenRoundedRectangle { .leaf(3, 10) }
    static var leafDialog: UnevenRoundedRectangle { .leaf(10, 28) }

    //* tight down the whole left side and round on the right
    static func leafEdge(_ tight: CGFloat, _ round: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: tight, bottomLeadingRadius: tight, bottomTrailingRadius: round, topTrailingRadius: round,
            style: .continuous
        )
    }

    static var leafRow: UnevenRoundedRectangle { .leafEdge(5, 16) }
    //* the sidebar button, a square with four small even corners
    static var sidebarButton: UnevenRoundedRectangle { .leaf(8, 8) }
}

//* how far every button, chip and draggable item grows under the pointer and shrinks while it is held
enum InteractionScale {
    //! the recipe page repeats these two in RecipeMarkdownDocument's stylesheet
    nonisolated static let hovered: CGFloat = 1.04
    nonisolated static let pressed: CGFloat = 0.96

    nonisolated static func value(isHovered: Bool, isPressed: Bool) -> CGFloat {
        isPressed ? pressed : isHovered ? hovered : 1
    }
}

struct PressButtonStyle: ButtonStyle {
    var isResponsive = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressScale(isPressed: configuration.isPressed, isResponsive: isResponsive))
    }
}

//* draws the label as it is and hands on the press, for a button that scales together with what lies over it
struct PressReportingStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in self.isPressed = isPressed }
    }
}

struct PressScale: ViewModifier {
    let isPressed: Bool
    var isResponsive = true
    //* set by a view that tracks the pointer itself
    var hover: Bool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let isActive = isEnabled && isResponsive && !reduceMotion
        let scale = isActive ? InteractionScale.value(isHovered: hover ?? isHovered, isPressed: isPressed) : 1

        content
            .scaleEffect(scale)
            .animation(
                reduceMotion ? nil : isPressed ? .easeOut(duration: 0.09) : .spring(response: 0.34, dampingFraction: 0.5),
                value: scale
            )
            .onHover { isHovered = $0 }
    }
}

//* a button with a word on it, in place of the system's bordered one
struct LeafButtonStyle: ButtonStyle {
    enum Kind {
        case plain, main, accent, destructive
    }

    var kind = Kind.plain
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: kind == .plain || kind == .destructive ? .medium : .semibold))
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(fill, in: .leafChip)
            .contentShape(.leafChip)
            .contentShape(.focusEffect, .leafChip)
            .brightness(isHovered && isEnabled && (kind == .main || kind == .accent) ? 0.05 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .modifier(PressScale(isPressed: configuration.isPressed))
            .onHover { isHovered = $0 }
    }

    private var ink: Color {
        switch kind {
        case .plain: .appText
        case .main: .appMainButtonText
        case .accent: .appInk
        case .destructive: .appBad
        }
    }

    private var fill: Color {
        switch kind {
        case .plain, .destructive: isHovered && isEnabled ? Color.appText.opacity(0.2) : .appFaint
        case .main: .appMainButton
        case .accent: .appOn
        }
    }
}

extension ButtonStyle where Self == PressButtonStyle {
    static var press: PressButtonStyle { PressButtonStyle() }
}

extension ButtonStyle where Self == LeafButtonStyle {
    static var leaf: LeafButtonStyle { LeafButtonStyle() }
    static func leaf(_ kind: LeafButtonStyle.Kind) -> LeafButtonStyle { LeafButtonStyle(kind: kind) }
}
