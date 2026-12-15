//
//  AppPalette.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

extension NSColor {
    //* dark mode surfaces step out from #111, and light mode keeps the system colours
    static let appBackground = darkGray(0x11, light: .windowBackgroundColor)
    static let appSurface = darkGray(0x22, light: .controlBackgroundColor)
    static let appInset = darkGray(0x0C, light: .textBackgroundColor)
    static let appRaised = darkGray(0x1C, light: .windowBackgroundColor)
    //* laid over the sidebar's glass, so it darkens toward the window and stays translucent
    static let appSidebarTint = darkGray(0x11, alpha: 0.7, light: .clear)

    private static func darkGray(_ level: Int, alpha: CGFloat = 1, light: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua else {
                return light
            }

            let white = CGFloat(level) / 255
            return NSColor(srgbRed: white, green: white, blue: white, alpha: alpha)
        }
    }
}

extension Color {
    static let appBackground = Color(nsColor: .appBackground)
    static let appSurface = Color(nsColor: .appSurface)
    static let appInset = Color(nsColor: .appInset)
    static let appRaised = Color(nsColor: .appRaised)
    static let appSidebarTint = Color(nsColor: .appSidebarTint)
}
