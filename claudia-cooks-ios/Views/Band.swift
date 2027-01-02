//
//  Band.swift
//  claudia-cooks-ios
//

import SwiftUI

extension Color {
    //* the area at the top of a page, sage in light mode and warm gray in dark mode
    static var appBand: Color {
        let theme = ThemeStore.shared.selection.active
        return Color(
            light: theme.light.sidebarTint,
            dark: theme.id == ThemeCatalog.standard.id ? .hex(0x2C2925) : theme.dark.surface
        )
    }

    //* buttons and fields that sit on the band
    static var appBandControl: Color {
        Color(light: ThemeStore.shared.selection.active.light.dock, dark: .hex(0xF0E6CF, alpha: 0.13))
    }
}

extension View {
    //* the band behind the first part of a scrolling page, which scrolls away with it
    func scrollingBand(height: CGFloat) -> some View {
        modifier(ScrollingBand(height: height))
    }

    //* the band behind the top of a page that stays in place, measured from the safe area
    func fixedBand(height: CGFloat) -> some View {
        background(alignment: .top) {
            Color.appBand
                .frame(height: height)
                .background(Color.appBand, ignoresSafeAreaEdges: .top)
        }
        .background(Color.appBackground.ignoresSafeArea())
    }
}

private struct ScrollingBand: ViewModifier {
    let height: CGFloat
    @State private var top: CGFloat = 0

    func body(content: Content) -> some View {
        content
            // rows that scroll up stop below the clock
            .mask { Rectangle().ignoresSafeArea(edges: [.horizontal, .bottom]) }
            .onScrollGeometryChange(for: CGFloat.self) { -$0.contentOffset.y } action: { top = $1 }
            .background(alignment: .top) {
                Color.appBand
                    .frame(height: max(top + height, 0))
                    .ignoresSafeArea(edges: .top)
            }
            .background(Color.appBackground.ignoresSafeArea())
    }
}
