//
//  IngredientGraphPress.swift
//  claudia-cooks
//

import CoreGraphics

//* one press on a graph node, which stays a click until the pointer has travelled past the slop
struct IngredientGraphPress: Equatable {
    static let clickSlop: CGFloat = 4

    let nodeID: String
    let start: CGPoint
    private(set) var isDrag = false

    init(nodeID: String, start: CGPoint) {
        self.nodeID = nodeID
        self.start = start
    }

    //* a press that has become a drag stays one, even when the pointer comes back to where it went down
    mutating func move(to point: CGPoint) {
        isDrag = isDrag || hypot(point.x - start.x, point.y - start.y) > Self.clickSlop
    }

    var isClick: Bool {
        !isDrag
    }
}
