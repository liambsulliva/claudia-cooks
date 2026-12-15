//
//  IngredientIconView.swift
//  claudia-cooks
//

import SwiftUI

struct IngredientIconView: View {
    let ingredient: String
    var size: CGFloat = 11

    var body: some View {
        Image(IngredientIcon.name(for: ingredient))
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .foregroundStyle(.primary)
            .accessibilityHidden(true)
    }
}
