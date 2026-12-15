//
//  PopupMenuPlacement.swift
//  claudia-cooks
//

import CoreGraphics

enum PopupMenuEdge {
    case top
    case bottom
}

struct PopupMenuPlacement {
    static let rowHeight: CGFloat = 28
    static let verticalPadding: CGFloat = 3
    static let minimumWidth: CGFloat = 160
    static let maximumWidth: CGFloat = 340
    static let maximumHeight: CGFloat = 320
    static let gap: CGFloat = 6
    static let screenMargin: CGFloat = 8

    let frame: CGRect
    let opensUpward: Bool

    //* places the menu against the trailing edge of its button, in screen coordinates where y grows upward
    init(anchor: CGRect, screen: CGRect, rowCount: Int, contentWidth: CGFloat, preferredEdge: PopupMenuEdge) {
        let bounds = screen.insetBy(dx: Self.screenMargin, dy: Self.screenMargin)
        let wanted = min(Self.contentHeight(rowCount: rowCount), Self.maximumHeight)
        let above = bounds.maxY - anchor.maxY - Self.gap
        let below = anchor.minY - Self.gap - bounds.minY
        let preferred = preferredEdge == .top ? above : below
        let other = preferredEdge == .top ? below : above
        let usesPreferredEdge = preferred >= wanted || preferred >= other

        opensUpward = (preferredEdge == .top) == usesPreferredEdge

        let height = max(min(wanted, opensUpward ? above : below), Self.contentHeight(rowCount: 1))
        let width = min(max(contentWidth, anchor.width, Self.minimumWidth), Self.maximumWidth, bounds.width)
        let x = min(max(anchor.maxX - width, bounds.minX), bounds.maxX - width)
        let y = opensUpward ? anchor.maxY + Self.gap : anchor.minY - Self.gap - height

        frame = CGRect(x: x, y: y, width: width, height: height)
    }

    static func contentHeight(rowCount: Int) -> CGFloat {
        CGFloat(rowCount) * rowHeight + verticalPadding * 2
    }
}
