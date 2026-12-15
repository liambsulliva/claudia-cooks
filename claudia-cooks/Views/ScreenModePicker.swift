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

    @Binding var selection: FrameworkDetailScreenMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumbNamespace
    @GestureState private var scrubbedMode: FrameworkDetailScreenMode?
    @State private var hoveredMode: FrameworkDetailScreenMode?

    var body: some View {
        let highlightedMode = scrubbedMode ?? selection

        //* inside one container the thumb's glass flows out of one segment and into the next
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(FrameworkDetailScreenMode.allCases) { mode in
                    segment(mode, isHighlighted: mode == highlightedMode)
                }
            }
        }
        //! a container draws its glass over everything inside it, so the icons sit above the container
        .overlay {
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
        .contentShape(RoundedRectangle(cornerRadius: Self.outerRadius, style: .continuous))
        .simultaneousGesture(scrub)
    }

    static func mode(at x: CGFloat) -> FrameworkDetailScreenMode {
        x >= inset + segmentWidth ? .graph : .editor
    }

    private var glide: Animation? {
        reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)
    }

    //* a drag across the control carries the thumb to the segment under the pointer
    private var scrub: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($scrubbedMode) { value, mode, transaction in
                mode = Self.mode(at: value.location.x)
                transaction.animation = glide
            }
            .onEnded { value in
                select(Self.mode(at: value.location.x))
            }
    }

    private func segment(_ mode: FrameworkDetailScreenMode, isHighlighted: Bool) -> some View {
        Button {
            select(mode)
        } label: {
            thumb(mode, isShown: isHighlighted)
                .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickablePointer()
        .onHover { hovering in
            if hovering {
                hoveredMode = mode
            } else if hoveredMode == mode {
                hoveredMode = nil
            }
        }
        .help(mode.title)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(selection == mode ? [.isButton, .isSelected] : .isButton)
    }

    //! interactive glass answers a press only from inside a button's label, and morphs only between different ids
    @ViewBuilder
    private func thumb(_ mode: FrameworkDetailScreenMode, isShown: Bool) -> some View {
        if isShown {
            Color.clear
                .glassEffect(
                    .regular.tint(.primary.opacity(0.14)).interactive(),
                    in: RoundedRectangle(cornerRadius: Self.innerRadius, style: .continuous)
                )
                .glassEffectID(mode, in: thumbNamespace)
        } else {
            Color.clear
        }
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
        withAnimation(glide) {
            selection = mode
        }
    }
}
