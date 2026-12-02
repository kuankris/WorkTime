import SwiftUI
import MapKit
import CoreLocation
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var location = LocationService.shared
    @State private var confirmClear = false
    @State private var editingPlace: Workplace?
    @State private var importing = false
    @State private var pendingRestore: Data?
    @State private var restoreSummary = ""
    @State private var backupError: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    rulesSection
                    salarySection
                    overtimeCycleSection
                    autoClockSection
                    reminderSection
                    RainSection()
                    BackgroundSection()
                    AppIconSection()
                    dataSection
                }
                .listRowBackground(RowBackground())
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("設定")
            .onChange(of: store.settings.autoClockEnabled) {
                if store.settings.autoClockEnabled && location.authorization != .authorizedAlways {
                    location.requestAlways()
                }
                location.syncMonitoring()
            }
            .onChange(of: store.settings.workplaces) { location.syncMonitoring() }
            .sheet(item: $editingPlace) { place in
                WorkplaceEditor(place: place,
                                isNew: !store.settings.workplaces.contains { $0.id == place.id })
            }
            .confirmationDialog("確定清除全部紀錄？此動作無法復原。", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除全部紀錄", role: .destructive) { store.deleteAll() }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                readBackup(result)
            }
            .alert("用備份取代目前的資料？",
                   isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } })) {
                Button("還原", role: .destructive) {
                    if let data = pendingRestore {
                        do { try store.restoreBackup(data) } catch { backupError = "還原失敗：\(error.localizedDescription)" }
                    }
                    pendingRestore = nil
                }
                Button("取消", role: .cancel) { pendingRestore = nil }
            } message: {
                Text(restoreSummary + "\n目前手機上的紀錄、請假和設定會被取代，建議先備份一次。")
            }
            .alert("無法讀取備份", isPresented: Binding(get: { backupError != nil }, set: { if !$0 { backupError = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(backupError ?? "")
            }
        }
    }

    // MARK: 工作規則

    private var rulesSection: some View {
        Section {
            LabeledContent("每日標準工時", value: "\(store.settings.targetHours.formatted()) 小時（固定）")
            Toggle("自動扣除午休", isOn: $store.settings.lunchEnabled)
            if store.settings.lunchEnabled {
                DatePicker("午休開始", selection: minutesBinding(\.lunchStartMinutes), displayedComponents: .hourAndMinute)
                DatePicker("午休結束", selection: minutesBinding(\.lunchEndMinutes), displayedComponents: .hourAndMinute)
            }
            Picker("加班前休息", selection: $store.settings.overtimeBreakMinutes) {
                Text("不休息").tag(0)
                Text("15 分鐘").tag(15)
                Text("30 分鐘").tag(30)
                Text("1 小時").tag(60)
            }
            Picker("最低加班時數", selection: $store.settings.overtimeMinimumMinutes) {
                Text("不限").tag(0)
                Text("30 分鐘").tag(30)
                Text("1 小時").tag(60)
            }
            Picker("加班計算單位", selection: $store.settings.overtimeUnitMinutes) {
                Text("每分鐘").tag(1)
                Text("15 分鐘").tag(15)
                Text("30 分鐘").tag(30)
                Text("1 小時").tag(60)
            }
            Picker("休息日", selection: $store.settings.restWeekday) {
                Text("週六").tag(7)
                Text("週日").tag(1)
                Text("沒有").tag(0)
            }
        } header: {
            Text("工作規則")
        } footer: {
            Text("工時不含午休。標準工時做滿後，先休息再開始算加班；第一段要滿最低加班時數才算，之後未滿一個計算單位不計。休息日出勤整天都算加班。")
        }
    }

    // MARK: 加班費

    private var salarySection: some View {
        Section {
            LabeledContent("每月底薪 (NT$)") {
                TextField("例如 36000", value: $store.settings.monthlySalary, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("加班時薪", value: store.settings.monthlySalary > 0
                           ? "NT$ \(store.settings.hourlyRate.formatted(.number.precision(.fractionLength(0...2))))"
                           : "請先填底薪")
        } header: {
            Text("加班費")
        } footer: {
            Text("依勞動部規定：時薪 = 月薪 ÷ 30 ÷ 8。平日加班前 2 小時 ×1⅓、第 3 小時起 ×1⅔；休息日前 2 小時 ×1⅓、第 3–8 小時 ×1⅔、第 9 小時起 ×2⅔；國定假日、例假日出勤 8 小時內加給一日工資，超過的部分前 2 小時 ×1⅓、之後 ×1⅔。底薪請填「經常性薪資」（含固定津貼），實際以公司薪資單為準。")
        }
    }

    // MARK: 加班週期

    @State private var confirmReset = false

    private var overtimeCycleSection: some View {
        let period = store.overtimePeriod(containing: .now)
        let last = Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        return Section {
            Stepper(value: $store.settings.overtimeCycleDay, in: 1...28) {
                LabeledContent("每月重置日", value: "\(store.settings.overtimeCycleDay) 號")
            }
            LabeledContent("目前這期", value: "\(Fmt.md(period.start)) – \(Fmt.md(last))")
            LabeledContent("這期已加班", value: "\(store.monthOvertime(containing: .now, now: .now).hoursText) 小時")
            Button("立即重置加班", role: .destructive) { confirmReset = true }
                .confirmationDialog("從今天起重新計算加班？", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("重置加班", role: .destructive) { store.resetOvertime() }
                } message: {
                    Text("今天以前的加班不再算進這期，打卡紀錄不會被刪除。到下一個重置日會自動開始新的一期。")
                }
            if let r = store.settings.overtimeResetDate, period.start == Calendar.current.startOfDay(for: r) {
                Button("取消手動重置（\(Fmt.md(r)) 重置的）") { store.undoOvertimeReset() }
            }
        } header: {
            Text("加班週期")
        } footer: {
            Text("每月到重置日會自動歸零，46／69.5／92 小時上限、加班費和統計頁的「月」都依這個週期計算。手動重置只影響加班累計，不會刪除紀錄。")
        }
    }

    // MARK: 自動打卡

    private var authorizationText: String {
        switch location.authorization {
        case .authorizedAlways: return "永遠"
        case .authorizedWhenInUse: return "使用 App 期間"
        case .denied: return "不允許"
        case .restricted: return "受限制"
        case .notDetermined: return "尚未設定"
        @unknown default: return "未知"
        }
    }

    private var autoClockSection: some View {
        Section {
            Toggle("抵達 / 離開工作地點自動打卡", isOn: $store.settings.autoClockEnabled)

            ForEach(store.settings.workplaces) { place in
                Button { editingPlace = place } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "building.2.fill")
                            .foregroundStyle(Theme.accent)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).foregroundStyle(.primary)
                            Text(place.address.isEmpty ? "範圍 \(Int(place.radius)) 公尺" : "\(place.address) · \(Int(place.radius)) 公尺")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                let places = offsets.map { store.settings.workplaces[$0] }
                places.forEach { store.deleteWorkplace($0) }
            }

            if store.settings.workplaces.count < WorkSettings.maxWorkplaces {
                Button {
                    editingPlace = newPlace()
                } label: {
                    Label(store.settings.workplaces.isEmpty ? "設定工作地點" : "新增工作地點", systemImage: "plus")
                }
            }

            LabeledContent("定位權限", value: authorizationText)
            if location.authorization != .authorizedAlways {
                if location.authorization == .notDetermined || location.authorization == .authorizedWhenInUse {
                    Button("允許「永遠」使用定位") { location.requestAlways() }
                }
                Button("打開系統設定") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            if !location.lastMessage.isEmpty {
                Text(location.lastMessage).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("自動打卡")
        } footer: {
            Text("可以設定多個地點（最多 20 個），例如總公司和分公司，左滑可刪除。定位權限要選「永遠」，App 關著也會在你進出範圍時自動打卡並發通知。iOS 偵測進出通常會晚幾分鐘。離開後 15 分鐘內回來會接續同一段工時。")
        }
    }

    private func newPlace() -> Workplace {
        // 沒有定位紀錄時先放在台北車站，使用者再搜尋或拖動地圖
        let c = location.lastKnownCoordinate ?? CLLocationCoordinate2D(latitude: 25.0478, longitude: 121.5170)
        let n = store.settings.workplaces.count
        return Workplace(name: n == 0 ? "公司" : "工作地點 \(n + 1)", latitude: c.latitude, longitude: c.longitude)
    }

    // MARK: 提醒

    private var reminderSection: some View {
        Section {
            Toggle("上班時間還沒打卡", isOn: $store.settings.notifyClockIn)
            if store.settings.notifyClockIn {
                DatePicker("上班時間", selection: minutesBinding(\.workStartMinutes), displayedComponents: .hourAndMinute)
            }
            Picker("下班前提醒", selection: $store.settings.notifyBeforeEndMinutes) {
                Text("不提醒").tag(0)
                Text("10 分鐘前").tag(10)
                Text("15 分鐘前").tag(15)
                Text("30 分鐘前").tag(30)
            }
            Toggle("滿標準工時", isOn: $store.settings.notifyEndOfDay)
            Toggle("加班開始、滿第一段、月上限", isOn: $store.settings.notifyOvertime)
            Toggle("之後每多一段加班", isOn: $store.settings.notifyOvertimeSteps)
            Toggle("打卡異常（忘記下班、沒打卡）", isOn: $store.settings.notifyAnomalies)
            Picker("忘記打下班卡", selection: $store.settings.notifyForgotClockOutHours) {
                Text("不提醒").tag(0)
                Text("加班 2 小時後").tag(2)
                Text("加班 3 小時後").tag(3)
                Text("加班 4 小時後").tag(4)
            }
        } header: {
            Text("提醒")
        } footer: {
            Text("上班打卡提醒只在週一到週五。加班提醒依「工作規則」的加班前休息、最低加班時數與計算單位計算；休息中不會提醒。每月加班到 46、69.5、92 小時時也會提醒。")
        }
    }

    // MARK: 資料

    private var dataSection: some View {
        Section {
            ShareLink(item: BackupFile(data: store.backupData()),
                      preview: SharePreview("WorkTime 備份", image: Image(systemName: "externaldrive"))) {
                Label("備份全部資料", systemImage: "icloud.and.arrow.up")
            }
            Button {
                importing = true
            } label: {
                Label("從備份還原", systemImage: "icloud.and.arrow.down")
            }
            ShareLink(item: CSVExport(text: store.csv()),
                      preview: SharePreview("工時紀錄.csv", image: Image(systemName: "tablecells"))) {
                Label("匯出 CSV（可用 Excel 開啟）", systemImage: "square.and.arrow.up")
            }
            Button("清除全部紀錄", role: .destructive) { confirmClear = true }
        } header: {
            Text("資料")
        } footer: {
            Text("紀錄只存在這支手機的 App 裡。「備份全部資料」後選「儲存到檔案 → iCloud 雲碟」，換手機或重裝 App 時再用「從備份還原」。")
        }
    }

    private func readBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let info = try store.previewBackup(data)
            let when = info.date.map { "（\(Fmt.ymd($0)) \(Fmt.hm($0)) 備份）" } ?? ""
            restoreSummary = "備份裡有 \(info.shifts) 筆打卡、\(info.leaves) 筆請假\(when)。"
            pendingRestore = data
        } catch {
            backupError = "這個檔案不是 WorkTime 的備份，或已經損壞。"
        }
    }

    // MARK: 工具

    private func minutesBinding(_ keyPath: WritableKeyPath<WorkSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.startOfDay(for: .now)
                    .addingTimeInterval(Double(store.settings[keyPath: keyPath]) * 60)
            },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                store.settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }
}

/// 匯出用的 CSV 檔（加上 BOM，Excel 打開中文不會亂碼）
/// 備份檔（JSON），可存到「檔案」App 的 iCloud 雲碟
struct BackupFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("WorkTime 備份 \(f.string(from: .now)).json")
            try item.data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

struct CSVExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("工時紀錄.csv")
            try Data(("\u{FEFF}" + item.text).utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
