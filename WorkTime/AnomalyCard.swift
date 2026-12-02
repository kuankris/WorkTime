import SwiftUI

/// 今日頁上的「需要確認的打卡紀錄」
struct AnomalyCard: View {
    @EnvironmentObject private var store: Store
    let anomalies: [Anomaly]
    @Binding var editor: EditorTarget?
    @State private var fixingOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("需要確認的打卡紀錄", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Theme.amber)
            ForEach(anomalies.prefix(5)) { a in
                HStack(spacing: 8) {
                    Text(a.message).font(.subheadline)
                    Spacer(minLength: 4)
                    Button(actionTitle(a)) { act(a) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                    Button {
                        store.dismissAnomaly(a)
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("沒問題，不用再提醒")
                }
            }
            if anomalies.count > 5 {
                Text("還有 \(anomalies.count - 5) 筆，可以到「紀錄」頁查看。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.amber.opacity(0.10), in: RoundedRectangle(cornerRadius: 20))
        .sheet(isPresented: $fixingOpen) { ForgotClockOutSheet() }
    }

    private func actionTitle(_ a: Anomaly) -> String {
        switch a.kind {
        case .forgotClockOut: return "補下班"
        case .missing: return "補登"
        case .tooLong, .tooShort: return "修正"
        }
    }

    private func act(_ a: Anomaly) {
        switch a.kind {
        case .forgotClockOut: fixingOpen = true
        case .missing: editor = .new
        case .tooLong(let s), .tooShort(let s): editor = .edit(s)
        }
    }
}

/// 忘記打下班卡時，補上實際下班時間
struct ForgotClockOutSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var end = Date()
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let a = store.active {
                    LabeledContent("上班", value: "\(Fmt.md(a.start)) \(Fmt.hm(a.start))")
                    DatePicker("實際下班", selection: $end, in: a.start...Date(), displayedComponents: [.date, .hourAndMinute])
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("補下班打卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") {
                        guard let a = store.active, end > a.start else { error = "下班時間要晚於上班時間"; return }
                        store.clockOut(at: end, celebrate: false)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let a = store.active {
                    // 預設帶入當天標準下班時間
                    let guess = a.start.addingTimeInterval(store.settings.targetSeconds + 3600)
                    end = min(guess, Date())
                }
            }
        }
        .presentationDetents([.medium])
    }
}
