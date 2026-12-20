//
//  ScreenModePicker.swift
//  claudia-cooks
//
//

import SwiftUI

enum FrameworkDetailScreenMode: String, CaseIterable, Identifiable {
    case editor
    case graph

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: "Editor"
        case .graph: "Graph"
        }
    }

    var solarIcon: String {
        switch self {
        case .editor: "solar-document-text"
        case .graph: "solar-graph"
        }
    }
}

struct ScreenModePicker: View {
    static let segmentWidth: CGFloat = 64
    static let outerRadius: CGFloat = 18
    static let inset: CGFloat = 3
    static let innerRadius = outerRadius - inset
    static let thumbTravel = segmentWidth * CGFloat(FrameworkDetailScreenMode.allCases.count - 1)
    //* the toolbar leaves 7 pt above the picker and 3.5 pt beside it, so this makes the two gaps match
    static let trailingInset: CGFloat = 3.5

    @Binding var selection: FrameworkDetailScreenMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: ThumbDrag?
    @State private var hoveredMode: FrameworkDetailScreenMode?

    var body: some View {
        let thumbX = drag?.thumbX ?? Self.restingX(for: selection)
        let highlightedMode = Self.mode(atThumb: thumbX)

        ZStack {
            HStack(spacing: 0) {
                ForEach(FrameworkDetailScreenMode.allCases) { mode in
                    segment(mode)
                }
            }

            thumbSurface(thumbX: thumbX)

            HStack(spacing: 0) {
                ForEach(FrameworkDetailScreenMode.allCases) { mode in
                    icon(mode, isHighlighted: mode == highlightedMode)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoveredMode)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlightedMode)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .padding(Self.inset)
        .fixedSize()
        .background {
            Color.clear
                .glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: Self.outerRadius, style: .continuous)
                )
        }
    }

    static func restingX(for mode: FrameworkDetailScreenMode) -> CGFloat {
        CGFloat(FrameworkDetailScreenMode.allCases.firstIndex(of: mode) ?? 0) * segmentWidth
    }

    //* the segment the thumb's centre is over
    static func mode(atThumb thumbX: CGFloat) -> FrameworkDetailScreenMode {
        mode(atPointer: thumbX + segmentWidth / 2)
    }

    static func mode(atPointer x: CGFloat) -> FrameworkDetailScreenMode {
        let cases = FrameworkDetailScreenMode.allCases
        return cases[min(cases.count - 1, max(0, Int(x / segmentWidth)))]
    }

    private var settle: Animation? {
        reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.18)
    }

    private var thumbAnimation: Animation? {
        guard let drag, drag.isTracking, !reduceMotion else { return settle }
        //* a thumb grabbed directly moves with the pointer, and one fetched from the other segment eases over to it
        return drag.startedOnThumb ? nil : .interactiveSpring(response: 0.16, dampingFraction: 0.86)
    }

    //! the system lifts interactive glass only for a press that lands on it, so a fetched thumb is scaled to match
    private var fetchedLift: CGFloat {
        guard let drag, drag.isTracking, !drag.startedOnThumb, !reduceMotion else { return 1 }
        return 1.04
    }

    private var thumbDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($drag) { value, drag, _ in
                var next = drag ?? thumbDrag(startingAt: value.startLocation.x - Self.inset)
                next.translation = value.translation.width
                next.isTracking = next.isTracking || abs(value.translation.width) >= ThumbDrag.slop
                drag = next
            }
            .onEnded { value in
                var ended = thumbDrag(startingAt: value.startLocation.x - Self.inset)
                ended.translation = value.translation.width
                select(Self.mode(atThumb: ended.position))
            }
    }

    private func thumbDrag(startingAt x: CGFloat) -> ThumbDrag {
        let restingX = Self.restingX(for: selection)
        let startedOnThumb = (restingX...restingX + Self.segmentWidth).contains(x)

        return ThumbDrag(
            anchorX: startedOnThumb ? restingX : x - Self.segmentWidth / 2,
            startedOnThumb: startedOnThumb
        )
    }

    //* keeps the keyboard focus and the accessibility element of each segment, the pointer goes to the thumb's surface above
    private func segment(_ mode: FrameworkDetailScreenMode) -> some View {
        Button {
            select(mode)
        } label: {
            Color.clear
                .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(selection == mode ? [.isButton, .isSelected] : .isButton)
    }

    //! interactive glass lifts only while the button whose label holds it is pressed, so one button spans the track
    private func thumbSurface(thumbX: CGFloat) -> some View {
        Button {} label: {
            Color.clear
                .glassEffect(
                    .regular.tint(.primary.opacity(0.14)).interactive(),
                    in: RoundedRectangle(cornerRadius: Self.innerRadius, style: .continuous)
                )
                .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
                .scaleEffect(fetchedLift)
                .offset(x: thumbX)
                .animation(thumbAnimation, value: thumbX)
                .animation(settle, value: fetchedLift)
                .frame(width: Self.segmentWidth + Self.thumbTravel, alignment: .leading)
                .padding(Self.inset)
                .contentShape(RoundedRectangle(cornerRadius: Self.outerRadius, style: .continuous))
        }
        .buttonStyle(ThumbSurfaceStyle())
        .focusable(false)
        .accessibilityHidden(true)
        .clickablePointer()
        .simultaneousGesture(thumbDrag)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                hoveredMode = Self.mode(atPointer: location.x - Self.inset)
            case .ended:
                hoveredMode = nil
            }
        }
        .help(hoveredMode?.title ?? "")
        //* the surface takes presses on the track's rim too, without growing the track
        .padding(-Self.inset)
    }

    private func icon(_ mode: FrameworkDetailScreenMode, isHighlighted: Bool) -> some View {
        let isHovered = hoveredMode == mode

        return SolarIcon(mode.solarIcon, size: 16)
            .foregroundStyle(
                Color.primary.opacity(isHighlighted ? 1.0 : (isHovered ? 0.92 : 0.58))
            )
            .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
            .brightness(isHovered ? 0.06 : 0)
    }

    private func select(_ mode: FrameworkDetailScreenMode) {
        guard mode != selection else { return }
        withAnimation(settle) {
            selection = mode
        }
    }
}

//* draws the label as it is, where the plain style would dim the thumb while it is held
private struct ThumbSurfaceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

//* a press on the track, which starts to move the thumb once the pointer has travelled past the slop
private struct ThumbDrag: Equatable {
    static let slop: CGFloat = 3

    let anchorX: CGFloat
    let startedOnThumb: Bool
    var translation: CGFloat = 0
    var isTracking = false

    //* the thumb's leading edge, held inside the track
    var position: CGFloat {
        min(ScreenModePicker.thumbTravel, max(0, anchorX + translation))
    }

    var thumbX: CGFloat? {
        isTracking ? position : nil
    }
}
