import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject private var store: Store
    @State private var period: Period = .week
    @State private var offset = 0

    enum Period: String, CaseIterable, Identifiable {
        case week = "週"
        case month = "月"
        var id: Self { self }
    }

    struct Bar: Identifiable {
        let day: Date
        let kind: String
        let hours: Double
        var id: String { "\(day.timeIntervalSince1970)-\(kind)" }
    }

    struct Summary {
        var label = ""
        var bars: [Bar] = []
        var total: TimeInterval = 0
        var overtime: TimeInterval = 0
        /// 算進每月上限的加班
        var limitOvertime: TimeInterval = 0
        var pay: Double = 0
        var workDays = 0
        var longest: TimeInterval = 0
        var avgIn = "—"
        var avgOut = "—"
    }

    var body: some View {
        NavigationStack {
            let s = summary()
            ScrollView {
                VStack(spacing: 16) {
                    Picker("期間", selection: $period) {
                        ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: period) { offset = 0 }

                    HStack {
                        Button { offset -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                            .accessibilityLabel("上一期")
                        Spacer()
                        Text(s.label).font(.headline)
                        Spacer()
                        Button { offset += 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                            .accessibilityLabel("下一期")
                    }

                    chartCard(s)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        StatTile(title: "出勤天數", value: "\(s.workDays)", unit: "天")
                        StatTile(title: "平均每日", value: s.workDays > 0 ? (s.total / Double(s.workDays)).hoursText : "0", unit: "h")
                        StatTile(title: "加班", value: s.overtime.hoursText, unit: "h", tint: Theme.amber)
                        StatTile(title: "平均上班", value: s.avgIn)
                        StatTile(title: "平均下班", value: s.avgOut)
                        StatTile(title: "最長一天", value: s.longest.hoursText, unit: "h")
                    }

                    if period == .month {
                        OvertimeLimitCard(title: "當月加班上限", overtime: s.limitOvertime)
                    }

                    payCard(s)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background { AppBackground() }
            .navigationTitle("統計")
        }
    }

    private func chartCard(_ s: Summary) -> some View {
        let targetHours = store.settings.targetHours
        let axisFormat: Date.FormatStyle = period == .week
            ? .dateTime.weekday(.abbreviated)
            : .dateTime.day()
        return VStack(alignment: .leading, spacing: 8) {
            Text("總工時").font(.footnote).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.total.hoursText).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                Text("小時").foregroundStyle(.secondary)
                Spacer()
                Text("加班 \(s.overtime.hoursText) h")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Theme.amber.opacity(0.12), in: Capsule())
            }
            Chart {
                ForEach(s.bars) { b in
                    BarMark(x: .value("日期", b.day, unit: .day),
                            y: .value("小時", b.hours))
                        .foregroundStyle(by: .value("類型", b.kind))
                        .cornerRadius(3)
                }
                RuleMark(y: .value("標準", targetHours))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.secondary)
            }
            .chartForegroundStyleScale(["正常工時": Theme.accent, "超出標準": Theme.amber])
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 5)) { _ in
                    AxisValueLabel(format: axisFormat)
                }
            }
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 210)
        }
        .padding(16)
        .cardBackground(22)
    }

    private func payCard(_ s: Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.settings.monthlySalary > 0
                 ? "加班費試算 · 底薪 NT$ \(Int(store.settings.monthlySalary).formatted()) · 時薪 NT$ \(store.settings.hourlyRate.formatted(.number.precision(.fractionLength(0...1))))"
                 : "加班費試算 · 請到「設定」填每月底薪")
                .font(.footnote).opacity(0.75)
            Text("NT$ \(Int(s.pay.rounded()).formatted())")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("依勞動部規定：時薪 = 月薪 ÷ 30 ÷ 8。平日前 2 小時 ×1⅓、之後 ×1⅔；休息日前 2 小時 ×1⅓、第 3–8 小時 ×1⅔、第 9 小時起 ×2⅔；國定假日、例假日 8 小時內加給一日工資，超過再依平日倍率。實際以薪資單為準。")
                .font(.caption).opacity(0.75)
        }
        .foregroundStyle(Color(.systemBackground))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(.label), in: RoundedRectangle(cornerRadius: 22))
    }

    // MARK: 計算

    private func summary() -> Summary {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var days: [Date] = []
        var result = Summary()

        switch period {
        case .week:
            let start = cal.date(byAdding: .day, value: offset * 7, to: WorkCalc.weekStart(for: today)) ?? today
            days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
            if let first = days.first, let last = days.last {
                result.label = "\(Fmt.md(first)) – \(Fmt.md(last))"
            }
        case .month:
            // 依加班週期（例如 24 號到下個月 23 號）
            let base = WorkCalc.overtimeCycle(for: today, cycleDay: store.settings.overtimeCycleDay).start
            let ref = cal.date(byAdding: .month, value: offset, to: base) ?? base
            let cycle = WorkCalc.overtimeCycle(for: ref, cycleDay: store.settings.overtimeCycleDay)
            let count = cal.dateComponents([.day], from: cycle.start, to: cycle.end).day ?? 30
            days = (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: cycle.start) }
            if let last = days.last {
                result.label = "\(Fmt.md(cycle.start)) – \(Fmt.md(last))"
            }
        }

        let map = store.days(at: .now)
        let target = store.settings.targetSeconds
        var ins: [Int] = []
        var outs: [Int] = []

        for d in days {
            let worked = map[d]?.worked ?? 0
            result.bars.append(Bar(day: d, kind: "正常工時", hours: min(worked, target) / 3600))
            result.bars.append(Bar(day: d, kind: "超出標準", hours: max(0, worked - target) / 3600))
            guard let sum = map[d], worked > 0 else { continue }
            result.total += worked
            result.workDays += 1
            result.longest = max(result.longest, worked)
            let ot = WorkCalc.overtime(worked, on: d, settings: store.settings)
            result.overtime += ot
            result.limitOvertime += WorkCalc.limitOvertime(worked, on: d, settings: store.settings)
            result.pay += WorkCalc.overtimePay(ot, on: d, settings: store.settings)
            if let first = sum.firstIn {
                let c = cal.dateComponents([.hour, .minute], from: first)
                ins.append((c.hour ?? 0) * 60 + (c.minute ?? 0))
            }
            if !sum.hasLive, let last = sum.lastOut {
                let c = cal.dateComponents([.hour, .minute], from: last)
                let extra = cal.isDate(last, inSameDayAs: d) ? 0 : 1440
                outs.append((c.hour ?? 0) * 60 + (c.minute ?? 0) + extra)
            }
        }
        if !ins.isEmpty { result.avgIn = Fmt.minutesOfDay(ins.reduce(0, +) / ins.count) }
        if !outs.isEmpty { result.avgOut = Fmt.minutesOfDay(outs.reduce(0, +) / outs.count) }
        return result
    }
}
