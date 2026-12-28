//
//  KitchenTimerActivity.swift
//  claudia-cooks-ios-timers
//

import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct KitchenTimerWidgets: WidgetBundle {
    var body: some Widget {
        KitchenTimerActivity()
    }
}

//* a running timer on the lock screen and in the Dynamic Island
struct KitchenTimerActivity: Widget {
    static let apricot = Color(red: 0.945, green: 0.698, blue: 0.447)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<KitchenTimerMetadata>.self) { context in
            TimerRow(line: context.attributes.metadata?.line ?? "", state: context.state)
                .padding(16)
                .foregroundStyle(.white)
                .activityBackgroundTint(.black.opacity(0.72))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TimerRow(line: context.attributes.metadata?.line ?? "", state: context.state)
                }
            } compactLeading: {
                Image(systemName: "timer")
                    .foregroundStyle(Self.apricot)
            } compactTrailing: {
                TimerClock(mode: context.state.mode)
                    .foregroundStyle(Self.apricot)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 58)
            } minimal: {
                Image(systemName: "timer")
                    .foregroundStyle(Self.apricot)
            }
        }
    }
}

private struct TimerRow: View {
    let line: String
    let state: AlarmPresentationState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(line)
                .font(.subheadline)
                .lineLimit(2)
            HStack(spacing: 12) {
                TimerClock(mode: state.mode)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .foregroundStyle(KitchenTimerActivity.apricot)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                switch state.mode {
                case .countdown:
                    button("pause.fill", "Pause", PauseKitchenTimer(state.alarmID))
                    button("xmark", "Cancel", CancelKitchenTimer(state.alarmID))
                case .paused:
                    button("play.fill", "Resume", ResumeKitchenTimer(state.alarmID))
                    button("xmark", "Cancel", CancelKitchenTimer(state.alarmID))
                default:
                    EmptyView()
                }
            }
        }
    }

    private func button(_ systemImage: String, _ label: String, _ intent: some LiveActivityIntent) -> some View {
        Button(intent: intent) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 46, height: 46)
                .background(.white.opacity(0.16), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct TimerClock: View {
    let mode: AlarmPresentationState.Mode

    var body: some View {
        Group {
            switch mode {
            case .countdown(let countdown):
                Text(timerInterval: Date.now...max(countdown.fireDate, .now), countsDown: true)
            case .paused(let paused):
                let left = Duration.seconds(max(paused.totalCountdownDuration - paused.previouslyElapsedDuration, 0))
                Text(left, format: .time(pattern: left >= .seconds(3600) ? .hourMinuteSecond : .minuteSecond))
            default:
                Text("0:00")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
