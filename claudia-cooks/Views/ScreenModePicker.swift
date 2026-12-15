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
    @GestureState private var dragTranslation: CGFloat?
    @State private var hoveredMode: FrameworkDetailScreenMode?

    var body: some View {
        let offset = Self.thumbOffset(for: selection, translation: dragTranslation ?? 0)
        let highlightedMode = Self.mode(at: offset)

        HStack(spacing: 0) {
            ForEach(FrameworkDetailScreenMode.allCases) { mode in
                segment(mode, isHighlighted: mode == highlightedMode)
            }
        }
        .background(alignment: .leading) {
            Color.clear
                .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
                .glassEffect(
                    .regular.tint(.primary.opacity(0.14)),
                    in: RoundedRectangle(cornerRadius: Self.innerRadius, style: .continuous)
                )
                .offset(x: offset)
                .animation(dragTranslation == nil ? snap : nil, value: offset)
                .allowsHitTesting(false)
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
        .highPriorityGesture(drag)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoveredMode)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlightedMode)
    }

    static func thumbOffset(for mode: FrameworkDetailScreenMode, translation: CGFloat) -> CGFloat {
        let origin = mode == .editor ? 0 : segmentWidth
        return min(segmentWidth, max(0, origin + translation))
    }

    static func mode(at offset: CGFloat) -> FrameworkDetailScreenMode {
        offset >= segmentWidth / 2 ? .graph : .editor
    }

    private var snap: Animation? {
        reduceMotion ? nil : .spring(duration: 0.23, bounce: 0.12)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($dragTranslation) { value, translation, _ in
                translation = value.translation.width
            }
            .onEnded { value in
                select(Self.mode(at: Self.thumbOffset(for: selection, translation: value.translation.width)))
            }
    }

    private func segment(_ mode: FrameworkDetailScreenMode, isHighlighted: Bool) -> some View {
        let isHovered = hoveredMode == mode

        return Button {
            select(mode)
        } label: {
            SolarIcon(mode.solarIcon, size: 16)
                .foregroundStyle(
                    Color.primary.opacity(isHighlighted ? 1.0 : (isHovered ? 0.92 : 0.58))
                )
                .frame(width: Self.segmentWidth, height: Self.innerRadius * 2)
                .contentShape(Rectangle())
                .brightness(isHovered ? 0.06 : 0)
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

    private func select(_ mode: FrameworkDetailScreenMode) {
        guard mode != selection else { return }
        withAnimation(snap) {
            selection = mode
        }
    }
}
