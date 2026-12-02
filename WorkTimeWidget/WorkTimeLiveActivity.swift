import ActivityKit
import SwiftUI
import WidgetKit

private let accent = Color(red: 0.33, green: 0.47, blue: 0.95)
private let amber = Color(red: 1.0, green: 0.68, blue: 0.13)

private let hmFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "HH:mm"
    return f
}()

private func hm(_ d: Date) -> String { hmFormatter.string(from: d) }

private func remainText(_ t: TimeInterval) -> String {
    let m = max(0, Int(t / 60))
    return String(format: "%d:%02d", m / 60, m % 60)
}

/// 上班中的三個階段
private enum Phase { case working, canLeave, overtime }

/// 依現在時間判斷階段；靈動島在「預計下班」與「加班起算」時會因為過期重畫一次
private func phase(_ s: WorkTimeAttributes.ContentState) -> Phase {
    if s.isOnBreak { return .working }
    let now = Date()
    if now >= s.overtimeStart { return .overtime }
    if now >= s.targetEnd { return .canLeave }
    return .working
}

private let green = Color(red: 0.2, green: 0.78, blue: 0.35)

private func phaseIcon(_ s: WorkTimeAttributes.ContentState) -> (String, Color) {
    if s.isOnBreak { return ("pause.circle.fill", amber) }
    switch phase(s) {
    case .working: return ("clock.fill", accent)
    case .canLeave: return ("checkmark.circle.fill", green)
    case .overtime: return ("flame.fill", amber)
    }
}

/// 下方小字
private func footnote(_ s: WorkTimeAttributes.ContentState) -> String {
    let month = "本月加班 \(s.monthOvertimeHours.formatted(.number.precision(.fractionLength(0...1)))) h"
    switch phase(s) {
    case .canLeave:
        return "加班 \(hm(s.overtimeStart)) 起算 · \(month)"
    case .overtime:
        return "加班從 \(hm(s.overtimeStart)) 起算，滿 1 小時（\(hm(s.overtimeStart.addingTimeInterval(3600)))）才計 · \(month)"
    default:
        return "\(hm(s.overtimeStart)) 開始算加班 · \(month)"
    }
}

struct WorkTimeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkTimeAttributes.self) { context in
            Group {
                if let f = context.state.finished {
                    FinishedLockView(state: context.state, finish: f)
                } else {
                    LockScreenView(state: context.state)
                }
            }
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            if let f = s.finished {
                return finishedIsland(s, f)
            }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("上班").font(.caption2).foregroundStyle(.secondary)
                        Text(hm(s.start)).font(.headline.monospacedDigit())
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("下班").font(.caption2).foregroundStyle(.secondary)
                        Text(s.isOnBreak ? "休息中" : hm(s.targetEnd)).font(.headline.monospacedDigit())
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        MainTimer(state: s, font: .title2.weight(.bold))
                        if phase(s) == .working && !s.isOnBreak {
                            ProgressView(timerInterval: s.start...s.targetEnd, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .tint(accent)
                        }
                        Text(footnote(s))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: phaseIcon(s).0).foregroundStyle(phaseIcon(s).1)
            } compactTrailing: {
                CompactTrailing(state: s)
            } minimal: {
                Image(systemName: phaseIcon(s).0).foregroundStyle(phaseIcon(s).1)
            }
            .keylineTint(accent)
        }
    }
}

/// 靈動島縮小時右邊的字
private struct CompactTrailing: View {
    let state: WorkTimeAttributes.ContentState

    var body: some View {
        if state.isOnBreak {
            Text("休息").font(.caption.weight(.semibold))
        } else {
            switch phase(state) {
            case .working:
                Text(timerInterval: Date()...max(Date(), state.targetEnd), countsDown: true)
                    .monospacedDigit().multilineTextAlignment(.trailing)
                    .frame(width: 64).minimumScaleFactor(0.8)
                    .foregroundStyle(accent)
            case .canLeave:
                Text("可下班").font(.caption.weight(.semibold)).foregroundStyle(green)
            case .overtime:
                Text(state.overtimeStart, style: .timer)
                    .monospacedDigit().multilineTextAlignment(.trailing)
                    .frame(width: 64).minimumScaleFactor(0.8)
                    .foregroundStyle(amber)
            }
        }
    }
}

/// 主要的大字：上班中倒數下班 → 可以下班了 → 加班中計時
private struct MainTimer: View {
    let state: WorkTimeAttributes.ContentState
    let font: Font

    var body: some View {
        if state.isOnBreak {
            HStack(spacing: 6) {
                Image(systemName: "pause.circle.fill").foregroundStyle(amber)
                Text("休息中 · 還差 \(remainText(state.remainingAtPause)) 下班")
            }
            .font(font)
        } else {
            switch phase(state) {
            case .working:
                HStack(spacing: 6) {
                    Text("距離下班").font(.subheadline).foregroundStyle(.secondary)
                    Text(timerInterval: Date()...max(Date(), state.targetEnd), countsDown: true)
                        .font(font.monospacedDigit())
                        .foregroundStyle(.white)
                }
            case .canLeave:
                VStack(alignment: .leading, spacing: 2) {
                    Label("可以下班了", systemImage: "checkmark.circle.fill")
                        .font(font)
                        .foregroundStyle(green)
                    (Text("再 ")
                     + Text(timerInterval: Date()...max(Date(), state.overtimeStart), countsDown: true)
                     + Text(" 開始算加班"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            case .overtime:
                HStack(spacing: 6) {
                    Label("加班中", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(amber)
                    Text(state.overtimeStart, style: .timer)
                        .font(font.monospacedDigit())
                        .foregroundStyle(amber)
                }
            }
        }
    }
}

private struct LockScreenView: View {
    let state: WorkTimeAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("WorkTime", systemImage: "clock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                Spacer()
                Text("上班 \(hm(state.start)) · 下班 \(state.isOnBreak ? "休息中" : hm(state.targetEnd))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
            MainTimer(state: state, font: .title.weight(.bold))
                .foregroundStyle(.white)
            if phase(state) == .working && !state.isOnBreak {
                ProgressView(timerInterval: state.start...state.targetEnd, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accent)
            }
            Text(footnote(state))
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(16)
    }
}

private func hoursText(_ h: Double) -> String {
    h.formatted(.number.precision(.fractionLength(0...1)))
}

private func finishTint(_ f: WorkTimeAttributes.Finish) -> Color { f.reached ? .green : amber }

/// 下班後的靈動島
private func finishedIsland(_ s: WorkTimeAttributes.ContentState,
                            _ f: WorkTimeAttributes.Finish) -> DynamicIsland {
    DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
            Image(systemName: f.reached ? "checkmark.circle.fill" : "moon.stars.fill")
                .font(.system(size: 40))
                .foregroundStyle(finishTint(f))
                .symbolEffect(.bounce, value: f.end)
                .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
            VStack(alignment: .trailing, spacing: 2) {
                Text("今日").font(.caption2).foregroundStyle(.secondary)
                Text("\(hoursText(f.workedHours)) h").font(.title3.weight(.bold).monospacedDigit())
            }
            .padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
            Text(f.reached ? "今日工作達成！" : "下班囉，辛苦了")
                .font(.headline)
        }
        DynamicIslandExpandedRegion(.bottom) {
            Text(finishDetail(s, f)).font(.caption).foregroundStyle(.secondary)
        }
    } compactLeading: {
        Image(systemName: f.reached ? "checkmark.circle.fill" : "moon.stars.fill")
            .foregroundStyle(finishTint(f))
    } compactTrailing: {
        Text("\(hoursText(f.workedHours))h")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(finishTint(f))
    } minimal: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(finishTint(f))
    }
    .keylineTint(finishTint(f))
}

private func finishDetail(_ s: WorkTimeAttributes.ContentState, _ f: WorkTimeAttributes.Finish) -> String {
    var t = "\(hm(s.start)) – \(hm(f.end))"
    if f.overtimeHours > 0 { t += " · 加班 \(hoursText(f.overtimeHours)) h" }
    t += " · 本月加班 \(hoursText(s.monthOvertimeHours)) h"
    return t
}

/// 下班後的鎖定畫面
private struct FinishedLockView: View {
    let state: WorkTimeAttributes.ContentState
    let finish: WorkTimeAttributes.Finish

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(finishTint(finish).opacity(0.25), lineWidth: 6)
                Circle().trim(from: 0, to: min(finish.workedHours / 8, 1))
                    .stroke(finishTint(finish), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: finish.reached ? "checkmark" : "moon.stars.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(finishTint(finish))
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 4) {
                Text(finish.reached ? "🎉 今日工作達成！" : "下班囉，辛苦了")
                    .font(.headline)
                Text("共 \(hoursText(finish.workedHours)) 小時")
                    .font(.title3.weight(.bold).monospacedDigit())
                Text(finishDetail(state, finish))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}
