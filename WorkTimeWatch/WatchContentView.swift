import SwiftUI

private let accent = Color(red: 0.54, green: 0.62, blue: 0.96)
private let amber = Color(red: 0.94, green: 0.64, blue: 0.31)
private let green = Color(red: 0.35, green: 0.80, blue: 0.50)

struct WatchContentView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                ScrollView {
                    VStack(spacing: 10) {
                        if let st = model.state {
                            Ring(state: st, now: ctx.date)
                            ClockButton(state: st)
                            OvertimeRow(state: st)
                        } else {
                            ContentUnavailableView("等待 iPhone",
                                                   systemImage: "iphone.radiowaves.left.and.right",
                                                   description: Text("打開 iPhone 上的 WorkTime 同步一次"))
                        }
                    }
                }
            }
            .navigationTitle("WorkTime")
        }
        .overlay {
            if let st = model.celebrate {
                WatchCelebration(state: st) { model.celebrate = nil }
            }
        }
    }
}

private struct Ring: View {
    let state: WatchState
    let now: Date

    var body: some View {
        let phase = state.phase(at: now)
        let tint: Color = switch phase {
            case .off: .gray
            case .working: accent
            case .canLeave: green
            case .overtime: amber
        }
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: 10)
            Circle().trim(from: 0, to: state.isWorking ? state.progress(at: now) : (state.todayWorked >= state.targetSeconds ? 1 : state.todayWorked / max(state.targetSeconds, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                switch phase {
                case .off:
                    Text(state.lastOut == nil ? "未上班" : "已下班").font(.caption2).foregroundStyle(.secondary)
                    Text(hours(state.todayWorked)).font(.title3.bold().monospacedDigit())
                case .working:
                    Text(state.isOnBreak ? "休息中" : "距離下班").font(.caption2).foregroundStyle(.secondary)
                    if let t = state.targetEnd {
                        Text(timerInterval: now...max(now, t), countsDown: true)
                            .font(.title3.bold().monospacedDigit()).multilineTextAlignment(.center)
                        Text(t, format: .dateTime.hour().minute()).font(.caption2).foregroundStyle(.secondary)
                    }
                case .canLeave:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(green)
                    Text("可以下班了").font(.headline)
                    if let o = state.overtimeStart {
                        Text("再 \(Text(timerInterval: now...max(now, o), countsDown: true)) 算加班")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                case .overtime:
                    Label("加班中", systemImage: "flame.fill").font(.caption2).foregroundStyle(amber)
                    if let o = state.overtimeStart {
                        Text(o, style: .timer).font(.title3.bold().monospacedDigit()).multilineTextAlignment(.center)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 130, height: 130)
    }
}

private struct ClockButton: View {
    @EnvironmentObject var model: WatchModel
    let state: WatchState

    var body: some View {
        VStack(spacing: 6) {
            Button {
                model.toggle()
            } label: {
                if model.pending {
                    ProgressView()
                } else {
                    Label(state.isWorking ? "下班打卡" : "上班打卡",
                          systemImage: state.isWorking ? "figure.walk.departure" : "figure.walk.arrival")
                }
            }
            .tint(state.isWorking ? amber : accent)
            .disabled(model.pending)

            if state.isWorking {
                Button(state.isOnBreak ? "結束休息" : "開始休息",
                       systemImage: state.isOnBreak ? "play.fill" : "cup.and.saucer.fill") {
                    model.toggleBreak()
                }
                .disabled(model.pending)
            }
            if !model.reachable {
                Text("iPhone 未連線，會在連上後打卡").font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

private struct OvertimeRow: View {
    let state: WatchState

    var body: some View {
        let h = state.periodOvertimeHours
        let color: Color = h >= 69.5 ? .red : (h >= 46 ? amber : accent)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("本期加班").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f / 46 h", h)).font(.caption2.monospacedDigit())
            }
            Gauge(value: min(h, 92), in: 0...92) {}
                .gaugeStyle(.accessoryLinearCapacity).tint(color)
            Text("\(state.periodStart.formatted(.dateTime.month(.defaultDigits).day())) – \(state.periodEnd.addingTimeInterval(-1).formatted(.dateTime.month(.defaultDigits).day()))")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

private func hours(_ t: TimeInterval) -> String { String(format: "%.1f h", t / 3600) }

/// 下班時的小慶祝
private struct WatchCelebration: View {
    let state: WatchState
    let onClose: () -> Void
    @State private var ring: CGFloat = 0
    @State private var check = false

    private var reached: Bool { state.todayWorked >= state.targetSeconds }

    var body: some View {
        let tint = reached ? green : amber
        ZStack {
            Color.black.opacity(0.9).ignoresSafeArea()
            VStack(spacing: 8) {
                ZStack {
                    Circle().stroke(tint.opacity(0.2), lineWidth: 8)
                    Circle().trim(from: 0, to: ring).stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: reached ? "checkmark" : "moon.stars.fill")
                        .font(.title.bold()).foregroundStyle(tint)
                        .scaleEffect(check ? 1 : 0.2).opacity(check ? 1 : 0)
                }
                .frame(width: 80, height: 80)
                Text(reached ? "今日工作達成！" : "辛苦了，下班囉").font(.headline)
                Text("共 \(hours(state.todayWorked))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .onTapGesture(perform: onClose)
        .task {
            withAnimation(.easeInOut(duration: 0.9)) { ring = min(state.todayWorked / max(state.targetSeconds, 1), 1) }
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { check = true }
            try? await Task.sleep(for: .seconds(4))
            onClose()
        }
    }
}
