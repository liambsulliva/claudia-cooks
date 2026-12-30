//
//  FrameworkCardButton.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkCardButton: View {
    let framework: RecipeFramework
    var compact: Bool = false

    @State private var isHovered = false

    var body: some View {
        let shape: UnevenRoundedRectangle = compact ? .leaf(6, 22) : .leaf(8, 30)

        VStack(alignment: .leading, spacing: 0) {
            Heading(framework.title, size: compact ? 20 : 23, weight: 680)

            Text(framework.dishExamples)
                .font(.caption)
        }
        .foregroundStyle(Color.appInk)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(compact ? 16 : 24)
        .frame(
            maxWidth: .infinity,
            minHeight: compact ? 120 : 180,
            maxHeight: .infinity,
            alignment: .bottomLeading
        )
        .overlay(alignment: .topTrailing) {
            SolarIcon(framework.icon, size: compact ? 40 : 62)
                .foregroundStyle(Color.appInk)
                .padding(compact ? 16 : 24)
                .accessibilityHidden(true)
        }
        .background { curves }
        .background(framework.accentColor)
        .clipShape(shape)
        .contentShape(shape)
        .contentShape(.focusEffect, shape)
        .brightness(isHovered ? 0.05 : 0)
        .motion(Motion.color, value: isHovered)
        .onHover { isHovered = $0 }
    }

    private var curves: some View {
        ZStack {
            Ellipse()
                .fill(framework.curveColor.opacity(0.55))
                .frame(width: 300, height: 120)
                .offset(x: -70, y: 68)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

            Ellipse()
                .fill(framework.curveColor)
                .frame(width: 250, height: 190)
                .offset(x: 90, y: 68)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }
}

#Preview {
    FrameworkCardButton(framework: .handhelds)
        .padding()
        .frame(width: 280)
}
