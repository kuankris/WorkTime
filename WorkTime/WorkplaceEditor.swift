import SwiftUI
import MapKit
import CoreLocation

/// 新增或編輯工作地點：搜尋地址、拖動地圖選點、或用目前位置
struct WorkplaceEditor: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var location = LocationService.shared
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool

    @State private var place: Workplace
    @State private var center: CLLocationCoordinate2D
    @State private var locationError: String?
    @State private var position: MapCameraPosition
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var isSearching = false
    @State private var searchMessage: String?
    @State private var nameEdited = false
    @State private var skipNextGeocode = false
    @State private var geocodeTask: Task<Void, Never>?
    @State private var confirmDelete = false
    @FocusState private var searchFocused: Bool

    struct SearchResult: Identifiable {
        let id = UUID()
        let name: String
        let address: String
        let coordinate: CLLocationCoordinate2D
    }

    init(place: Workplace, isNew: Bool) {
        self.isNew = isNew
        _place = State(initialValue: place)
        _center = State(initialValue: place.coordinate)
        _position = State(initialValue: .region(Self.region(place.coordinate, radius: place.radius)))
    }

    private static func region(_ c: CLLocationCoordinate2D, radius: Double) -> MKCoordinateRegion {
        let span = max(600, radius * 5)
        return MKCoordinateRegion(center: c, latitudinalMeters: span, longitudinalMeters: span)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    map
                    searchPanel.padding(12)
                }
                details
                    .frame(height: isNew ? 260 : 330)
            }
            .navigationTitle(isNew ? "新增工作地點" : "編輯工作地點")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }.fontWeight(.semibold)
                }
            }
            .confirmationDialog("確定刪除「\(place.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("刪除", role: .destructive) {
                    store.deleteWorkplace(place)
                    dismiss()
                }
            }
            .onAppear {
                if place.address.isEmpty { reverseGeocode(center) }
            }
        }
    }

    // MARK: 地圖

    private var map: some View {
        Map(position: $position) {
            MapCircle(center: center, radius: place.radius)
                .foregroundStyle(Theme.accent.opacity(0.18))
                .stroke(Theme.accent, lineWidth: 2)
            UserAnnotation()
        }
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .continuous) { context in
            center = context.region.center
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            reverseGeocode(context.region.center)
        }
        .overlay {
            // 大頭針的尖端對準地圖正中央
            Image(systemName: "mappin")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Theme.accent)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .offset(y: -17)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: 搜尋

    private var searchPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋地址或公司名稱", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit(search)
                if isSearching {
                    ProgressView()
                } else if !query.isEmpty {
                    Button {
                        query = ""
                        results = []
                        searchMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜尋")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)

            if let searchMessage {
                Divider()
                Text(searchMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }

            if !results.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { r in
                            Button { select(r) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).font(.subheadline.weight(.semibold))
                                    if !r.address.isEmpty {
                                        Text(r.address).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        searchMessage = nil
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        Task {
            do {
                let response = try await MKLocalSearch(request: request).start()
                results = response.mapItems.prefix(10).map { item in
                    SearchResult(name: item.name ?? "未命名地點",
                                 address: item.placemark.title ?? "",
                                 coordinate: item.placemark.coordinate)
                }
                if results.isEmpty { searchMessage = "找不到符合的地點，換個關鍵字試試" }
            } catch {
                results = []
                searchMessage = "找不到符合的地點，換個關鍵字試試"
            }
            isSearching = false
        }
    }

    private func select(_ r: SearchResult) {
        skipNextGeocode = true
        center = r.coordinate
        place.address = r.address
        if isNew && !nameEdited { place.name = r.name }
        results = []
        searchMessage = nil
        searchFocused = false
        withAnimation { position = .region(Self.region(r.coordinate, radius: place.radius)) }
    }

    // MARK: 地址

    private func reverseGeocode(_ c: CLLocationCoordinate2D) {
        if skipNextGeocode {
            skipNextGeocode = false
            return
        }
        geocodeTask?.cancel()
        let loc = CLLocation(latitude: c.latitude, longitude: c.longitude)
        geocodeTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            let marks = try? await CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "zh_Hant_TW"))
            if Task.isCancelled { return }
            if let p = marks?.first { place.address = Self.address(from: p) }
        }
    }

    private static func address(from p: CLPlacemark) -> String {
        let parts = [p.subAdministrativeArea, p.administrativeArea, p.locality, p.subLocality,
                     p.thoroughfare, p.subThoroughfare].compactMap { $0 }
        var seen = Set<String>()
        let joined = parts.filter { seen.insert($0).inserted }.joined()
        return joined.isEmpty ? (p.name ?? "") : joined
    }

    // MARK: 下方表單

    private var details: some View {
        Form {
            Section {
                TextField("名稱，例如：總公司",
                          text: Binding(get: { place.name },
                                        set: { place.name = $0; nameEdited = true }))
                LabeledContent("地址") {
                    Text(place.address.isEmpty ? "移動地圖選擇位置" : place.address)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                Stepper(value: $place.radius, in: 100...500, step: 50) {
                    LabeledContent("偵測範圍", value: "\(Int(place.radius)) 公尺")
                }
                Button {
                    useCurrentLocation()
                } label: {
                    HStack {
                        Label("移到我目前的位置", systemImage: "location.fill")
                        if location.isLocating {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(location.isLocating)
                .alert("無法取得位置",
                       isPresented: Binding(get: { locationError != nil },
                                            set: { if !$0 { locationError = nil } })) {
                    Button("好", role: .cancel) {}
                } message: {
                    Text(locationError ?? "")
                }
            } footer: {
                Text("搜尋地址，或拖動地圖讓中間的大頭針對準公司入口。範圍太小容易漏偵測，建議 150 公尺以上。")
            }
            if !isNew {
                Section {
                    Button("刪除這個地點", role: .destructive) { confirmDelete = true }
                }
            }
        }
    }

    private func useCurrentLocation() {
        location.requestCurrentLocation { coordinate in
            guard let coordinate = coordinate ?? location.lastKnownCoordinate else {
                locationError = location.lastMessage.isEmpty ? "無法取得目前位置" : location.lastMessage
                return
            }
            withAnimation { position = .region(Self.region(coordinate, radius: place.radius)) }
        }
    }

    private func save() {
        place.latitude = center.latitude
        place.longitude = center.longitude
        place.name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if place.name.isEmpty { place.name = "工作地點" }
        store.saveWorkplace(place)
        dismiss()
    }
}
