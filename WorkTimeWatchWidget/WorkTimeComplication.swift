import SwiftUI
import WidgetKit

private let accent = Color(red: 0.54, green: 0.62, blue: 0.96)
private let amber = Color(red: 0.94, green: 0.64, blue: 0.31)
private let green = Color(red: 0.35, green: 0.80, blue: 0.50)

struct Entry: TimelineEntry {
    let date: Date
    let state: WatchState?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, state: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, state: WatchState.loadShared() ?? Self.sample))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        let st = WatchState.loadShared()
        var entries = [Entry(date: now, state: st)]
        // 進度圓環每 15 分鐘更新一次；到「可下班」「開始算加班」時切換
        if let st, st.isWorking {
            var t = now
            for _ in 0..<40 { t = t.addingTimeInterval(15 * 60); entries.append(Entry(date: t, state: st)) }
            entries += st.changePoints(after: now).map { Entry(date: $0, state: st) }
            entries.sort { $0.date < $1.date }
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    static let sample = WatchState(updated: .now, isWorking: true, isOnBreak: false,
                                   start: .now.addingTimeInterval(-5 * 3600),
                                   targetEnd: .now.addingTimeInterval(4 * 3600),
                                   overtimeStart: .now.addingTimeInterval(4.5 * 3600),
                                   targetSeconds: 8 * 3600, todayWorked: 4 * 3600,
                                   periodOvertimeHours: 12.5,
                                   periodStart: .now, periodEnd: .now, lastOut: nil)
}

private func phaseColor(_ p: WatchState.Phase) -> Color {
    switch p { case .off: .gray; case .working: accent; case .canLeave: green; case .overtime: amber }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        if let st = entry.state {
            let phase = st.phase(at: entry.date)
            switch family {
            case .accessoryCircular: circular(st, phase)
            case .accessoryCorner: corner(st, phase)
            case .accessoryInline: inline(st, phase)
            default: rectangular(st, phase)
            }
        } else {
            Image(systemName: "clock.badge.questionmark").widgetAccentable()
        }
    }

    // 圓形：進度圈＋倒數
    @ViewBuilder private func circular(_ st: WatchState, _ phase: WatchState.Phase) -> some View {
        let now = entry.date
        Gauge(value: st.isWorking ? st.progress(at: now) : min(st.todayWorked / max(st.targetSeconds, 1), 1)) {
            Image(systemName: icon(phase))
        } currentValueLabel: {
            switch phase {
            case .off: Image(systemName: icon(phase))
            case .working:
                if let t = st.targetEnd { Text(t, style: .timer).monospacedDigit() }
            case .canLeave: Image(systemName: "checkmark")
            case .overtime:
                if let o = st.overtimeStart { Text(o, style: .timer).monospacedDigit() }
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(phaseColor(phase))
        .widgetAccentable()
    }

    // 角落：圖示＋外圈進度
    @ViewBuilder private func corner(_ st: WatchState, _ phase: WatchState.Phase) -> some View {
        Image(systemName: icon(phase))
            .font(.title3)
            .widgetAccentable()
            .widgetLabel {
                Gauge(value: st.isWorking ? st.progress(at: entry.date) : 0) {
                    Text("工時")
                }
                .tint(phaseColor(phase))
            }
    }

    // 一行文字
    @ViewBuilder private func inline(_ st: WatchState, _ phase: WatchState.Phase) -> some View {
        switch phase {
        case .off: Text("加班 \(String(format: "%.1f", st.periodOvertimeHours))h")
        case .working:
            if let t = st.targetEnd { Text("下班 \(t, style: .timer)") }
        case .canLeave: Text("✅ 可以下班了")
        case .overtime:
            if let o = st.overtimeStart { Text("🔥 加班 \(o, style: .timer)") }
        }
    }

    // 長方形：階段＋倒數＋本期加班
    @ViewBuilder private func rectangular(_ st: WatchState, _ phase: WatchState.Phase) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(title(phase, st), systemImage: icon(phase))
                .font(.headline).foregroundStyle(phaseColor(phase)).widgetAccentable()
            switch phase {
            case .off:
                Text("今日 \(String(format: "%.1f", st.todayWorked / 3600)) h").font(.body.monospacedDigit())
            case .working:
                if let t = st.targetEnd {
                    Text(t, style: .timer).font(.body.monospacedDigit())
                }
            case .canLeave:
                if let o = st.overtimeStart {
                    Text("再 \(Text(o, style: .timer)) 算加班").font(.body.monospacedDigit())
                }
            case .overtime:
                if let o = st.overtimeStart {
                    Text(o, style: .timer).font(.body.monospacedDigit())
                }
            }
            Text("本期加班 \(String(format: "%.1f", st.periodOvertimeHours)) / 46h")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func icon(_ p: WatchState.Phase) -> String {
        switch p {
        case .off: "moon.zzz.fill"
        case .working: "briefcase.fill"
        case .canLeave: "checkmark.circle.fill"
        case .overtime: "flame.fill"
        }
    }
    private func title(_ p: WatchState.Phase, _ st: WatchState) -> String {
        switch p {
        case .off: "未上班"
        case .working: st.isOnBreak ? "休息中" : "距離下班"
        case .canLeave: "可以下班了"
        case .overtime: "加班中"
        }
    }
}

@main
struct WorkTimeComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WorkTimeComplication", provider: Provider()) { entry in
            ComplicationView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("WorkTime")
        .description("下班倒數、可下班、加班計時")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
