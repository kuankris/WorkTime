import SwiftUI

/// 補登、編輯紀錄，或修改上班中的開始時間
struct ShiftEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let target: EditorTarget

    @State private var start = Date()
    @State private var end = Date()
    @State private var breakMinutes = 60
    @State private var note = ""
    @State private var breakTouched = false
    @State private var errorText: String?
    @State private var confirmDelete = false
    @State private var didSetup = false
    @State private var dayKind: DayKind = .workday

    private var isActive: Bool {
        if case .active = target { return true }
        return false
    }

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var title: String {
        switch target {
        case .new: return "補登打卡"
        case .edit: return "編輯紀錄"
        case .active: return "修改上班時間"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isActive {
                    DatePicker("上班時間", selection: $start, in: ...Date(),
                               displayedComponents: [.date, .hourAndMinute])
                } else {
                    Section {
                        DatePicker("上班", selection: $start, displayedComponents: [.date, .hourAndMinute])
                        DatePicker("下班", selection: $end, displayedComponents: [.date, .hourAndMinute])
                        Stepper(value: Binding(get: { breakMinutes },
                                               set: { breakMinutes = $0; breakTouched = true }),
                                in: 0...600, step: 5) {
                            LabeledContent("休息", value: "\(breakMinutes) 分鐘")
                        }
                        LabeledContent("工時", value: "\(max(0, end.timeIntervalSince(start) - Double(breakMinutes) * 60).hoursText) 小時")
                    } footer: {
                        Text("休息時間會依午休設定自動帶入，也可以自己調整。")
                    }
                    Section {
                        Picker("這天是", selection: $dayKind) {
                            ForEach(DayKind.allCases) { Text($0.label).tag($0) }
                        }
                    } footer: {
                        Text("國定假日、例假日、休息日出勤，整天都算加班，加班費倍率不同。農曆節日與補假請自己選。")
                    }
                    Section {
                        TextField("備註（選填）", text: $note)
                    }
                    if isEditing {
                        Section {
                            Button("刪除這筆紀錄", role: .destructive) { confirmDelete = true }
                        }
                    }
                }
                if let errorText {
                    Text(errorText).foregroundStyle(.red)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }.fontWeight(.semibold)
                }
            }
            .onAppear(perform: setup)
            .onChange(of: start) { autoBreak(); dayKind = store.dayKind(start) }
            .onChange(of: end) { autoBreak() }
            .confirmationDialog("確定要刪除這筆紀錄？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    if case .edit(let s) = target { store.delete(s) }
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true
        switch target {
        case .new:
            let day = Calendar.current.startOfDay(for: .now)
            start = day.addingTimeInterval(9 * 3600)
            end = day.addingTimeInterval(18 * 3600)
            breakMinutes = Int((WorkCalc.lunchOverlap(from: start, to: end, settings: store.settings) / 60).rounded())
        case .edit(let s):
            breakTouched = true
            start = s.start
            end = s.end
            breakMinutes = s.breakMinutes
            note = s.note
        case .active:
            start = store.active?.start ?? .now
        }
        dayKind = store.dayKind(start)
    }

    private func autoBreak() {
        guard !breakTouched, !isActive, end > start else { return }
        breakMinutes = Int((WorkCalc.lunchOverlap(from: start, to: end, settings: store.settings) / 60).rounded())
    }

    private func save() {
        if isActive {
            guard start <= Date() else { errorText = "上班時間不能晚於現在"; return }
            store.updateActiveStart(start)
            dismiss()
            return
        }
        let span = end.timeIntervalSince(start)
        guard span > 0 else { errorText = "下班時間要晚於上班時間"; return }
        guard span < 24 * 3600 else { errorText = "一筆紀錄不能超過 24 小時"; return }
        guard end <= Date().addingTimeInterval(60) else { errorText = "不能登記未來的時間"; return }
        guard span > Double(breakMinutes) * 60 else { errorText = "休息時間比上班時間還長"; return }

        var shift: Shift
        if case .edit(let old) = target {
            shift = old
        } else {
            shift = Shift(start: start, end: end, breakMinutes: breakMinutes)
        }
        shift.start = start
        shift.end = end
        shift.breakMinutes = breakMinutes
        shift.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        store.setDayKind(dayKind, for: start)
        store.upsert(shift)
        dismiss()
    }
}
