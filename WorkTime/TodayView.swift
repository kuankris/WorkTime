import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @State private var editor: EditorTarget?

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                TodayContent(now: context.date, editor: $editor)
            }
            .background { AppBackground() }
            .navigationTitle("今日工時")
            .sheet(item: $editor) { target in
                ShiftEditor(target: target)
            }
        }
    }
}

private struct TodayContent: View {
    @EnvironmentObject private var store: Store
    let now: Date
    @Binding var editor: EditorTarget?

    var body: some View {
        let days = store.days(at: now)
        let today = days[Calendar.current.startOfDay(for: now)]
        ScrollView {
            VStack(spacing: 16) {
                header
                ringCard(today: today)
                actionButtons
                RainChip()
                PetCard(pet: PetState.compute(store: store, now: now))
                let issues = store.anomalies(now: now)
                if !issues.isEmpty {
                    AnomalyCard(anomalies: issues, editor: $editor)
                }
                weekCard(days: days)
                OvertimeLimitCard(title: "本月加班", period: store.overtimePeriod(containing: now), overtime: store.monthOvertime(containing: now, now: now),
                                  pay: store.settings.monthlySalary > 0 ? store.monthOvertimePay(containing: now, now: now) : nil)
                todayList(today: today)
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
    }

    // MARK: 狀態

    private var statusText: String {
        if let a = store.active { return a.isOnBreak ? "休息中" : "上班中" }
        let hasToday = store.shifts.contains { Calendar.current.isDate($0.start, inSameDayAs: now) }
        return hasToday ? "已下班" : "尚未上班"
    }

    private var statusColor: Color {
        guard let a = store.active else { return .secondary }
        return a.isOnBreak ? Theme.amber : Theme.accent
    }

    private var header: some View {
        HStack {
            Text(Fmt.monthDayWeek(now))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Label(statusText, systemImage: "circle.fill")
                .labelStyle(StatusLabelStyle())
                .font(.footnote.weight(.semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(statusColor.opacity(0.12), in: Capsule())
        }
    }

    // MARK: 圓環

    private func ringCard(today: DaySummary?) -> some View {
        let worked = today?.worked ?? 0
        let target = store.settings.targetSeconds
        let over = worked >= target
        let progress = target > 0 ? min(1, worked / target) : 0
        let overtime = WorkCalc.overtime(worked, on: now, settings: store.settings)

        let remainText: String = {
            if over {
                return "超過標準 \((worked - target).hmText)" + (overtime > 0 ? " · 加班 \(overtime.hmText)" : "")
            }
            return "距離下班還有 \((target - worked).hmText)"
        }()

        let (outLabel, outValue): (String, String) = {
            if let a = store.active {
                if over { return ("滿工時於", Fmt.hm(now.addingTimeInterval(-(worked - target)))) }
                if a.isOnBreak { return ("預計下班", "休息中") }
                if let end = store.estimatedEnd(now: now) { return ("預計下班", Fmt.hm(end)) }
                return ("預計下班", "—")
            }
            if let last = today?.lastOut { return ("下班", Fmt.hm(last)) }
            return ("預計下班", "—")
        }()

        return VStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(Color(.systemGray5), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(over ? Theme.amber : Theme.accent,
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: progress)
                VStack(spacing: 4) {
                    Text("今日已工作")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(worked.hmsText)
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(remainText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(over ? Theme.amber : .secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
            }
            .frame(width: 236, height: 236)
            .accessibilityElement(children: .combine)

            Divider()

            HStack(spacing: 0) {
                trioItem("上班", today?.firstIn.map(Fmt.hm) ?? "—")
                Divider().frame(height: 36)
                trioItem("休息", "\(Int(((today?.breakSeconds ?? 0) / 60).rounded())) 分")
                Divider().frame(height: 36)
                trioItem(outLabel, outValue)
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .cardBackground(24)
    }

    private func trioItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 按鈕

    private var actionButtons: some View {
        let isWorking = store.active != nil
        let isOnBreak = store.active?.isOnBreak ?? false
        return HStack(spacing: 10) {
            Button {
                if isWorking { withAnimation(.easeIn(duration: 0.25)) { _ = store.clockOut() } } else { store.clockIn() }
            } label: {
                Label(isWorking ? "下班打卡" : "上班打卡", systemImage: "clock")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Color(.systemBackground))
                    .background(isWorking ? Color(.label) : Theme.accent,
                                in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: isWorking)

            Button {
                store.toggleBreak()
            } label: {
                Text(isOnBreak ? "結束休息" : "休息")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 100, height: 56)
                    .foregroundStyle(isOnBreak ? Theme.amber : .primary)
                    .cardBackground(16, tint: isOnBreak ? Theme.amber.opacity(0.15) : nil)
            }
            .buttonStyle(.plain)
            .disabled(!isWorking)
            .opacity(isWorking ? 1 : 0.45)
        }
    }

    // MARK: 本週

    private func weekCard(days: [Date: DaySummary]) -> some View {
        let cal = Calendar.current
        let start = WorkCalc.weekStart(for: now)
        let target = store.settings.targetSeconds
        let week: [WeekItem] = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: start) ?? start
            return WeekItem(day: d, worked: days[d]?.worked ?? 0)
        }
        let total = week.reduce(0) { $0 + $1.worked }
        let maxValue = max(target * 1.25, week.map { $0.worked }.max() ?? 0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("本週累計").font(.headline)
                Spacer()
                Text(total.hoursText).font(.title3.weight(.bold).monospacedDigit())
                Text("/ \((store.settings.targetHours * 5).formatted()) 小時")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week) { item in
                    let isToday = cal.isDate(item.day, inSameDayAs: now)
                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 6).fill(Color(.systemGray6))
                            RoundedRectangle(cornerRadius: 6)
                                .fill(item.worked > target ? Theme.amber : Theme.accent)
                                .frame(height: maxValue > 0 ? 72 * item.worked / maxValue : 0)
                        }
                        .frame(height: 72)
                        Text(isToday ? "今天" : Fmt.weekday(item.day))
                            .font(.caption2.weight(isToday ? .semibold : .regular))
                            .foregroundStyle(isToday ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .cardBackground(20)
    }

    // MARK: 今日紀錄

    private func todayList(today: DaySummary?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let today, !today.shifts.isEmpty || today.hasLive {
                Text("今日紀錄").font(.headline).padding(.bottom, 6)
                ForEach(today.shifts) { s in
                    Divider()
                    Button { editor = .edit(s) } label: { ShiftRow(shift: s) }
                        .buttonStyle(.plain)
                        .padding(.vertical, 10)
                }
                if today.hasLive, let a = store.active {
                    Divider()
                    Button { editor = .active } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(Fmt.hm(a.start)) – 上班中")
                                    .font(.body.monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                Text(([a.placeName, a.isAuto ? "自動打卡" : nil, "點此修改上班時間"] as [String?]).compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 10)
                }
            } else {
                Text("今天還沒有打卡。忘記打卡了嗎？")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button { editor = .new } label: {
                Label("補登一筆", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardBackground(20)
    }
}

private struct WeekItem: Identifiable {
    let day: Date
    let worked: TimeInterval
    var id: Date { day }
}

/// 狀態標籤：小圓點＋文字
private struct StatusLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 7))
            configuration.title
        }
    }
}
