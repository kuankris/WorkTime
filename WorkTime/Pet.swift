import SwiftUI

/// 打卡小寵物：狀態完全由出勤紀錄算出來，不另外存資料
/// - 準時下班（有上班、沒加班）= 餵一次，體力 +
/// - 加班會讓牠變憔悴，加越多扣越多
/// - 連續 7 天都沒打卡，牠會離家出走；再打一次卡就會回來
struct PetState {
    enum Mood { case happy, ok, tired, exhausted, away }

    var health: Int          // 0...100
    var streak: Int          // 連續準時下班天數
    var fedToday: Bool
    var mood: Mood

    var face: String {
        switch mood {
        case .happy: "😸"
        case .ok: "🐱"
        case .tired: "😿"
        case .exhausted: "🙀"
        case .away: "🧳"
        }
    }

    var line: String {
        switch mood {
        case .happy: fedToday ? "吃飽飽，今天也準時下班！" : "精神很好，等你準時下班餵我～"
        case .ok: "還不錯，準時下班就能吃飯飯"
        case .tired: "最近加班有點多，好累喔…"
        case .exhausted: "快撐不住了，今天一定要準時下班 🥺"
        case .away: "好久沒看到你，我出門旅行了…打個卡我就回來"
        }
    }

    var tint: Color {
        switch mood {
        case .happy: .green
        case .ok: Theme.accent
        case .tired: Theme.amber
        case .exhausted: .red
        case .away: .secondary
        }
    }

    @MainActor
    static func compute(store: Store, now: Date) -> PetState {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let days = store.days(at: now)
        let s = store.settings

        // 最近一次打卡距今多久
        let lastActivity = store.active?.start ?? store.shifts.map(\.end).max()
        if let last = lastActivity, now.timeIntervalSince(last) > 7 * 86400 {
            return PetState(health: 0, streak: 0, fedToday: false, mood: .away)
        }
        if lastActivity == nil {
            return PetState(health: 70, streak: 0, fedToday: false, mood: .ok)
        }

        var health = 70
        var streak = 0
        var streakAlive = true
        var fedToday = false
        // 由舊到新走過最近 14 天，今天還在上班就先不算
        for offset in (0...13).reversed() {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today),
                  let d = days[day], d.worked > 0 else { continue }
            if day == today && d.hasLive { continue }
            let ot = WorkCalc.overtime(d.worked, on: day, settings: s)
            if ot <= 0 {
                health += 8
                if day == today { fedToday = true }
            } else if ot > 2 * 3600 {
                health -= 15
            } else {
                health -= 6
            }
            health = min(100, max(0, health))
        }
        // 連續準時天數：從今天往回，只看有上班的日子
        for offset in 0...60 {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today),
                  let d = days[day], d.worked > 0 else { continue }
            if day == today && d.hasLive { continue }
            if streakAlive && WorkCalc.overtime(d.worked, on: day, settings: s) <= 0 { streak += 1 } else { streakAlive = false; break }
        }

        let mood: Mood = health >= 75 ? .happy : health >= 50 ? .ok : health >= 25 ? .tired : .exhausted
        return PetState(health: health, streak: streak, fedToday: fedToday, mood: mood)
    }
}

struct PetCard: View {
    let pet: PetState
    @AppStorage("pet.name") private var name = "小時"
    @State private var hearts: [UUID] = []
    @State private var bounce = false
    @State private var renaming = false
    @State private var draft = ""

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(pet.tint.opacity(0.15))
                Text(pet.face)
                    .font(.system(size: 40))
                    .scaleEffect(bounce ? 1.18 : 1)
                    .rotationEffect(.degrees(pet.mood == .exhausted ? -6 : 0))
                ForEach(hearts, id: \.self) { id in
                    FloatingHeart().id(id)
                }
            }
            .frame(width: 64, height: 64)
            .onTapGesture { pat() }
            .accessibilityLabel("摸摸\(name)")
            .accessibilityAddTraits(.isButton)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button { draft = name; renaming = true } label: {
                        Text(name).font(.headline).foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    if pet.streak >= 2 {
                        Text("🔥 連續準時 \(pet.streak) 天")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.amber.opacity(0.18), in: Capsule())
                    }
                }
                Text(pet.line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if pet.mood != .away {
                    ProgressView(value: Double(pet.health), total: 100)
                        .tint(pet.tint)
                        .accessibilityLabel("體力 \(pet.health)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .cardBackground(20)
        .sensoryFeedback(.impact(weight: .light), trigger: bounce)
        .alert("幫牠取名字", isPresented: $renaming) {
            TextField("名字", text: $draft)
            Button("取消", role: .cancel) {}
            Button("好") { let t = draft.trimmingCharacters(in: .whitespaces); if !t.isEmpty { name = String(t.prefix(10)) } }
        }
    }

    private func pat() {
        guard pet.mood != .away else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.4)) { bounce = true }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.spring) { bounce = false }
        }
        let id = UUID()
        hearts.append(id)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            hearts.removeAll { $0 == id }
        }
    }
}

private struct FloatingHeart: View {
    @State private var up = false
    private let dx = CGFloat.random(in: -18...18)
    var body: some View {
        Text("❤️")
            .font(.system(size: 16))
            .offset(x: up ? dx : 0, y: up ? -50 : -10)
            .opacity(up ? 0 : 1)
            .onAppear { withAnimation(.easeOut(duration: 1.1)) { up = true } }
    }
}
