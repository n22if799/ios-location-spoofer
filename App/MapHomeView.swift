import SwiftUI
import NetworkExtension

struct MapHomeView: View {
    @State private var cameraPosition: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 21.4858, longitude: 39.1925),
        span: MKCoordinateSpan(latitudeDelta: 5, longitudeDelta: 5)
    ))
    @State private var mapSelection: MapSelection<MKMapItem>? = nil
    @State private var spoofedDisplayCoord: CLLocationCoordinate2D? = nil
    @State private var realUserCoord: CLLocationCoordinate2D? = nil
    @State private var lastKnownUserCoord: CLLocationCoordinate2D? = nil
    @State private var spoofingState: SpoofingState = .off
    @State private var vpnStatus: String = "Disconnected"
    @State private var vpnConnected = false
    @State private var isSpoofing = false
    @State private var savedLocations: [SavedLocation] = []
    @State private var recentLocations: [SavedLocation] = []
    @State private var showFavoritesSheet = false
    @State private var showSettings = false
    @State private var searchText: String = ""
    @State private var selectedCoordinate: CLLocationCoordinate2D?
    @State private var selectedLocationName: String?
    @State private var showLocationSheet = false
    @State private var showRestartLocationGuide = false
    @State private var showDisableGuide = false
    @State private var showRestartPhoneGuide = false
    @State private var interceptionRetesting = false
    @State private var interceptionTick = 0
    @State private var showVerifySheet = false
    @State private var confirmRetryCancelled = false
    @State private var currentLocationName: String = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
    @EnvironmentObject private var searchCompleter: SearchCompleter
    @StateObject private var locationFetcher = LocationFetcher()

    var body: some View {
        ZStack {
            Map(position: $cameraPosition, selection: $mapSelection) {
                UserAnnotation()
                Marker("Target Location", coordinate: spoofedDisplayCoord ?? CLLocationCoordinate2D(latitude: 24.7136, longitude: 46.6753))
                    .tint(.red)
                ForEach(savedLocations) { location in
                    Annotation(location.name, coordinate: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)) {
                        favoriteRow(saved: location, iconName: "star.fill", iconColor: .yellow)
                    }
                }
                ForEach(recentLocations) { location in
                    Annotation(location.name, coordinate: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)) {
                        favoriteRow(saved: location, iconName: "clock.fill", iconColor: .blue)
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapUserLocationButton()
            }
            .onMapCameraChange { context in
                if let center = context.region.center {
                    // تحديث الإحداثي المختار عند تحريك الخريطة يدويًا (خارج وضع البحث)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text(currentLocationName.isEmpty ? "Location Spoofer" : currentLocationName)
                            .font(.headline)
                        Spacer()
                        Button(action: { showFavoritesSheet = true }) {
                            Image(systemName: "star.fill")
                                .foregroundColor(.yellow)
                        }
                        .padding(.trailing, 12)
                        Button(action: { showSettings = true }) {
                            Image(systemName: "gearshape.fill")
                                .foregroundColor(.primary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .background(.thinMaterial)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    HStack {
                        Spacer()
                        if let userCoord = lastKnownUserCoord {
                            Button(action: {
                                withAnimation {
                                    cameraPosition = .region(MKCoordinateRegion(
                                        center: userCoord,
                                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                                    ))
                                }
                            }) {
                                Image(systemName: "location.fill")
                                    .font(.title3)
                                    .foregroundColor(.blue)
                                    .padding(12)
                                    .background(.regularMaterial)
                                    .clipShape(Circle())
                                    .shadow(radius: 3)
                            }
                        }
                    }
                    .padding(.horizontal, 12)

                    bottomCard
                }
            }
        }
        .sheet(isPresented: $showLocationSheet) {
            locationSheet
                .presentationDetents([.height(420), .large])
        }
        .sheet(isPresented: $showRestartLocationGuide) {
            restartLocationGuide
        }
        .sheet(isPresented: $showVerifySheet) {
            VerificationSheetView {
                showVerifySheet = false
                finishSpoofingSetup()
            }
        }
        .alert("Disable Spoofing", isPresented: $showDisableGuide) {
            Button("Cancel", role: .cancel) { }
            Button("Disable", role: .destructive) {
                disableSpoofing()
            }
        } message: {
            Text("Spoofing will be disabled. After disabling, restart Location Services once for your real location to return.")
        }
        .sheet(isPresented: $showRestartPhoneGuide) {
            disableRestartGuide
        }
        .sheet(isPresented: $showFavoritesSheet) {
            favoritesSheet
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .presentationDetents([.large])
        }
        .onAppear {
            refreshVPNStatus()
            loadSavedLocations()
            loadRecentLocations()
            confirmRetryCancelled = false
            // 启动时单次定位到用户真实位置,移地图镜头过去(失败/拒权保持默认)
            locationFetcher.onLocation = { coord in
                lastKnownUserCoord = coord
                realUserCoord = coord
                withAnimation {
                    cameraPosition = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                    ))
                }
            }
            locationFetcher.requestOneShot()
            // 根据当前数据恢复 spoofingState
            let savedName = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
            if !savedName.isEmpty && vpnConnected {
                spoofingState = .on(name: savedName)
            } else if !savedName.isEmpty && !vpnConnected {
                spoofingState = .off
            } else {
                spoofingState = .off
            }
            // 全局观察者:每次 NE 状态变化都刷 vpnStatus/vpnConnected(一次安装,永不移除,
            // MapHomeView 是 struct View,observer 由 ContentView 统一管理生命周期)。
            NotificationCenter.default.addObserver(
                forName: .NEVPNStatusDidChange,
                object: nil,
                queue: .main
            ) { _ in
                refreshVPNStatus()
            }
        }
        .onDisappear {
            // إلغاء أي إعادة محاولة معلقة فور مغادرة الشاشة
            confirmRetryCancelled = true
        }
    }
    // MARK: - 子视图


    // 底部卡片:搜索栏 + 输入联想 + 状态信息 + 主操作。
    // 顶圆角 + .regularMaterial 背景;由 safeAreaInset 挂载,内容始终完整可见。
    private var bottomCard: some View {
        VStack(spacing: 12) {
            interceptionCard
            searchBar
            if !searchCompleter.results.isEmpty && !searchText.isEmpty {
                suggestionsList
            }
            statusSection
        }
        .padding(.top, 16)
        .padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.1), radius: 8, y: -4)
        }
    }

    // 搜索联想列表(原本在 body,移到 bottomCard 内)
    private var suggestionsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(searchCompleter.results.prefix(5), id: \.self) { completion in
                Button(action: { selectCompletion(completion) }) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(completion.title)
                            .font(.body)
                            .foregroundColor(.primary)
                        if !completion.subtitle.isEmpty {
                            Text(completion.subtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 14)
            }
        }
        .background(Color(UIColor.systemBackground).opacity(0.4))
        .cornerRadius(12)
        .padding(.horizontal, 12)
    }

    // 状态信息(圆点+文案)+ 主操作(.on 关闭定位 / .failed 重试)
    private var statusSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(indicatorColor)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusPrimaryText)
                        .font(.body)
                        .fontWeight(.semibold)
                    if let sub = statusSubText {
                        Text(sub)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
            }

            if case .on = spoofingState {
                Button(action: { showDisableGuide = true }) {
                    Text("Disable")
                        .font(.body)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
            } else if case .failed = spoofingState {
                Button(action: { spoofingState = .off }) {
                    Text("Retry")
                        .font(.body)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
            } else {
                Button(action: { showLocationSheet = true }) {
                    Text(isSpoofing ? "Activating…" : "Set Location")
                        .font(.body)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(isSpoofing ? Color.gray : Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
                .disabled(isSpoofing)
            }
        }
    }

    // MARK: - حالة الاعتراض

    // بطاقة حالة الاعتراض: آخر نتيجة MITM + حالة الثقة، مع إعادة فحص وقفزة لإعدادات الثقة.
    private var interceptionCard: some View {
        let snapshot = InterceptionStatus.current
        return HStack(spacing: 12) {
            Image(systemName: snapshot.state.iconName)
                .font(.title3)
                .foregroundColor(snapshot.state.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.state.title)
                    .font(.footnote)
                    .fontWeight(.semibold)
                Text(snapshot.state.subtitle(rootSummary: snapshot.rootSummary)
                     + (snapshot.relativeTime.isEmpty ? "" : " · \(snapshot.relativeTime)"))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: retestInterception) {
                    Image(systemName: interceptionRetesting ? "hourglass" : "arrow.clockwise")
                        .font(.body)
                        .frame(width: 34, height: 34)
                        .background(Color.blue.opacity(0.12))
                        .foregroundColor(.blue)
                        .clipShape(Circle())
                }
                .disabled(interceptionRetesting)
                Button(action: { InterceptionStatus.openTrustSettings() }) {
                    Image(systemName: "gearshape")
                        .font(.body)
                        .frame(width: 34, height: 34)
                        .background(Color.blue.opacity(0.12))
                        .foregroundColor(.blue)
                        .clipShape(Circle())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(UIColor.systemBackground).opacity(0.5))
        .cornerRadius(12)
        .padding(.horizontal, 12)
    }

    private func retestInterception() {
        guard !interceptionRetesting else { return }
        interceptionRetesting = true
        DiagLog.add("[MITM card] retest requested from map card")
        MitmTest.run { interceptionRetesting = false }
    }

    // MARK: - حالة spoofingState

    private var indicatorColor: Color {
        switch spoofingState {
        case .off: return .gray
        case .pending: return .yellow
        case .on: return .green
        case .failed: return .red
        }
    }

    private var statusPrimaryText: String {
        switch spoofingState {
        case .off: return "Spoofing off"
        case .pending(_, let isClosing): return isClosing ? "Disabling…" : "Activating…"
        case .on(let name): return "Spoofing: \(name)"
        case .failed(let reason): return "Failed: \(reason)"
        }
    }

    private var statusSubText: String? {
        if case .pending = spoofingState { return "Please restart Location Services" }
        return nil
    }
}

#Preview {
    MapHomeView()
        .environmentObject(SearchCompleter())
}
