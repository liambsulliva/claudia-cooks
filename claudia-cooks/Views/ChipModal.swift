//
//  ChipModal.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

extension View {
    //* gives the views inside a ChipInspector, and shows the modal and the started timers over them
    //* timerClearHeight is the room for timers in the top right corner, above the paper
    func chipModalHost(timerClearHeight: @autoclosure @escaping () -> CGFloat, recipeID: UUID? = nil) -> some View {
        modifier(ChipModalHost(timerClearHeight: timerClearHeight, givenRecipeID: recipeID))
    }
}

extension ChipTimers {
    static let shared = ChipTimers(ring: { NSSound.beep() })
}

private struct ChipModalHost: ViewModifier {
    static let space = "chipModalHost"

    //* read in here, so a new height redraws only the timers
    let timerClearHeight: () -> CGFloat
    let givenRecipeID: UUID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ingredientContextRecipeID) private var openRecipeID
    @State private var inspector = ChipInspector()
    @State private var launch: TimerLaunch?
    //* the tag the modal was opened from, or nil for a chip on the paper
    @State private var opener: CGRect?

    private var recipeID: UUID? { givenRecipeID ?? openRecipeID }

    func body(content: Content) -> some View {
        let openKey = inspector.inspected.map { ChipTimers.Key($0, recipeID: recipeID) }

        content
            .environment(inspector)
            .overlay {
                if let chip = inspector.inspected {
                    let opener = reduceMotion ? nil : self.opener

                    ChipModal(chip: chip, recipeID: recipeID, opener: opener, onClose: inspector.close) { launch = $0 }
                        // the tag is gone at once, so the surface that takes its place can't fade in
                        .transition(opener == nil ? .opacity : .asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: inspector.inspected != nil)
            .overlay {
                HangingTimers(openKey: openKey, launch: launch, clearHeight: timerClearHeight()) { key, frame in
                    opener = frame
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
            .onChange(of: inspector.inspected == nil) { _, isClosed in
                if isClosed { opener = nil }
            }
    }
}

private struct ChipModal: View {
    let chip: InspectedChip
    let recipeID: UUID?
    let opener: CGRect?
    let onClose: () -> Void
    let onMoveClock: (TimerLaunch) -> Void

    @FocusState private var isFocused: Bool
    @State private var isGrown: Bool

    init(
        chip: InspectedChip, recipeID: UUID?, opener: CGRect?, onClose: @escaping () -> Void,
        onMoveClock: @escaping (TimerLaunch) -> Void
    ) {
        self.chip = chip
        self.recipeID = recipeID
        self.opener = opener
        self.onClose = onClose
        self.onMoveClock = onMoveClock
        _isGrown = State(initialValue: opener == nil)
    }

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
            .opacity(isGrown ? 1 : 0)
            .animation(.easeOut(duration: 0.16), value: isGrown)
            .onTapGesture(perform: onClose)
            .accessibilityHidden(true)

            GeometryReader { window in
                let start = isGrown ? nil : opener

                ChipModalCard(
                    chip: chip, recipeID: recipeID, openerSize: start?.size, onClose: onClose, onMoveClock: onMoveClock
                )
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // the surface and the contents glide as one, from the opener to the middle of the window
                .animation(TimerSpring.glide) { card in
                    card.modifier(GlideEffect(offset: start.map {
                        CGSize(width: $0.midX - window.size.width / 2, height: $0.midY - window.size.height / 2)
                    } ?? .zero))
                }
            }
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
            isGrown = true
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
    //* the size of the card's surface before it grows to its own
    var openerSize: CGSize?
    let onClose: () -> Void
    let onMoveClock: (TimerLaunch) -> Void

    var body: some View {
        let details = ChipDetails(chip: chip) { IngredientFactsLibrary.shared.facts(for: $0)?.gramsPerCup }
        let isGrown = openerSize == nil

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
                    words: chip.language.chipWords,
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
        .animation(TimerSpring.size) { $0.scaleEffect(isGrown ? 1 : 0.6) }
        .animation(.easeOut(duration: 0.14).delay(0.04)) { $0.opacity(isGrown ? 1 : 0) }
        .background { GrowingSurface(openerSize: openerSize) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chip.text)
        .accessibilityAddTraits(.isModal)
    }

    private func header(_ details: ChipDetails) -> some View {
        HStack(alignment: .center, spacing: 12) {
            SolarIcon(chip.kind.icon, size: 20)
                .foregroundStyle(Color.appInk)
                .frame(width: 40, height: 40)
                .background(chip.kind.fill, in: .leaf(4, 13))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Heading(chip.text, size: 18)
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
            .accessibilityLabel(chip.language.chipWords.close)
        }
    }
}

//* the surface at the opener's size until the card grows, always around the card's own center
private struct GrowingSurface: View {
    let openerSize: CGSize?

    var body: some View {
        let shape = UnevenRoundedRectangle.leafDialog

        GeometryReader { card in
            shape
                .fill(Color.appRaised)
                .overlay {
                    shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.25), radius: 30, y: 14)
                .frame(width: openerSize?.width ?? card.size.width, height: openerSize?.height ?? card.size.height)
                .animation(TimerSpring.size, value: openerSize == nil)
                .position(x: card.size.width / 2, y: card.size.height / 2)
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
    let words: ChipWords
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
                            .foregroundStyle(countdown.state == .idle ? Color.appSecondaryText : Color.appText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityLabel(words.timeLeft)
                            .accessibilityValue(ChipDuration.split(countdown.remaining(at: now).rounded(.up), words: words))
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
                    .motion(value: countdown.isRunning)
                    .motion(value: countdown.state == .idle)
                    .motion(value: countdown.state == .finished)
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
        // an English page keeps the Mac's own clock, where another language writes its own
        let locale = key.language == .english ? Locale.current : words.locale
        return [ChipRow(label: words.ends, value: ChipDuration.endText(after: seconds, from: now, locale: locale, joiner: words.spacedTo))]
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
        .help(words.reset)
        .accessibilityLabel(words.reset)
    }

    private func playButton(_ countdown: ChipCountdown) -> some View {
        let title = countdown.isRunning ? words.pause : words.start

        return Button {
            if countdown.isRunning {
                timers.pause(key)
            } else {
                timers.start(key, duration: duration.low)
            }
        } label: {
            Image(systemName: countdown.isRunning ? "pause.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.appInk)
                .frame(width: 36, height: 36)
                .background(InspectedChip.Kind.time.fill, in: .leafAction)
                .contentShape(.leafAction)
                .contentShape(.focusEffect, .leafAction)
        }
        .buttonStyle(.pressFilled)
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

    //* the color of the chip on the recipe page
    var fill: Color {
        switch self {
        case .time: Color(nsColor: ThemeColor.hex(0xA9C9D2).nsColor)
        case .temp: Color(nsColor: ThemeColor.hex(0xF1B272).nsColor)
        case .measure: Color(nsColor: ThemeColor.hex(0xC6ADD6).nsColor)
        }
    }
}
