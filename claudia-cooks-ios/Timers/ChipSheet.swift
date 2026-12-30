//
//  ChipSheet.swift
//  claudia-cooks-ios
//

import SwiftUI

//* a chip on the paper that was tapped, with an identity for the sheet it opens
struct TappedChip: Identifiable {
    let id = UUID()
    let chip: InspectedChip
    let details: ChipDetails

    init(chip: InspectedChip) {
        self.chip = chip
        details = ChipDetails(chip: chip) { IngredientFactsLibrary.shared.facts(for: $0)?.gramsPerCup }
    }
}

//* the timer of a time on the paper, or the same amount or heat written another way
struct ChipSheet: View {
    let chip: InspectedChip
    let details: ChipDetails

    @State private var height: CGFloat = 320

    var body: some View {
        let countsDown = details.duration?.canCountDown == true

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !countsDown {
                    Heading(chip.text, size: 28, weight: 700)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 6)
                }
                if let text = details.ingredient ?? (chip.line == chip.text || chip.line.isEmpty ? nil : chip.line) {
                    Text(text)
                        .foregroundStyle(Color.appSecondaryText)
                        .lineSpacing(3)
                }
                if countsDown, let duration = details.duration {
                    TimerPanel(chip: chip, duration: duration.low)
                } else if !details.rows.isEmpty {
                    rows(details.rows)
                        .padding(.top, 16)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.appBackground)
    }

    private func rows(_ rows: [ChipRow]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 12) {
            ForEach(rows, id: \.label) { row in
                DetailRow {
                    Text(row.label)
                        .foregroundStyle(Color.appSecondaryText)
                    Text(row.value)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct TimerPanel: View {
    let chip: InspectedChip
    let duration: TimeInterval

    //* what the minute buttons set before the timer starts
    @State private var chosen: TimeInterval?
    private let timers = KitchenTimers.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let timer = timers.timer(for: chip)
        let isRunning = timer?.isRunning == true

        // one timeline for every state, so the buttons stay in place while a timer starts, pauses and ends
        TimelineView(.periodic(from: .now, by: isRunning ? 0.25 : 60)) { timeline in
            controls(left: timer?.remaining(at: max(timeline.date, .now)) ?? chosen ?? duration)
        }
        .motion(value: isRunning)
        .motion(value: timer?.phase == .finished)
        .motion(value: timers.isAllowed)
    }

    private func controls(left: TimeInterval) -> some View {
        let words = chip.language.chipWords
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))

        return VStack(alignment: .leading, spacing: 0) {
            Text(ChipDuration.clock(left))
                .font(.system(size: 76, weight: .semibold, design: .rounded).monospacedDigit())
                .tracking(-1.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                // the digits roll when a minute is added or taken off, and just change as the time runs down
                .contentTransition(.numericText(value: left))
                .motion(value: timers.timer(for: chip)?.duration ?? chosen ?? duration)
                .accessibilityLabel(words.timeLeft)
                .accessibilityValue(ChipDuration.split(left.rounded(.up), words: words))

            if timers.timer(for: chip)?.phase != .finished {
                layout {
                    minuteButton(-60, isEnabled: left > 60)
                    minuteButton(60, isEnabled: left < 86_400)
                }
                .padding(.top, 14)
            }

            mainButton
                .buttonStyle(.wide(.main))
                .padding(.top, 8)

            if !timers.isAllowed {
                Text("Claudia can only ring while it's open, because alarms are turned off for it.")
                    .font(.subheadline)
                    .foregroundStyle(Color.appWarning)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(.slim())
            }
        }
    }

    @ViewBuilder
    private var mainButton: some View {
        let words = chip.language.chipWords

        if let timer = timers.timer(for: chip) {
            switch timer.phase {
            case .running: Button(words.pause) { timers.pause(timer) }
            case .paused: Button(words.resume) { timers.resume(timer) }
            case .finished:
                Button(words.done) {
                    timers.remove(timer)
                    dismiss()
                }
            }
        } else {
            Button(words.start) {
                timers.start(chip, duration: chosen ?? duration)
                dismiss()
            }
        }
    }

    private func minuteButton(_ seconds: TimeInterval, isEnabled: Bool) -> some View {
        let words = chip.language.chipWords
        let minute = chip.language == .english ? "1 min" : ChipDuration.split(60, words: words)

        return Button((seconds < 0 ? "\u{2212}" : "+") + minute) {
            if let timer = timers.timer(for: chip) {
                timers.add(seconds, to: timer)
            } else {
                chosen = (chosen ?? duration) + seconds
            }
        }
        .buttonStyle(.wide(.plain))
        .disabled(!isEnabled)
    }
}
