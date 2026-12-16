//
//  TimerStackLayout.swift
//  claudia-cooks
//

import CoreGraphics

//* where the running timers hang in the window's top right corner
struct TimerStackLayout: Equatable {
    static let tagSize = CGSize(width: 210, height: 38)
    static let spacing: CGFloat = 6
    static let margin = CGSize(width: 16, height: 8)
    private static let pileStep: CGFloat = 7
    private static let pileDepth = 2

    let count: Int
    // the room above the paper, where tags cover nothing
    let clearHeight: CGFloat
    let isOpen: Bool

    private static func height(_ count: Int) -> CGFloat {
        CGFloat(count) * (tagSize.height + spacing) - spacing
    }

    //* tags that don't fit above the paper pile up behind the first one until the pointer is over them
    var isPile: Bool {
        count > 1 && !isOpen && Self.margin.height + Self.height(count) > clearHeight
    }

    var height: CGFloat {
        guard count > 0 else { return 0 }
        return isPile ? Self.tagSize.height + CGFloat(min(count - 1, Self.pileDepth)) * Self.pileStep : Self.height(count)
    }

    func frame(_ index: Int, width: CGFloat) -> CGRect {
        let y = isPile ? CGFloat(min(index, Self.pileDepth)) * Self.pileStep : CGFloat(index) * (Self.tagSize.height + Self.spacing)
        return CGRect(
            origin: CGPoint(x: width - Self.margin.width - Self.tagSize.width, y: Self.margin.height + y), size: Self.tagSize
        )
    }

    func scale(_ index: Int) -> CGFloat {
        isPile ? 1 - CGFloat(min(index, Self.pileDepth)) * 0.05 : 1
    }

    func isVisible(_ index: Int) -> Bool {
        !isPile || index <= Self.pileDepth
    }
}
