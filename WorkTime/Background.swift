import SwiftUI
import PhotosUI

/// 自訂背景圖片：存在 Documents/background.jpg，暗化程度存在 UserDefaults
@MainActor
final class BackgroundStore: ObservableObject {
    static let shared = BackgroundStore()

    @Published private(set) var image: UIImage?
    @AppStorage("bg.dim") var dim: Double = 0.35 { willSet { objectWillChange.send() } }
    @AppStorage("bg.blur") var blur: Double = 0 { willSet { objectWillChange.send() } }
    /// 卡片不透明度：0 = 全透明、1 = 原本實心底色
    @AppStorage("bg.cardOpacity") var cardOpacity: Double = 0.6 { willSet { objectWillChange.send() } }
    /// 顯示方式：滿版或頁首橫幅
    @AppStorage("bg.mode") var mode: Mode = .full { willSet { objectWillChange.send() } }

    enum Mode: String, CaseIterable, Identifiable {
        case full, banner
        var id: String { rawValue }
        var label: String { self == .full ? "滿版" : "頁首橫幅" }
    }

    /// 只有滿版背景時卡片才需要透明
    var effectiveCardOpacity: Double { image != nil && mode == .full ? cardOpacity : 1 }

    private var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("background.jpg")
    }

    private init() {
        if let data = try? Data(contentsOf: url) { image = UIImage(data: data) }
    }

    func set(_ data: Data) {
        guard let img = UIImage(data: data) else { return }
        // 縮到最長邊 2000px，避免佔記憶體
        let maxSide: CGFloat = 2000
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        try? resized.jpegData(compressionQuality: 0.85)?.write(to: url, options: .atomic)
        image = resized
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
        image = nil
    }
}

/// 放在畫面最底層的背景
struct AppBackground: View {
    @ObservedObject private var bg = BackgroundStore.shared

    var body: some View {
        if let img = bg.image, bg.mode == .full {
            GeometryReader { geo in
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .blur(radius: bg.blur)
                    .overlay(Color.black.opacity(bg.dim))
            }
            .ignoresSafeArea()
        } else if let img = bg.image {
            // 頁首橫幅：上方約 1/3 顯示圖片，往下漸層淡出到原本底色
            GeometryReader { geo in
                let h = geo.size.height * 0.38 + geo.safeAreaInsets.top
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground)
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: h)
                        .clipped()
                        .blur(radius: bg.blur)
                        .overlay(Color.black.opacity(bg.dim))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                     .init(color: .black, location: 0.6),
                                                     .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                }
                .ignoresSafeArea()
            }
        } else {
            Color(.systemGroupedBackground).ignoresSafeArea()
        }
    }
}

/// 設定頁的「背景圖片」區塊
struct BackgroundSection: View {
    @ObservedObject private var bg = BackgroundStore.shared
    @State private var item: PhotosPickerItem?

    var body: some View {
        Section("背景圖片") {
            if let img = bg.image {
                Image(uiImage: img)
                    .resizable().scaledToFill()
                    .frame(height: 140).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(Color.black.opacity(bg.dim).clipShape(RoundedRectangle(cornerRadius: 10)))
            }
            PhotosPicker(selection: $item, matching: .images) {
                Label(bg.image == nil ? "選擇圖片" : "更換圖片", systemImage: "photo")
            }
            if bg.image != nil {
                Picker("顯示方式", selection: $bg.mode) {
                    ForEach(BackgroundStore.Mode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if bg.mode == .full {
                    VStack(alignment: .leading) {
                        Text("卡片不透明度 \(Int(bg.cardOpacity * 100))%")
                        Slider(value: $bg.cardOpacity, in: 0...1)
                    }
                }
                VStack(alignment: .leading) {
                    Text("暗化 \(Int(bg.dim * 100))%")
                    Slider(value: $bg.dim, in: 0...0.8)
                }
                VStack(alignment: .leading) {
                    Text("模糊 \(Int(bg.blur))")
                    Slider(value: $bg.blur, in: 0...30)
                }
                Button("移除背景圖片", role: .destructive) { bg.clear() }
            }
        }
        .onChange(of: item) {
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { bg.set(data) }
                self.item = nil
            }
        }
    }
}

/// 卡片底：毛玻璃 + 依設定不透明度疊上原本的卡片色
struct CardBackground: ViewModifier {
    @ObservedObject private var bg = BackgroundStore.shared
    let radius: CGFloat
    let tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content.background {
            ZStack {
                if bg.effectiveCardOpacity < 1 { shape.fill(.ultraThinMaterial) }
                shape.fill(Color(.secondarySystemGroupedBackground).opacity(bg.effectiveCardOpacity))
                if let tint { shape.fill(tint) }
            }
        }
    }
}

extension View {
    func cardBackground(_ radius: CGFloat, tint: Color? = nil) -> some View {
        modifier(CardBackground(radius: radius, tint: tint))
    }
}

/// List / Form 每一列的底色，跟卡片一樣依不透明度設定
struct RowBackground: View {
    @ObservedObject private var bg = BackgroundStore.shared
    var body: some View {
        ZStack {
            if bg.effectiveCardOpacity < 1 { Rectangle().fill(.ultraThinMaterial) }
            Color(.secondarySystemGroupedBackground).opacity(bg.effectiveCardOpacity)
        }
    }
}
