import SwiftUI
import WidgetKit

private let accent = Color(red: 0.24, green: 0.36, blue: 0.86)
private let amber = Color(red: 0.85, green: 0.45, blue: 0.05)

private let hmFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "HH:mm"
    return f
}()
private func hm(_ d: Date) -> String { hmFormatter.string(from: d) }
private func hours(_ t: TimeInterval) -> String { String(format: "%.1f", max(0, t) / 3600) }

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(StatusEntry(date: .now, snapshot: context.isPreview ? .preview : WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let snap = WidgetSnapshot.load()
        let now = Date()
        // 上班中每 15 分鐘更新一次進度；沒上班就等 App 有變動再更新
        let count = (snap?.isWorking ?? false) ? 16 : 1
        let entries = (0..<count).map { i in
            StatusEntry(date: now.addingTimeInterval(Double(i) * 15 * 60), snapshot: snap)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension WidgetSnapshot {
    static var preview: WidgetSnapshot {
        let now = Date()
        return WidgetSnapshot(updated: now, isWorking: true, isOnBreak: false,
                              start: now.addingTimeInterval(-3 * 3600), targetEnd: now.addingTimeInterval(6 * 3600),
                              todayWorked: 3 * 3600, targetSeconds: 8 * 3600,
                              lunchStartMinutes: nil, lunchEndMinutes: nil,
                              monthOvertimeHours: 12.5, monthPay: 2800, lastOut: nil)
    }
}

struct WorkTimeStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WorkTimeStatus", provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("今日工時")
        .description("已工作時數、預計下班與本月加班。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    private var snap: WidgetSnapshot? { entry.snapshot }
    private var worked: TimeInterval { snap?.worked(at: entry.date) ?? 0 }
    private var target: TimeInterval { snap?.targetSeconds ?? 8 * 3600 }
    private var progress: Double { min(1, worked / max(1, target)) }
    private var status: String {
        guard let s = snap else { return "尚未上班" }
        if s.isWorking { return s.isOnBreak ? "休息中" : "上班中" }
        return s.lastOut != nil ? "已下班" : "尚未上班"
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: 鎖定畫面

    private var circular: some View {
        Gauge(value: progress) {
            Image(systemName: "clock")
        } currentValueLabel: {
            Text(hours(worked))
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(status, systemImage: "clock.fill").font(.headline)
            if let s = snap, s.isWorking, !s.isOnBreak, let end = s.targetEnd {
                Text("下班 \(hm(end)) · 還有 ").font(.caption) + Text(end, style: .timer).font(.caption)
            } else {
                Text("今天 \(hours(worked)) 小時").font(.caption)
            }
            Text("本月加班 \(String(format: "%.1f", snap?.monthOvertimeHours ?? 0)) h").font(.caption2)
        }
    }

    private var inline: some View {
        if let s = snap, s.isWorking, let end = s.targetEnd {
            Text("\(Image(systemName: "clock")) 下班 \(hm(end))")
        } else {
            Text("\(Image(systemName: "clock")) 今天 \(hours(worked)) 小時")
        }
    }

    // MARK: 主畫面

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(status).font(.caption.weight(.semibold)).foregroundStyle(snap?.isWorking == true ? accent : .secondary)
                Spacer()
                Image(systemName: "clock.fill").foregroundStyle(accent)
            }
            Spacer(minLength: 0)
            Text(hours(worked)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                + Text(" h").font(.caption).foregroundColor(.secondary)
            ProgressView(value: progress).tint(worked >= target ? amber : accent)
            if let s = snap, s.isWorking, let end = s.targetEnd {
                Text("下班 \(hm(end))").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("本月加班 \(String(format: "%.1f", snap?.monthOvertimeHours ?? 0)) h").font(.caption).foregroundStyle(.secondary)
            }
        }
        .widgetURL(URL(string: "worktime://today"))
    }

    private var medium: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 10)
                Circle().trim(from: 0, to: progress)
                    .stroke(worked >= target ? amber : accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(hours(worked)).font(.title2.weight(.bold)).monospacedDigit()
                    Text("小時").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                Text(status).font(.headline).foregroundStyle(snap?.isWorking == true ? accent : .primary)
                if let s = snap, let start = s.start, s.isWorking {
                    Text("上班 \(hm(start))").font(.subheadline)
                    if let end = s.targetEnd {
                        if s.isOnBreak {
                            Text("預計下班 \(hm(end))").font(.subheadline)
                        } else {
                            (Text("下班 \(hm(end)) · ") + Text(end, style: .timer)).font(.subheadline).monospacedDigit()
                        }
                    }
                } else {
                    Text("今天還沒上班或已下班").font(.subheadline).foregroundStyle(.secondary)
                }
                Text("本月加班 \(String(format: "%.1f", snap?.monthOvertimeHours ?? 0)) h"
                     + (snap?.monthPay.map { " · NT$ \(Int($0).formatted())" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}
