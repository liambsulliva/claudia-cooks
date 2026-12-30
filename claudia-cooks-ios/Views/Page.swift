//
//  Page.swift
//  claudia-cooks-ios
//

import SwiftUI

//* a scrolling page with a back button over its title
struct Page<Content: View>: View {
    let title: String
    var back = "Back"
    @ViewBuilder let content: Content
    @Environment(\.closesSheet) private var closesSheet
    @State private var bandHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageTitle(title: title, back: back)
                    .padding(.top, closesSheet ? 16 : 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bandHeight = $0 }
                    .padding(.bottom, 16)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollingBand(height: bandHeight)
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct PageTitle: View {
    let title: String
    var back = "Back"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BackButton(label: back)
            // any larger, and a long word breaks in two
            Heading(title, size: 36, weight: 720)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.bottom, 14)
    }
}

//* rows on one surface, with a thin line between them
struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        Color.appText.opacity(0.09).frame(height: 1)
                    }
                    row
                }
            }
        }
        .background(Color.appSurface)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .padding(.bottom, 14)
    }
}

//* a food color with an icon on it, at the start of a row
struct RowIcon {
    let name: String
    let color: IngredientCategory
}

struct RowIconView: View {
    let icon: RowIcon

    var body: some View {
        SolarIcon(icon.name, size: 20)
            .foregroundStyle(Color.appInk)
            .frame(width: 34, height: 34)
            .background(icon.color.accentColor, in: .leaf(4, 12))
            .accessibilityHidden(true)
    }
}

struct CardRow<Trailing: View>: View {
    let title: String
    var icon: RowIcon?
    var value: String?
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 12) {
            if let icon, !textSize.isAccessibilitySize {
                RowIconView(icon: icon)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(title).fixedSize()
                    Spacer(minLength: 0)
                    detail.fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    detail
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .contentShape(.rect)
    }

    @ViewBuilder
    private var detail: some View {
        if let value {
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Color.appSecondaryText)
        }
    }
}

//* a row that opens another page
struct CardLink: View {
    let title: String
    var icon: RowIcon?
    var value: String?
    let screen: AppScreen

    var body: some View {
        NavigationLink(value: screen) {
            CardRow(title: title, icon: icon, value: value) {
                Image(systemName: "chevron.forward")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.appSecondaryText)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.cardRow)
    }
}

//* a row that can be picked, with a check on the current one
struct CardChoice: View {
    let title: String
    var detail: String?
    let isPicked: Bool
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Color.appSecondaryText)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                PickedMark(isPicked: isPicked)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.cardRow)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

//* keeps its room while it is hidden, so a pick never moves the words beside it
struct PickedMark: View {
    let isPicked: Bool

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Color.appGood)
            .scaleEffect(isPicked ? 1 : 0.6)
            .opacity(isPicked ? 1 : 0)
            .motion(value: isPicked)
            .accessibilityHidden(true)
    }
}

struct CardRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.appFaint.opacity(configuration.isPressed ? 1 : 0).motion(Motion.color, value: configuration.isPressed))
    }
}

extension ButtonStyle where Self == CardRowStyle {
    static var cardRow: CardRowStyle { CardRowStyle() }
}

//* a button with a word on it, as wide as the page or as small as its word
struct ActionButtonStyle: ButtonStyle {
    enum Kind {
        case main, plain, bare, destructive
    }

    var kind = Kind.plain
    var isWide = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = UnevenRoundedRectangle.leaf(isWide ? 6 : 5, isWide ? 20 : 16)

        configuration.label
            .font(isWide ? .body.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundStyle(kind == .main ? Color.appInk : kind == .destructive ? .appBad : .appText)
            .multilineTextAlignment(.center)
            .padding(.vertical, 5)
            .padding(.horizontal, isWide ? 16 : 13)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: isWide ? 54 : 44)
            .background(kind == .main ? Color.appOn : kind == .bare ? .clear : .appFaint, in: shape)
            .contentShape(shape)
            .dimmed(!isEnabled, to: 0.5)
            .modifier(PressScale(isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == ActionButtonStyle {
    static func wide(_ kind: ActionButtonStyle.Kind) -> ActionButtonStyle { ActionButtonStyle(kind: kind) }
    static func slim(_ kind: ActionButtonStyle.Kind = .plain) -> ActionButtonStyle { ActionButtonStyle(kind: kind, isWide: false) }
}
