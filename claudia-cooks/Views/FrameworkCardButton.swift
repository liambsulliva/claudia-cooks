//
//  FrameworkCardButton.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkCardButton: View {
    let framework: RecipeFramework
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            Image(systemName: framework.icon)
                .font(.system(size: compact ? 24 : 36, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.primary, .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: compact ? 0 : 8)

            VStack(alignment: .leading, spacing: compact ? 6 : 12) {
                Text(framework.title)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                Text(framework.tagline)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(framework.dishExamples)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(compact ? 16 : 24)
        .frame(
            maxWidth: .infinity,
            minHeight: compact ? 120 : 180,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        .glassEffect(
            .regular.tint(framework.accentColor.opacity(0.18)).interactive(),
            in: RoundedRectangle(cornerRadius: compact ? 14 : 20, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: compact ? 14 : 20, style: .continuous))
    }
}

#Preview {
    FrameworkCardButton(framework: .handhelds)
        .padding()
        .frame(width: 280)
}
