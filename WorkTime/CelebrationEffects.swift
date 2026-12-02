import SwiftUI

/// 下班慶祝的特效種類，每次下班隨機抽一種
enum CelebrationStyle: String, Codable, CaseIterable {
    case confetti, fireworks, balloons, rocket, catParty, goldRain

    var label: String {
        switch self {
        case .confetti: "彩帶"
        case .fireworks: "煙火"
        case .balloons: "氣球"
        case .rocket: "火箭升空"
        case .catParty: "貓咪派對"
        case .goldRain: "黃金雨"
        }
    }

    /// 抽中機率權重：彩帶最常見，貓咪派對和黃金雨是稀有款
    private var weight: Int {
        switch self {
        case .confetti: 30
        case .fireworks, .balloons, .rocket: 20
        case .catParty: 7
        case .goldRain: 3
        }
    }

    var isRare: Bool { self == .catParty || self == .goldRain }

    static func random() -> CelebrationStyle {
        let total = allCases.reduce(0) { $0 + $1.weight }
        var roll = Int.random(in: 0..<total)
        for c in allCases {
            if roll < c.weight { return c }
            roll -= c.weight
        }
        return .confetti
    }
}

struct CelebrationEffect: View {
    let style: CelebrationStyle
    let fire: Bool

    var body: some View {
        switch style {
        case .confetti: ConfettiView(fire: fire)
        case .fireworks: FireworksView(fire: fire)
        case .balloons: FloatUpView(fire: fire, symbols: ["🎈", "🎈", "🎈", "🎉"], count: 18)
        case .rocket: RocketView(fire: fire)
        case .catParty: RainView(fire: fire, symbols: ["🐱", "😸", "😻", "🐾", "🐟"], count: 36)
        case .goldRain: RainView(fire: fire, symbols: ["🪙", "💰", "✨", "💎"], count: 44)
        }
    }
}

// MARK: 煙火：幾個點依序在空中炸開

private struct FireworksView: View {
    let fire: Bool
    @State private var shells: [Shell] = (0..<5).map { i in Shell(index: i) }

    struct Shell {
        let x = CGFloat.random(in: 0.15...0.85)
        let y = CGFloat.random(in: 0.12...0.42)
        let color: Color = [.pink, .orange, .yellow, .mint, .cyan, .purple].randomElement()!
        let delay: Double
        init(index: Int) { delay = Double(index) * 0.45 + .random(in: 0...0.2) }
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(shells.indices, id: \.self) { i in
                Burst(shell: shells[i], fire: fire)
                    .position(x: geo.size.width * shells[i].x, y: geo.size.height * shells[i].y)
            }
        }
    }

    private struct Burst: View {
        let shell: Shell
        let fire: Bool
        @State private var open = false
        @State private var fade = false

        var body: some View {
            ZStack {
                ForEach(0..<16, id: \.self) { k in
                    let a = Double(k) / 16 * 2 * .pi
                    Circle().fill(shell.color)
                        .frame(width: 7, height: 7)
                        .offset(x: open ? cos(a) * 90 : 0, y: open ? sin(a) * 90 + (fade ? 30 : 0) : 0)
                }
            }
            .opacity(fade ? 0 : (open ? 1 : 0))
            .onChange(of: fire) {
                guard fire else { return }
                withAnimation(.easeOut(duration: 0.7).delay(shell.delay)) { open = true }
                withAnimation(.easeIn(duration: 1.0).delay(shell.delay + 0.6)) { fade = true }
            }
        }
    }
}

// MARK: 從下往上飄（氣球）

private struct FloatUpView: View {
    let fire: Bool
    @State private var items: [Item]
    @State private var go = false

    init(fire: Bool, symbols: [String], count: Int) {
        self.fire = fire
        _items = State(initialValue: (0..<count).map { _ in Item(symbols: symbols) })
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(items.indices, id: \.self) { i in
                let seed = items[i]
                Text(seed.symbol)
                    .font(.system(size: seed.size))
                    .position(x: geo.size.width * seed.x + (go ? seed.sway : 0),
                              y: go ? -80 : geo.size.height + 60)
                    .animation(.easeOut(duration: seed.duration).delay(seed.delay), value: go)
            }
        }
        .onChange(of: fire) { if fire { go = true } }
    }
}

// MARK: 從上往下掉（貓咪派對、黃金雨）

private struct RainView: View {
    let fire: Bool
    @State private var items: [Item]
    @State private var go = false

    init(fire: Bool, symbols: [String], count: Int) {
        self.fire = fire
        _items = State(initialValue: (0..<count).map { _ in Item(symbols: symbols) })
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(items.indices, id: \.self) { i in
                let seed = items[i]
                Text(seed.symbol)
                    .font(.system(size: seed.size))
                    .rotationEffect(.degrees(go ? seed.spin : 0))
                    .position(x: geo.size.width * seed.x + (go ? seed.sway : 0),
                              y: go ? geo.size.height + 60 : -60)
                    .animation(.easeIn(duration: seed.duration).delay(seed.delay), value: go)
            }
        }
        .onChange(of: fire) { if fire { go = true } }
    }
}

private struct Item {
    let symbol: String
    let x = CGFloat.random(in: 0.05...0.95)
    let size = CGFloat.random(in: 26...44)
    let sway = CGFloat.random(in: -50...50)
    let spin = Double.random(in: -360...360)
    let duration = Double.random(in: 2.2...3.6)
    let delay = Double.random(in: 0...1.4)
    init(symbols: [String]) { symbol = symbols.randomElement()! }
}

// MARK: 火箭從底部升空，留下尾煙

private struct RocketView: View {
    let fire: Bool
    @State private var go = false
    @State private var jitter = (0..<14).map { _ in CGFloat.random(in: -20...20) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<14, id: \.self) { i in
                    Circle().fill(.gray.opacity(0.25))
                        .frame(width: CGFloat(18 + i * 3), height: CGFloat(18 + i * 3))
                        .position(x: geo.size.width * 0.5 + jitter[i],
                                  y: geo.size.height - CGFloat(i) * geo.size.height / 14)
                        .opacity(go ? 0 : 1)
                        .scaleEffect(go ? 1.6 : 0.2)
                        .animation(.easeOut(duration: 1.2).delay(Double(i) * 0.09), value: go)
                }
                Text("🚀")
                    .font(.system(size: 64))
                    .rotationEffect(.degrees(-45))
                    .position(x: geo.size.width * 0.5, y: go ? -120 : geo.size.height + 80)
                    .animation(.easeIn(duration: 1.6), value: go)
            }
        }
        .onChange(of: fire) { if fire { go = true } }
    }
}
