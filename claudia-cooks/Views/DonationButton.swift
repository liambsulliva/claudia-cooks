//
//  DonationButton.swift
//  claudia-cooks
//

import SwiftUI

struct DonationButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        SidebarIconButton(
            iconName: "solar-cup-hot",
            iconTint: .appText,
            helpText: "Buy Me a Coffee",
            accessibilityLabel: "Buy Me a Coffee"
        ) {
            openURL(URL(string: "https://buymeacoffee.com/liambsulliva")!)
        }
    }
}
