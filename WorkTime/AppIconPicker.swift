import SwiftUI
import UIKit

/// 可切換的 App 圖示；name 為 nil 代表預設圖示
struct AppIconOption: Identifiable, Hashable {
    let id: String
    let label: String
    let iconName: String?
    var preview: String { "IconPreview-\(id)" }

    static let all: [AppIconOption] = [
        .init(id: "Default", label: "經典藍", iconName: nil),
        .init(id: "Dark", label: "暗夜", iconName: "AppIcon-Dark"),
        .init(id: "Green", label: "薄荷綠", iconName: "AppIcon-Green"),
        .init(id: "Sunset", label: "夕陽", iconName: "AppIcon-Sunset"),
        .init(id: "Purple", label: "紫羅蘭", iconName: "AppIcon-Purple"),
        .init(id: "Light", label: "純白", iconName: "AppIcon-Light"),
    ]
}

struct AppIconSection: View {
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var error: String?

    var body: some View {
        Section("App 圖示") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(AppIconOption.all) { opt in
                    Button { select(opt) } label: {
                        VStack(spacing: 6) {
                            Image(opt.preview)
                                .resizable()
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(current == opt.iconName ? Theme.accent : .clear, lineWidth: 3)
                                }
                            Text(opt.label)
                                .font(.caption)
                                .foregroundStyle(current == opt.iconName ? Theme.accent : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(opt.label)圖示")
                    .accessibilityAddTraits(current == opt.iconName ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
        .alert("無法更換圖示", isPresented: .constant(error != nil)) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func select(_ opt: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons, current != opt.iconName else { return }
        UIApplication.shared.setAlternateIconName(opt.iconName) { err in
            Task { @MainActor in
                if let err { error = err.localizedDescription } else { current = opt.iconName }
            }
        }
    }
}
