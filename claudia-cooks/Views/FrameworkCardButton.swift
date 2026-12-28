//
//  FrameworkCardButton.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkCardButton: View {
    let framework: RecipeFramework
    var compact: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                .rotationEffect(.degrees(isLifted ? -6 : 0))
                .offset(y: isLifted ? -9 : 0)
                .padding(compact ? 16 : 24)
                .accessibilityHidden(true)
        }
        .background { curves }
        .background(framework.accentColor)
        .clipShape(shape)
        .contentShape(shape)
        .contentShape(.focusEffect, shape)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.6), value: isHovered)
    }

    private var isLifted: Bool { isHovered && !reduceMotion }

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
                .offset(x: 90, y: isLifted ? 59 : 68)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }
}

#Preview {
    FrameworkCardButton(framework: .handhelds)
        .padding()
        .frame(width: 280)
}
