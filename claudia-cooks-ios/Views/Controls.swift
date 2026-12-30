//
//  Controls.swift
//  claudia-cooks-ios
//

import SwiftUI

extension View {
    //* the Mac's hover pointer, which a phone has no use for
    func clickablePointer() -> some View { self }
}

//* a round button of the top row
struct TopButtonLabel: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .topButtonShape()
    }
}

extension View {
    //* the round button of the top bar, where the leaf shape is left to chips, cards and actions
    func topButtonShape() -> some View {
        foregroundStyle(Color.appText)
            .frame(width: 44, height: 44)
            .background(Color.appBandControl, in: .circle)
            .contentShape(.circle)
    }
}

struct BackButton: View {
    let label: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closesSheet) private var closesSheet

    var body: some View {
        Button { dismiss() } label: { TopButtonLabel(systemImage: closesSheet ? "xmark" : "chevron.backward") }
            .buttonStyle(.press)
            .accessibilityLabel(closesSheet ? "Close" : label)
    }
}

extension EnvironmentValues {
    //* true on the first page of a sheet, where going back means closing it
    @Entry var closesSheet = false
}

//* the round button at the end of the prompt bar
struct ActionLabel: View {
    let systemImage: String
    var fill: Color
    var ink = Color.appInk

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: 44, height: 44)
            .background(fill, in: .circle)
            .contentShape(.circle)
    }
}

//* places views in rows and starts a new row when one is full
struct FlowLayout: Layout {
    var spacing: CGFloat = 7

    //* the frames for the last width, since one layout asks for them several times
    struct Cache {
        var width: CGFloat?
        var frames: [CGRect] = []
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let frames = frames(for: subviews, width: proposal.width ?? .infinity, cache: &cache)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width, cache: &cache)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat, cache: inout Cache) -> [CGRect] {
        if cache.width == width { return cache.frames }
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        let frames = subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            defer {
                origin.x += size.width + spacing
                rowHeight = max(rowHeight, size.height)
            }
            return CGRect(origin: origin, size: size)
        }
        cache = Cache(width: width, frames: frames)
        return frames
    }
}
