import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var store: Store
    @State private var month: Date = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var editor: EditorTarget?
    @State private var showLeaves = false

    private var monthDays: [DaySummary] {
        let cal = Calendar.current
        guard let range = cal.dateInterval(of: .month, for: month) else { return [] }
        return store.days(at: .now).values
            .filter { $0.day >= range.start && $0.day < range.end }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            let list = monthDays
            let total = list.reduce(0) { $0 + $1.worked }
            let overtime = list.reduce(0) { $0 + WorkCalc.overtime($1.worked, on: $1.day, settings: store.settings) }
            let workDays = list.filter { $0.worked > 0 }.count

            List {
                Section {
                    HStack {
                        Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                            .accessibilityLabel("上個月")
                        Spacer()
                        Text(Fmt.yearMonth(month)).font(.headline)
                        Spacer()
                        Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                            .accessibilityLabel("下個月")
                    }
                    .buttonStyle(.borderless)
                    HStack(spacing: 10) {
                        StatTile(title: "出勤天數", value: "\(workDays)", unit: "天")
                        StatTile(title: "總工時", value: total.hoursText, unit: "h")
                        StatTile(title: "加班", value: overtime.hoursText, unit: "h", tint: Theme.amber)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                .listRowSeparator(.hidden)

                if list.isEmpty {
                    ContentUnavailableView("這個月還沒有紀錄",
                                           systemImage: "calendar",
                                           description: Text("到「今日」打卡，或按右上角「＋」補登。"))
                        .listRowBackground(Color.clear)
                }

                ForEach(list) { day in
                    Section {
                        ForEach(day.shifts) { s in
                            Button { editor = .edit(s) } label: { ShiftRow(shift: s) }
                                .swipeActions {
                                    Button(role: .destructive) { store.delete(s) } label: {
                                        Label("刪除", systemImage: "trash")
                                    }
                                }
                        }
                        if day.hasLive, let a = store.active {
                            Button { editor = .active } label: {
                                HStack {
                                    Text("\(Fmt.hm(a.start)) – 上班中")
                                        .font(.body.monospacedDigit())
                                        .foregroundStyle(Theme.accent)
                                    Spacer()
                                    Image(systemName: "pencil").foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        dayHeader(day)
                    }
                    .listRowBackground(RowBackground())
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("出勤紀錄")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showLeaves = true } label: { Label("請假", systemImage: "calendar.badge.minus") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editor = .new } label: { Image(systemName: "plus") }
                        .accessibilityLabel("補登")
                }
            }
            .sheet(item: $editor) { target in
                ShiftEditor(target: target)
            }
            .sheet(isPresented: $showLeaves) { LeaveView() }
        }
    }

    private func dayHeader(_ day: DaySummary) -> some View {
        let ot = WorkCalc.overtime(day.worked, on: day.day, settings: store.settings)
        return HStack(spacing: 8) {
            Text("\(Fmt.dayNumber(day.day)) 日").font(.headline).foregroundStyle(.primary)
            Text(Fmt.weekday(day.day))
            let kind = store.dayKind(day.day)
            if kind != .workday {
                Text(kind.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color.red.opacity(0.1), in: Capsule())
            }
            Spacer()
            Text("\(day.worked.hoursText) 小時").monospacedDigit()
            if ot > 0 {
                Text("加班 \(ot.hoursText)h")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.amber.opacity(0.12), in: Capsule())
            }
        }
        .textCase(nil)
    }

    private func shiftMonth(_ delta: Int) {
        if let m = Calendar.current.date(byAdding: .month, value: delta, to: month) { month = m }
    }
}
