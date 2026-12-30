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

//* how far every button, chip and draggable item shrinks while it is held, and a graph node grows under the pointer
enum InteractionScale {
    nonisolated static let hoveredNode: CGFloat = 1.04
    //! the recipe page repeats this in RecipeMarkdownDocument's stylesheet
    nonisolated static let pressed: CGFloat = 0.96
}

//* the timings for every change that isn't a press, all short, since none of them may hold up a click
enum Motion {
    //* a color under the pointer, or a control that turns on, off or dim
    nonisolated static let color = Animation.easeOut(duration: 0.14)
    //* a view that comes, goes or takes the place of another one
    nonisolated static let swap = Animation.easeOut(duration: 0.18)
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let animation: Animation
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

private struct Dimming: ViewModifier {
    let isDimmed: Bool
    let opacity: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // only the opacity takes this animation, so the view's size and place never do
        content.animation(reduceMotion ? nil : Motion.color) { $0.opacity(isDimmed ? opacity : 1) }
    }
}

extension View {
    //* animates what changes in this view together with the value, or nothing with Reduce Motion
    func motion<Value: Equatable>(_ animation: Animation = Motion.swap, value: Value) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }

    //* fades a control that can't be used right now
    func dimmed(_ isDimmed: Bool, to opacity: Double = 0.45) -> some View {
        modifier(Dimming(isDimmed: isDimmed, opacity: opacity))
    }
}

struct PressButtonStyle: ButtonStyle {
    var isResponsive = true
    //* for a button with a fill of its own, which has no other hover color
    var brightensOnHover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(HoverBrightness(isOn: brightensOnHover))
            .modifier(PressScale(isPressed: configuration.isPressed, isResponsive: isResponsive))
    }
}

struct HoverBrightness: ViewModifier {
    var isOn = true
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        if isOn {
            content
                .brightness(isHovered && isEnabled ? 0.05 : 0)
                .motion(Motion.color, value: isHovered)
                .onHover { isHovered = $0 }
        } else {
            content
        }
    }
}

//* colors a bare icon or word, and gives it another color under the pointer
struct HoverInk: ViewModifier {
    var ink = Color.appSecondaryText
    var hovered = Color.appText
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isHovered && isEnabled ? hovered : ink)
            .motion(Motion.color, value: isHovered)
            .onHover { isHovered = $0 }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let isShrunk = isPressed && isEnabled && isResponsive && !reduceMotion
        let scale = isShrunk ? InteractionScale.pressed : 1

        content
            .scaleEffect(scale)
            .animation(
                reduceMotion ? nil : isPressed ? .easeOut(duration: 0.09) : .spring(response: 0.34, dampingFraction: 0.5),
                value: scale
            )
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
            #if os(macOS)
            .contentShape(.focusEffect, .leafChip)
            #endif
            .brightness(isHovered && isEnabled && (kind == .main || kind == .accent) ? 0.05 : 0)
            .motion(Motion.color, value: isHovered)
            .dimmed(!isEnabled, to: 0.5)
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
    static var pressFilled: PressButtonStyle { PressButtonStyle(brightensOnHover: true) }
}

extension ButtonStyle where Self == LeafButtonStyle {
    static var leaf: LeafButtonStyle { LeafButtonStyle() }
    static func leaf(_ kind: LeafButtonStyle.Kind) -> LeafButtonStyle { LeafButtonStyle(kind: kind) }
}
