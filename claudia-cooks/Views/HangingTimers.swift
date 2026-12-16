//
//  HangingTimers.swift
//  claudia-cooks
//

import SwiftUI

//* where the open modal draws a timer's clock, which its tag flies out of when the modal closes
struct TimerLaunch: Equatable {
    let key: ChipTimers.Key
    let frame: CGRect
}

//* the started timers as glass tags in the top right corner, apart from the one the modal shows
struct HangingTimers: View {
    let openKey: ChipTimers.Key?
    let launch: TimerLaunch?
    let clearHeight: CGFloat
    var timers = ChipTimers.shared
    let onOpen: (ChipTimers.Key) -> Void

    @State private var isHovered = false

    var body: some View {
        let keys = timers.started.filter { $0 != openKey }
        let layout = TimerStackLayout(count: keys.count, clearHeight: clearHeight, isOpen: isHovered)

        GeometryReader { window in
            ZStack(alignment: .topLeading) {
                if keys.count > 1 {
                    // covers the gaps too, so the pile stays open while the pointer crosses them
                    Color.clear
                        .frame(width: TimerStackLayout.tagSize.width, height: layout.height)
                        .contentShape(Rectangle())
                        .onHover { isHovered = $0 }
                        .offset(
                            x: window.size.width - TimerStackLayout.margin.width - TimerStackLayout.tagSize.width,
                            y: TimerStackLayout.margin.height
                        )
                        .accessibilityHidden(true)
                }

                ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                    HangingTimerTag(
                        key: key,
                        target: layout.anchor(index, width: window.size.width),
                        windowWidth: window.size.width,
                        launchFrame: launch?.key == key ? launch?.frame : nil,
                        pileScale: layout.scale(index),
                        isVisible: layout.isVisible(index),
                        showsText: !layout.isPile || index == 0,
                        timers: timers,
                        onOpen: { onOpen(key) }
                    )
                    .zIndex(Double(keys.count - index))
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: keys.count) { _, count in
            // the hover area goes away with the second tag, and never reports the pointer leaving
            if count < 2 { isHovered = false }
        }
    }
}

private struct HangingTimerTag: View {
    let key: ChipTimers.Key
    let target: CGPoint
    let windowWidth: CGFloat
    let pileScale: CGFloat
    let isVisible: Bool
    let showsText: Bool
    let timers: ChipTimers
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion: HangingMotion

    init(
        key: ChipTimers.Key, target: CGPoint, windowWidth: CGFloat, launchFrame: CGRect?, pileScale: CGFloat,
        isVisible: Bool, showsText: Bool, timers: ChipTimers, onOpen: @escaping () -> Void
    ) {
        self.key = key
        self.target = target
        self.windowWidth = windowWidth
        self.pileScale = pileScale
        self.isVisible = isVisible
        self.showsText = showsText
        self.timers = timers
        self.onOpen = onOpen

        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        _motion = State(initialValue: launchFrame.flatMap { frame in
            reducesMotion ? nil : HangingMotion(from: CGPoint(x: frame.midX, y: frame.minY), scale: 1.5, to: target)
        } ?? HangingMotion(at: target))
    }

    var body: some View {
        let size = TimerStackLayout.tagSize
        let countdown = timers.countdown(for: key, duration: 0)

        TimelineView(.animation(paused: motion.isSettled)) { timeline in
            tag(countdown)
                .frame(width: size.width, height: size.height)
                .scaleEffect(pileScale, anchor: .bottom)
                .opacity(isVisible ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2), value: pileScale)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isVisible)
                .scaleEffect(
                    x: motion.scale * motion.stretch.width, y: motion.scale * motion.stretch.height, anchor: .top
                )
                .rotationEffect(.radians(motion.angle), anchor: .top)
                .offset(x: motion.position.x - size.width / 2, y: motion.position.y)
                .onChange(of: timeline.date) { previous, date in
                    motion.advance(by: date.timeIntervalSince(previous))
                }
        }
        .onChange(of: windowWidth) {
            // the corner moves with the window's edge, and tags hold on to it
            motion.jump(to: target)
        }
        .onChange(of: target) {
            if reduceMotion {
                motion.jump(to: target)
            } else {
                motion.target = target
            }
        }
        .onChange(of: countdown.state == .finished) { _, isFinished in
            if isFinished, !reduceMotion { motion.nudge() }
        }
        .allowsHitTesting(isVisible)
    }

    private func tag(_ countdown: ChipCountdown) -> some View {
        let isFinished = countdown.state == .finished

        return TimelineView(.periodic(from: .now, by: countdown.isRunning ? 0.25 : 60)) { timeline in
            let remaining = countdown.remaining(at: max(timeline.date, .now))

            Button(action: onOpen) {
                HStack(spacing: 8) {
                    ring(countdown, remaining: remaining)

                    Text(isFinished ? "Done" : ChipDuration.clock(remaining))
                        .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(countdown.isRunning || isFinished ? Color.primary : Color.appSecondaryText)
                        .fixedSize()

                    Text(key.line)
                        .font(.caption)
                        .foregroundStyle(Color.appSecondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 0)
                }
                .padding(.leading, 11)
                .padding(.trailing, isFinished ? 36 : 14)
                .frame(width: TimerStackLayout.tagSize.width, height: TimerStackLayout.tagSize.height)
                .opacity(showsText ? 1 : 0)
                .contentShape(Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
            }
            .buttonStyle(.plain)
            .clickablePointer()
            .help(key.line)
            .accessibilityLabel("Timer, \(key.line)")
            .accessibilityValue(
                isFinished ? "Done" : "\(ChipDuration.split(remaining.rounded(.up)))\(countdown.isRunning ? "" : ", paused")"
            )
            .overlay(alignment: .trailing) {
                if isFinished, showsText {
                    dismissButton
                        .padding(.trailing, 7)
                }
            }
        }
    }

    @ViewBuilder
    private func ring(_ countdown: ChipCountdown, remaining: TimeInterval) -> some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.14), lineWidth: 2.5)

            if countdown.state != .finished, countdown.duration > 0 {
                Circle()
                    .trim(from: 0, to: remaining / countdown.duration)
                    .stroke(Color.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            if !countdown.isRunning {
                Image(systemName: countdown.state == .finished ? "checkmark" : "pause.fill")
                    .font(.system(size: 7, weight: .black))
            }
        }
        .frame(width: 17, height: 17)
        .accessibilityHidden(true)
    }

    private var dismissButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                timers.reset(key)
            }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.appSecondaryText)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(GhostButtonStyle())
        .accessibilityLabel("Dismiss")
    }
}
