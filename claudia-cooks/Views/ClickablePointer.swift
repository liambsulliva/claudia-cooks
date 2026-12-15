//
//  ClickablePointer.swift
//  claudia-cooks
//

import SwiftUI

extension View {
    //* shows the pointing hand over a control, and the arrow while the control is disabled
    func clickablePointer() -> some View {
        modifier(ClickablePointer())
    }
}

private struct ClickablePointer: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.pointerStyle(isEnabled ? .link : .default)
    }
}
