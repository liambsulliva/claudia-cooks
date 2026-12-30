//
//  TimerTags.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the started timers above the prompt, which pile up from three on until a tap spreads them
struct TimerTags: View {
    let onOpen: (InspectedChip) -> Void

    private let store = KitchenTimers.shared
    @State private var isSpread = false
    @State private var contentHeight: CGFloat = 220
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    //* the finished ones first, then the next to end, then the paused ones
    private var timers: [KitchenTimer] {
        func rank(_ timer: KitchenTimer) -> (Int, TimeInterval) {
            switch timer.phase {
            case .finished: (0, 0)
            case .running(let end): (1, end.timeIntervalSinceReferenceDate)
            case .paused(let remaining): (2, remaining)
            }
        }
        return store.timers.sorted { rank($0) < rank($1) }
    }

    var body: some View {
        let timers = timers
        let isPile = timers.count > 2 && !isSpread

        Group {
            if isPile, let first = timers.first {
                tag(first)
                    .allowsHitTesting(false)
                    .background { pileEdges }
                    .padding(.top, 12)
                    .contentShape(.rect)
                    .onTapGesture { isSpread = true }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(timers.count) timers")
                    .accessibilityHint("Shows all of them")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { isSpread = true }
            } else if isSpread, timers.count > 2 {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(timers) { tag($0) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .frame(height: min(240, contentHeight))
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y < -32 } action: { _, pulled in
                    if pulled { isSpread = false }
                }
                .accessibilityAction(named: "Collapse timers") { isSpread = false }
            } else if !timers.isEmpty {
                VStack(spacing: 8) {
                    ForEach(timers) { tag($0) }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82), value: isSpread)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: timers.map(\.id))
        .onChange(of: timers.count) { _, count in
            if count < 3 { isSpread = false }
        }
    }

    private var pileEdges: some View {
        ZStack {
            ForEach([2, 1], id: \.self) { depth in
                UnevenRoundedRectangle.leaf(7, 19)
                    .fill(Color.appDock)
                    .overlay { UnevenRoundedRectangle.leaf(7, 19).fill(Color.appText.opacity(0.07 * Double(depth))) }
                    .scaleEffect(x: 1 - 0.05 * CGFloat(depth))
                    .offset(y: -6 * CGFloat(depth))
            }
        }
    }

    private func tag(_ timer: KitchenTimer) -> some View {
        TimerTag(timer: timer) {
            isSpread = false
            onOpen(timer.chip)
        }
    }
}

private struct TimerTag: View {
    let timer: KitchenTimer
    let onOpen: () -> Void

    private let store = KitchenTimers.shared

    var body: some View {
        let words = timer.language.chipWords
        let isFinished = timer.phase == .finished

        TimelineView(.periodic(from: .now, by: timer.isRunning ? 0.25 : 60)) { timeline in
            let left = timer.remaining(at: max(timeline.date, .now))

            HStack(spacing: 0) {
                Button { timer.isRunning ? store.pause(timer) : store.resume(timer) } label: {
                    Ring(
                        fraction: isFinished || timer.duration == 0 ? 1 : left / timer.duration,
                        systemImage: isFinished ? "checkmark" : timer.isRunning ? "pause.fill" : "play.fill"
                    )
                    .motion(value: timer.isRunning)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .disabled(isFinished)
                .accessibilityLabel(isFinished ? words.done : timer.isRunning ? words.pause : words.resume)

                Button(action: onOpen) {
                    HStack(spacing: 10) {
                        Text(isFinished ? words.done : ChipDuration.clock(left))
                            .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                            .fixedSize()
                        Text(timer.line)
                            .font(.subheadline)
                            .foregroundStyle(Color.appSecondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, 6)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(words.timer), \(timer.line)")
                .accessibilityValue(isFinished ? words.done : ChipDuration.split(left.rounded(.up), words: words))
                .accessibilityShowsLargeContentViewer { Text("\(ChipDuration.clock(left)) \(timer.line)") }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

                Button { store.remove(timer) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel(words.dismiss)
            }
        }
        .padding(4)
        .frame(minHeight: 52)
        .background(Color.appDock, in: .leaf(7, 19))
    }
}
