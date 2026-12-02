import SwiftUI

/// 下班打卡後的慶祝動畫內容
struct CelebrationInfo: Identifiable, Equatable, Codable {
    var id = UUID()
    var worked: TimeInterval      // 今日總工時
    var target: TimeInterval      // 標準工時
    var overtime: TimeInterval    // 今日加班（已依規則計算）
    var start: Date
    var end: Date
    var style: CelebrationStyle?   // 舊資料沒有這欄，當作彩帶

    var reached: Bool { worked >= target }
    var progress: Double { target > 0 ? min(worked / target, 1) : 1 }
}

struct ClockOutCelebration: View {
    let info: CelebrationInfo
    let onClose: () -> Void

    @State private var ring: Double = 0
    @State private var showCheck = false
    @State private var checkTrim: CGFloat = 0
    @State private var showText = false
    @State private var burst = false
    @State private var fireFX = false
    @State private var shownHours: Double = 0

    private var tint: Color { info.reached ? Theme.accent : Theme.amber }
    @AppStorage("pet.name") private var petName = "小時"
    private var style: CelebrationStyle { info.style ?? .confetti }

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()

            CelebrationEffect(style: style, fire: fireFX).allowsHitTesting(false)

            VStack(spacing: 28) {
                ZStack {
                    Circle().stroke(tint.opacity(0.15), lineWidth: 18)
                    Circle()
                        .trim(from: 0, to: ring)
                        .stroke(tint, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: tint.opacity(0.5), radius: burst ? 16 : 0)

                    if showCheck {
                        Circle().fill(tint)
                            .padding(30)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                        CheckShape()
                            .trim(from: 0, to: checkTrim)
                            .stroke(.white, style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
                            .frame(width: 70, height: 54)
                    } else {
                        Text(String(format: "%.1f h", shownHours))
                            .font(.largeTitle.weight(.bold).monospacedDigit())
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: 200, height: 200)
                .scaleEffect(burst ? 1.06 : 1)

                if showText {
                    VStack(spacing: 10) {
                        if style.isRare {
                            Label("稀有慶祝：\(style.label)", systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .leading, endPoint: .trailing), in: Capsule())
                        }
                        Text(info.reached ? "今日工作達成！" : "辛苦了，下班囉")
                            .font(.title.weight(.bold))
                        Text("\(Fmt.hm(info.start)) – \(Fmt.hm(info.end)) · 共 \(info.worked.hoursText) 小時")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if info.overtime > 0 {
                            Label("加班 \(info.overtime.hoursText) 小時", systemImage: "flame.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.amber)
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(Theme.amber.opacity(0.15), in: Capsule())
                        } else if !info.reached {
                            Text("還差 \((info.target - info.worked).hoursText) 小時達標")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text(info.overtime > 0 ? "\(petName) 有點擔心你，明天早點下班喔 😿" : "\(petName) 吃飽了，謝謝你準時下班 😸")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("點一下關閉").font(.caption).foregroundStyle(.tertiary).padding(.top, 8)
                    }
                    .multilineTextAlignment(.center)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
        .sensoryFeedback(.success, trigger: showCheck)
        .task { await play() }
    }

    private func play() async {
        withAnimation(.easeInOut(duration: 1.2)) {
            ring = info.progress
            shownHours = info.worked / 3600
        }
        try? await Task.sleep(for: .seconds(1.2))
        fireFX = true
        if info.reached {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { showCheck = true; burst = true }
            withAnimation(.easeOut(duration: 0.4).delay(0.15)) { checkTrim = 1 }
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { burst = false }
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { showText = true }
        try? await Task.sleep(for: .seconds(5))
        onClose()
    }
}

/// 打勾形狀
private struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// 彩帶
struct ConfettiView: View {
    let fire: Bool
    @State private var pieces = (0..<60).map { _ in Piece() }

    struct Piece {
        let angle = Double.random(in: 0..<(2 * .pi))
        let distance = CGFloat.random(in: 140...380)
        let size = CGFloat.random(in: 6...12)
        let spin = Double.random(in: -540...540)
        let color: Color = [.pink, .orange, .yellow, .green, .blue, .purple, .mint].randomElement()!
        let delay = Double.random(in: 0...0.15)
        let isCircle = Bool.random()
    }

    @State private var go = false
    @State private var fall = false

    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2 - 60)
            ForEach(pieces.indices, id: \.self) { i in
                let p = pieces[i]
                Group {
                    if p.isCircle { Circle().fill(p.color) }
                    else { RoundedRectangle(cornerRadius: 2).fill(p.color).frame(width: p.size, height: p.size * 0.45) }
                }
                .frame(width: p.size, height: p.size)
                .rotationEffect(.degrees(go ? p.spin : 0))
                .position(x: c.x + (go ? cos(p.angle) * p.distance : 0),
                          y: c.y + (go ? sin(p.angle) * p.distance : 0) + (fall ? 260 : 0))
                .opacity(fall ? 0 : (go ? 1 : 0))
                .animation(.easeOut(duration: 0.9).delay(p.delay), value: go)
                .animation(.easeIn(duration: 1.6).delay(0.8 + p.delay), value: fall)
            }
        }
        .onChange(of: fire) { if fire { go = true; fall = true } }
    }
}
