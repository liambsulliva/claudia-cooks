//
//  ChipModal.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

extension View {
    //* gives the views inside a ChipInspector, and shows the modal and the started timers over them
    //* timerClearHeight is the room for timers in the top right corner, above the paper
    func chipModalHost(timerClearHeight: CGFloat) -> some View {
        modifier(ChipModalHost(timerClearHeight: timerClearHeight))
    }
}

extension ChipTimers {
    static let shared = ChipTimers(ring: { NSSound.beep() })
}

private struct ChipModalHost: ViewModifier {
    static let space = "chipModalHost"

    let timerClearHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ingredientContextRecipeID) private var recipeID
    @State private var inspector = ChipInspector()
    @State private var launch: TimerLaunch?

    func body(content: Content) -> some View {
        let openKey = inspector.inspected.map { ChipTimers.Key($0, recipeID: recipeID) }

        content
            .environment(inspector)
            .overlay {
                if let chip = inspector.inspected {
                    ChipModal(chip: chip, recipeID: recipeID, onClose: inspector.close) { launch = $0 }
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: inspector.inspected != nil)
            .overlay {
                HangingTimers(openKey: openKey, launch: launch, clearHeight: timerClearHeight) { key in
                    inspector.inspect(key.chip)
                }
                // behind the open modal, the tags fade with the rest of the window
                .opacity(openKey == nil ? 1 : 0.4)
                .allowsHitTesting(openKey == nil)
                .accessibilityHidden(openKey != nil)
            }
            .coordinateSpace(.named(Self.space))
            .onChange(of: recipeID) {
                inspector.close()
            }
    }
}

private struct ChipModal: View {
    let chip: InspectedChip
    let recipeID: UUID?
    let onClose: () -> Void
    let onMoveClock: (TimerLaunch) -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(0.55)

                Rectangle()
                    .fill(.black.opacity(0.22))
            }
            .ignoresSafeArea()
            .onTapGesture(perform: onClose)
            .accessibilityHidden(true)

            ChipModalCard(chip: chip, recipeID: recipeID, onClose: onClose, onMoveClock: onMoveClock)
                .padding(24)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
        .onExitCommand(perform: onClose)
        .onAppear {
            DispatchQueue.main.async {
                isFocused = true
            }
        }
    }
}

struct ChipModalCard: View {
    let chip: InspectedChip
    let recipeID: UUID?
    var timers = ChipTimers.shared
    let onClose: () -> Void
    let onMoveClock: (TimerLaunch) -> Void

    var body: some View {
        let details = ChipDetails(chip: chip) { IngredientFactsLibrary.shared.facts(for: $0)?.gramsPerCup }
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        VStack(alignment: .leading, spacing: 16) {
            header(details)

            if details.ingredient == nil, chip.line != chip.text, !chip.line.isEmpty {
                Text(chip.line)
                    .font(.callout)
                    .foregroundStyle(Color.appSecondaryText)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let duration = details.duration {
                ChipTimerSection(
                    key: ChipTimers.Key(chip, recipeID: recipeID),
                    duration: duration,
                    rows: details.rows,
                    timers: timers,
                    onMoveClock: onMoveClock
                )
            } else if !details.rows.isEmpty {
                ChipRows(rows: details.rows)
            }
        }
        .padding(20)
        .frame(width: 320, alignment: .leading)
        .background(Color.appRaised, in: shape)
        .overlay {
            shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chip.text)
        .accessibilityAddTraits(.isModal)
    }

    private func header(_ details: ChipDetails) -> some View {
        HStack(alignment: .center, spacing: 12) {
            SolarIcon(chip.kind.icon, size: 20)
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(chip.text)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let ingredient = details.ingredient {
                    Text(ingredient)
                        .font(.callout)
                        .foregroundStyle(Color.appSecondaryText)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.appSecondaryText)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(GhostButtonStyle())
            .accessibilityLabel("Close")
        }
    }
}

private struct ChipRows: View {
    let rows: [ChipRow]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
            ForEach(rows, id: \.label) { row in
                GridRow {
                    Text(row.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appSecondaryText)
                        .gridColumnAlignment(.leading)

                    Text(row.value)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ChipTimerSection: View {
    let key: ChipTimers.Key
    let duration: ChipDuration
    let rows: [ChipRow]
    let timers: ChipTimers
    let onMoveClock: (TimerLaunch) -> Void

    var body: some View {
        let countdown = timers.countdown(for: key, duration: duration.low)

        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            // the timeline's first date can be older than a countdown that just started
            let now = max(timeline.date, .now)

            VStack(alignment: .leading, spacing: 16) {
                let rows = rows + endRow(countdown, at: now)
                if !rows.isEmpty {
                    ChipRows(rows: rows)
                }

                if duration.canCountDown {
                    HStack(spacing: 6) {
                        Text(ChipDuration.clock(countdown.remaining(at: now)))
                            .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(countdown.state == .idle ? Color.appSecondaryText : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityLabel("Time left")
                            .accessibilityValue(ChipDuration.split(countdown.remaining(at: now).rounded(.up)))
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChipModalHost.space)) } action: { frame in
                                onMoveClock(TimerLaunch(key: key, frame: frame))
                            }

                        Spacer(minLength: 8)

                        if countdown.state != .idle {
                            resetButton
                        }
                        if countdown.state != .finished {
                            playButton(countdown)
                        }
                    }
                    .frame(height: 44)
                }
            }
        }
    }

    private func endRow(_ countdown: ChipCountdown, at now: Date) -> [ChipRow] {
        let seconds: [TimeInterval]
        switch countdown.state {
        case .idle: seconds = [duration.low] + (duration.high.map { [$0] } ?? [])
        case .running, .paused: seconds = [countdown.remaining(at: now)]
        case .finished: return []
        }
        return [ChipRow(label: "Ends", value: ChipDuration.endText(after: seconds, from: now))]
    }

    private var resetButton: some View {
        Button {
            timers.reset(key)
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(GhostButtonStyle())
        .help("Reset")
        .accessibilityLabel("Reset")
    }

    private func playButton(_ countdown: ChipCountdown) -> some View {
        let title = countdown.isRunning ? "Pause" : "Start"

        return Button {
            if countdown.isRunning {
                timers.pause(key)
            } else {
                timers.start(key, duration: duration.low)
            }
        } label: {
            Image(systemName: countdown.isRunning ? "pause.fill" : "play.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appRaised)
                .frame(width: 36, height: 36)
                .background(Color.primary, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .clickablePointer()
        .help(title)
        .accessibilityLabel(title)
    }
}

private extension InspectedChip.Kind {
    var icon: String {
        switch self {
        case .time: "solar-clock"
        case .temp: "solar-temperature"
        case .measure: "solar-ruler"
        }
    }
}
