import SwiftUI

/// 請假紀錄與特休餘額
struct LeaveView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Leave?
    @State private var year = Calendar.current.component(.year, from: .now)

    private var yearLeaves: [Leave] {
        store.leaves.filter { Calendar.current.component(.year, from: $0.date) == year }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(verbatim: "\(year) 年").font(.headline)
                        Spacer()
                        Button { year += 1 } label: { Image(systemName: "chevron.right") }
                    }
                    .buttonStyle(.borderless)
                    annualCard
                    HStack {
                        ForEach([LeaveType.sick, .personal, .compensatory], id: \.self) { t in
                            StatTile(title: t.rawValue, value: days(store.leaveHoursUsed(t, year: year)), unit: "天")
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    if yearLeaves.isEmpty {
                        Text("今年還沒有請假紀錄").foregroundStyle(.secondary)
                    }
                    ForEach(yearLeaves) { leave in
                        Button { editing = leave } label: { row(leave) }
                            .foregroundStyle(.primary)
                            .swipeActions {
                                Button(role: .destructive) { store.deleteLeave(leave) } label: { Label("刪除", systemImage: "trash") }
                            }
                    }
                } header: {
                    Text("請假紀錄")
                }
            }
            .navigationTitle("請假")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = Leave(date: Calendar.current.startOfDay(for: .now), type: .annual, hours: 8) } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新增請假")
                }
            }
            .sheet(item: $editing) { leave in
                LeaveEditor(leave: leave, isNew: !store.leaves.contains { $0.id == leave.id })
            }
        }
    }

    private var annualCard: some View {
        let used = store.leaveHoursUsed(.annual, year: year) / 8
        let total = store.settings.annualLeaveDays
        let left = total - used
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("特休剩餘").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(fmt(left)).font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(left < 0 ? .red : Theme.accent)
                Text("/ \(fmt(total)) 天").font(.footnote).foregroundStyle(.secondary)
            }
            ProgressView(value: min(1, max(0, used / max(total, 0.01))))
                .tint(left < 0 ? .red : Theme.accent)
            Stepper(value: $store.settings.annualLeaveDays, in: 0...30, step: 0.5) {
                Text("今年特休共 \(fmt(total)) 天").font(.footnote)
            }
        }
        .padding(.vertical, 4)
    }

    private func row(_ leave: Leave) -> some View {
        HStack {
            Text(leave.type.rawValue)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.accent.opacity(0.12), in: Capsule())
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fmt.md(leave.date))（\(Fmt.weekday(leave.date))）")
                if !leave.note.isEmpty {
                    Text(leave.note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(leave.hours >= 8 ? "\(fmt(leave.hours / 8)) 天" : "\(fmt(leave.hours)) 小時")
                .monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func days(_ hours: Double) -> String { fmt(hours / 8) }
    private func fmt(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }
}

struct LeaveEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var leave: Leave
    let isNew: Bool

    var body: some View {
        NavigationStack {
            Form {
                Picker("假別", selection: $leave.type) {
                    ForEach(LeaveType.allCases) { Text($0.rawValue).tag($0) }
                }
                DatePicker("日期", selection: $leave.date, displayedComponents: .date)
                Stepper(value: $leave.hours, in: 0.5...8, step: 0.5) {
                    LabeledContent("時數", value: leave.hours >= 8 ? "整天（8 小時）" : "\(leave.hours.formatted()) 小時")
                }
                TextField("備註（選填）", text: $leave.note)
                if !isNew {
                    Button("刪除這筆請假", role: .destructive) {
                        store.deleteLeave(leave)
                        dismiss()
                    }
                }
            }
            .navigationTitle(isNew ? "新增請假" : "編輯請假")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        leave.date = Calendar.current.startOfDay(for: leave.date)
                        leave.note = leave.note.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.upsertLeave(leave)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
