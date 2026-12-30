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

//* a quick flight for where a timer is, and a size that springs back once as it lands
enum TimerSpring {
    static let glide = Animation.spring(response: 0.3, dampingFraction: 0.82)
    static let size = Animation.spring(response: 0.3, dampingFraction: 0.6)
}

//! unlike offset, this moves a view on its own animation, where offset takes the animations of the views inside it
nonisolated struct GlideEffect: GeometryEffect {
    var offset: CGSize

    var animatableData: CGSize.AnimatableData {
        get { offset.animatableData }
        set { offset.animatableData = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: offset.width, y: offset.height))
    }
}

//* the started timers as glass tags in the top right corner, apart from the one the modal shows
struct HangingTimers: View {
    let openKey: ChipTimers.Key?
    let launch: TimerLaunch?
    let clearHeight: CGFloat
    var timers = ChipTimers.shared
    //* takes the tag's frame too, which the modal grows out of
    let onOpen: (ChipTimers.Key, CGRect) -> Void

    @State private var isHovered = false
    @State private var hoveredOrder: [ChipTimers.Key] = []

    var body: some View {
        let keys = timers.started(keeping: isHovered ? hoveredOrder : []).filter { $0 != openKey }
        let layout = TimerStackLayout(count: keys.count, clearHeight: clearHeight, isOpen: isHovered)

        GeometryReader { window in
            ZStack(alignment: .topLeading) {
                if keys.count > 1 {
                    // covers the gaps too, so the pile stays open while the pointer crosses them
                    Color.clear
                        .frame(width: TimerStackLayout.tagSize.width, height: layout.height)
                        .contentShape(Rectangle())
                        .onHover { isInside in
                            if isInside, !isHovered { hoveredOrder = keys }
                            isHovered = isInside
                        }
                        .offset(
                            x: window.size.width - TimerStackLayout.margin.width - TimerStackLayout.tagSize.width,
                            y: TimerStackLayout.margin.height
                        )
                        .accessibilityHidden(true)
                }

                ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                    let frame = layout.frame(index, width: window.size.width)

                    HangingTimerTag(
                        key: key,
                        slot: CGPoint(x: frame.midX, y: frame.midY),
                        windowWidth: window.size.width,
                        launchFrame: launch?.key == key ? launch?.frame : nil,
                        pileScale: layout.scale(index),
                        isVisible: layout.isVisible(index),
                        showsText: !layout.isPile || index == 0,
                        timers: timers,
                        onOpen: { onOpen(key, frame) }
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
        .onChange(of: openKey) {
            // the modal takes the pointer, and the tags under it never report it leaving
            isHovered = false
        }
    }
}

private struct HangingTimerTag: View {
    let key: ChipTimers.Key
    let slot: CGPoint
    let windowWidth: CGFloat
    let pileScale: CGFloat
    let isVisible: Bool
    let showsText: Bool
    let timers: ChipTimers
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    //* the modal's clock, until the tag is on screen and can fly from it
    @State private var start: CGPoint?
    @State private var finishCount = 0
    @State private var isRingHovered = false
    @State private var isRingPressed = false
    @State private var isTagHovered = false
    @State private var isPressed = false

    init(
        key: ChipTimers.Key, slot: CGPoint, windowWidth: CGFloat, launchFrame: CGRect?, pileScale: CGFloat,
        isVisible: Bool, showsText: Bool, timers: ChipTimers, onOpen: @escaping () -> Void
    ) {
        self.key = key
        self.slot = slot
        self.windowWidth = windowWidth
        self.pileScale = pileScale
        self.isVisible = isVisible
        self.showsText = showsText
        self.timers = timers
        self.onOpen = onOpen

        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        _start = State(initialValue: reducesMotion ? nil : launchFrame.map { CGPoint(x: $0.midX, y: $0.midY) })
    }

    var body: some View {
        let size = TimerStackLayout.tagSize
        let countdown = timers.countdown(for: key, duration: 0)
        let center = start ?? slot
        // measured from the window's right edge, so a resize moves the tag without an animation
        let place = CGSize(width: center.x - windowWidth - size.width / 2, height: center.y - size.height / 2)

        tag(countdown)
            .frame(width: size.width, height: size.height)
            .scaleEffect(pileScale, anchor: .bottom)
            .opacity(isVisible ? 1 : 0)
            .animation(reduceMotion ? nil : TimerSpring.glide, value: pileScale)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isVisible)
            .keyframeAnimator(initialValue: 1.0, trigger: finishCount) { tag, scale in
                tag.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(1.08, duration: 0.1)
                SpringKeyframe(1.0, duration: 0.25, spring: Spring(response: 0.25, dampingRatio: 0.7))
            }
            .animation(reduceMotion ? nil : TimerSpring.size) { $0.scaleEffect(start == nil ? 1 : 1.5) }
            .animation(reduceMotion ? nil : TimerSpring.glide) { $0.modifier(GlideEffect(offset: place)) }
            .offset(x: windowWidth)
            .onAppear { start = nil }
            .onChange(of: countdown.state == .finished) { _, isFinished in
                if isFinished, !reduceMotion { finishCount += 1 }
            }
            .allowsHitTesting(isVisible)
    }

    private func tag(_ countdown: ChipCountdown) -> some View {
        let isFinished = countdown.state == .finished
        let words = key.language.chipWords

        return TimelineView(.periodic(from: .now, by: countdown.isRunning ? 0.25 : 60)) { timeline in
            let remaining = countdown.remaining(at: max(timeline.date, .now))

            Button(action: onOpen) {
                HStack(spacing: 8) {
                    ring(countdown, remaining: remaining)

                    Text(isFinished ? words.done : ChipDuration.clock(remaining))
                        .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(countdown.isRunning || isFinished ? Color.appText : Color.appSecondaryText)
                        .fixedSize()

                    Text(key.line)
                        .font(.caption)
                        .foregroundStyle(isTagHovered ? Color.appText : Color.appSecondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .motion(Motion.color, value: isTagHovered)

                    Spacer(minLength: 0)
                }
                .padding(.leading, 11)
                .padding(.trailing, 36)
                .frame(width: TimerStackLayout.tagSize.width, height: TimerStackLayout.tagSize.height)
                .opacity(showsText ? 1 : 0)
                .contentShape(.leaf(7, 19))
                .glassEffect(.regular, in: .leaf(7, 19))
            }
            .buttonStyle(PressReportingStyle(isPressed: $isPressed))
            .clickablePointer()
            .onHover { isTagHovered = $0 }
            .help(key.line)
            .accessibilityLabel("\(words.timer), \(key.line)")
            .accessibilityValue(
                isFinished ? words.done : ChipDuration.split(remaining.rounded(.up), words: words) + (countdown.isRunning ? "" : ", \(words.paused)")
            )
            .overlay(alignment: .leading) {
                if !isFinished, showsText {
                    pauseButton(countdown)
                        .padding(.leading, 3.5)
                }
            }
            .overlay(alignment: .trailing) {
                if showsText {
                    dismissButton
                        .padding(.trailing, 7)
                }
            }
            .modifier(PressScale(isPressed: isPressed))
        }
    }

    @ViewBuilder
    private func ring(_ countdown: ChipCountdown, remaining: TimeInterval) -> some View {
        ZStack {
            Circle()
                .stroke(Color.appText.opacity(isRingHovered ? 0.3 : 0.14), lineWidth: 2.5)

            if countdown.state != .finished, countdown.duration > 0 {
                Circle()
                    .trim(from: 0, to: remaining / countdown.duration)
                    .stroke(Color.appText, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            if !countdown.isRunning || isRingHovered {
                Image(systemName: countdown.state == .finished ? "checkmark" : "pause.fill")
                    .font(.system(size: 7, weight: .black))
                    .foregroundStyle(countdown.isRunning ? Color.appSecondaryText : Color.appText)
            }
        }
        .motion(Motion.color, value: isRingHovered)
        .motion(Motion.color, value: countdown.isRunning)
        .frame(width: 17, height: 17)
        .modifier(PressScale(isPressed: isRingPressed))
        .accessibilityHidden(true)
    }

    //* lies over the ring, which draws the icon
    private func pauseButton(_ countdown: ChipCountdown) -> some View {
        let words = key.language.chipWords
        let title = countdown.isRunning ? words.pause : words.resume

        return Button {
            if countdown.isRunning {
                timers.pause(key)
            } else {
                timers.start(key, duration: countdown.duration)
            }
        } label: {
            Color.clear
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(PressReportingStyle(isPressed: $isRingPressed))
        .clickablePointer()
        .onHover { isRingHovered = $0 }
        .onDisappear {
            isRingHovered = false
            isRingPressed = false
        }
        .help(title)
        .accessibilityLabel(title)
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
        .buttonStyle(GhostButtonStyle(shape: .leaf(3, 9)))
        .help(key.language.chipWords.dismiss)
        .accessibilityLabel(key.language.chipWords.dismiss)
    }
}
