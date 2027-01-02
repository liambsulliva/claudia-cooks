//
//  BlankPageView.swift
//  claudia-cooks
//

import SwiftUI

enum BlankPageStyle {
    case full
    case thumbnail
}

struct FramedBlankPagePreview: View {
    let framework: RecipeFramework

    var body: some View {
        BlankPageView(framework: framework, style: .full)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.colorScheme, .light)
    }
}

struct BlankPageView: View {
    let framework: RecipeFramework
    let style: BlankPageStyle

    var body: some View {
        ZStack {
            Color.white

            switch style {
            case .full:
                VStack(spacing: 16) {
                    SolarIcon(framework.icon, size: 32)
                        .foregroundStyle(framework.deepColor)
                        .accessibilityHidden(true)

                    VStack(spacing: 6) {
                        Heading("Blank Page", size: 17)
                            .foregroundStyle(Color.appText)

                        Text("Add a prompt or pick ingredients to start building.")
                            .font(.subheadline)
                            .foregroundStyle(Color.appSecondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 220)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(32)

            case .thumbnail:
                VStack(spacing: 4) {
                    Image(systemName: "doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appSecondaryText)

                    Text("Blank")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.appSecondaryText)
                }
            }
        }
        // the paper stays white in dark mode, so keep its ink in the light appearance
        .environment(\.colorScheme, .light)
    }
}
