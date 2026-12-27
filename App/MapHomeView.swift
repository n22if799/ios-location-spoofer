import SwiftUI
import MapKit
import NetworkExtension
import Network

/// 诊断面板用:把 NEVPNStatus 映射成可读字符串(带 rawValue)。
private extension NEVPNStatus {
    var diagDesc: String {
        switch self {
        case .invalid: return "invalid(0)"
        case .disconnected: return "disconnected(1)"
        case .connecting: return "connecting(2)"
        case .connected: return "connected(3)"
        case .reasserting: return "reasserting(4)"
        case .disconnecting: return "disconnecting(5)"
        @unknown default: return "unknown"
        }
    }
}

/// App 启动时单次定位用户真实位置(GCJ-02 在中国大陆,iOS 自动偏移)。
/// 拿到位置就调 onLocation 回调,失败/拒权默默忽略,保持地图默认区域。
private final class LocationFetcher: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocationCoordinate2D) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestOneShot() {
        manager.requestWhenInUseAuthorization()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break  // 等 locationManagerDidChangeAuthorization 触发
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        DispatchQueue.main.async {
            self.onLocation?(loc.coordinate)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 失败默默忽略,保持默认地图区域
    }
}

/// 包装 MKLocalSearchCompleter 做搜索框实时输入联想。
/// completer 回调默认主线程,@Published 更新走 main async 保险。
private final class SearchCompleterHelper: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    private let completer = MKLocalSearchCompleter()
    @Published var results: [MKLocalSearchCompletion] = []

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    func updateQuery(_ fragment: String) {
        if fragment.isEmpty {
            results = []
            return
        }
        completer.queryFragment = fragment
    }

    func clear() {
        results = []
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        DispatchQueue.main.async {
            self.results = completer.results
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.results = []
        }
    }
}

/// Saudi city presets: one tap centers the map, drops the pin, opens the location sheet.
struct CityPreset {
    let name: String
    let latitude: Double
    let longitude: Double
}

private let saudiCityPresets: [CityPreset] = [
    CityPreset(name: "Riyadh", latitude: 24.7136, longitude: 46.6753),
    CityPreset(name: "Jeddah", latitude: 21.4858, longitude: 39.1925),
    CityPreset(name: "Makkah", latitude: 21.3891, longitude: 39.8579),
    CityPreset(name: "Madinah", latitude: 24.5247, longitude: 39.5692),
    CityPreset(name: "Dammam", latitude: 26.4207, longitude: 50.0888),
    CityPreset(name: "Khobar", latitude: 26.2794, longitude: 50.2083),
    CityPreset(name: "Abha", latitude: 18.2465, longitude: 42.5117),
    CityPreset(name: "Tabuk", latitude: 28.3835, longitude: 36.5662),
]

struct MapHomeView: View {
    @State private var mapSelection: MapSelection<MKMapItem>?
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074),
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )
    )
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
    @State private var movementMode: Int = LocationConfiguration.shared.movementMode
    @State private var routeBLat: String = ""
    @State private var routeBLon: String = ""
    @State private var routeSpeed: String = "40"
    @State private var routePositionCoord: CLLocationCoordinate2D? = nil
    @State private var routeTrail: [CLLocationCoordinate2D] = []
    @State private var currentLocationName: String = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
    @State private var vpnConnected: Bool = false
    @State private var vpnStatus: NEVPNStatus = .invalid
    @State private var savedLocations: [SavedLocation] = []
    @State private var recentLocations: [SavedLocation] = []
    @State private var showFavoritesSheet = false
    @State private var showSettings = false
    @State private var showHistory = false
    @StateObject private var reconnectMonitor = NetworkReconnectMonitor()
    @State private var spoofingState: SpoofingState = .off
    @State private var justFavorited: Bool = false
    @State private var lastErrorReason: String = ""
    @State private var isSpoofing: Bool = false
    @State private var manualLat: String = ""
    @State private var manualLon: String = ""
    @State private var manualError: String? = nil
    @StateObject private var locationFetcher = LocationFetcher()
    @StateObject private var searchCompleter = SearchCompleterHelper()
    @State private var spoofedDisplayCoord: CLLocationCoordinate2D? = nil
    @State private var lastKnownUserCoord: CLLocationCoordinate2D? = nil
    @State private var realUserCoord: CLLocationCoordinate2D? = nil

    var body: some View {
        ZStack {
            // 全屏地图
            MapReader { proxy in
                Map(position: $cameraPosition, selection: $mapSelection) {
                    if let coord = selectedCoordinate {
                        Marker("Target Location", coordinate: coord)
                            .tint(.red)
                    }
                    UserAnnotation()
                    if movementMode == 3, let a = spoofedDisplayCoord {
                        Marker("A", coordinate: a)
                            .tint(.orange)
                    }
                    if movementMode == 3, let b = routeBCoord {
                        Marker("B", coordinate: b)
                            .tint(.blue)
                    }
                    if let rp = routePositionCoord {
                        Marker("Route", coordinate: rp)
                            .tint(.purple)
                    }
                    if routeTrail.count > 1 {
                        MapPolyline(coordinates: routeTrail)
                            .stroke(.purple, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .all))
                .mapFeatureSelectionAccessory(.automatic)
                .ignoresSafeArea()
                .onTapGesture(coordinateSpace: .global) { tapLocation in
                    // 空白点击才取坐标(POI 内置选中由 selection 绑定处理)
                    if let coordinate = proxy.convert(tapLocation, from: .global) {
                        selectCoordinate(coordinate)
                    }
                }
                .onChange(of: mapSelection) { _, newSelection in
                    handleMapSelection(newSelection)
                }
                // 底部卡片用 safeAreaInset 挂载:任何屏幕尺寸/字体大小下都完整可见,
                // 不会被 home indicator 或屏幕底边裁切(旧写法 VStack+Spacer 在小屏会溢出裁切)。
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
        }
        .sheet(isPresented: $showLocationSheet) {
            locationSheet
                .presentationDetents([.height(460), .large])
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
        .sheet(isPresented: $showHistory) {
            SessionHistoryView()
        }
        .onAppear {
            refreshVPNStatus()
            loadSavedLocations()
            loadRecentLocations()
            confirmRetryCancelled = false
            movementMode = LocationConfiguration.shared.movementMode
            routeBLat = LocationConfiguration.shared.routeBLat == 0 ? "" : String(format: "%.6f", LocationConfiguration.shared.routeBLat)
            routeBLon = LocationConfiguration.shared.routeBLon == 0 ? "" : String(format: "%.6f", LocationConfiguration.shared.routeBLon)
            routeSpeed = String(format: "%.0f", LocationConfiguration.shared.routeSpeedKmh)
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
                // سجل الجلسات: التزييف ما زال نشطًا بعد إعادة فتح التطبيق —
                // إذا فُقدت الجلسة المفتوحة بين التشغيلات افتُرحت جلسة استئناف
                if let coord = LocationConfiguration.shared.currentCoordinates {
                    SpoofSessionLog.shared.resumeIfNeeded(name: savedName, latitude: coord.latitude, longitude: coord.longitude)
                }
                // Geo-fence: مزامنة حالة المراقبة مع حالة التزييف عند فتح التطبيق
                GeoFenceMonitor.shared.syncWithSpoofingState()
                // Proxy health: مزامنة حالة المراقبة عند فتح التطبيق
                ProxyHealthMonitor.shared.syncWithSpoofingState()
                // Widget command: أمر بدء/إيقاف من الويدجت يُنفذ عند الفتح
                handleWidgetCommand()
                // Auto-reconnect: راقب تغيّر الشبكة بينما التزييف نشط والمفتاح مفعل
                if NetworkReconnectMonitor.isAutoReconnectEnabled, case .on = spoofingState {
                    reconnectMonitor.onChange = handleNetworkChange
                    reconnectMonitor.start()
                }
                // Auto-reconnect: راقب تغيّر الشبكة بينما التزييف نشط والمفتاح مفعل
                if NetworkReconnectMonitor.isAutoReconnectEnabled, case .on = spoofingState {
                    reconnectMonitor.onChange = handleNetworkChange
                    reconnectMonitor.start()
                }
            } else if !savedName.isEmpty && !vpnConnected {
                spoofingState = .off
            } else {
                spoofingState = .off
            }
            NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) { _ in
                refreshVPNStatus()
            }
        }
        .onDisappear {
            // إلغاء أي إعادة محاولة معلقة فور مغادرة الشاشة
            confirmRetryCancelled = true
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            pollRoutePosition()
        }
    }
    // MARK: - 子视图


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

    // Saudi city presets: one tap centers the map, drops the pin, opens the location sheet
    private var cityPresetsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(saudiCityPresets, id: \.name) { city in
                    Button(action: { applyCityPreset(city) }) {
                        VStack(spacing: 2) {
                            Image(systemName: "building.2")
                                .font(.caption)
                            Text(city.name)
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.blue.opacity(0.10))
                        .foregroundColor(.blue)
                        .cornerRadius(10)
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func applyCityPreset(_ city: CityPreset) {
        applySelectedLocation(
            name: city.name,
            coordinate: CLLocationCoordinate2D(latitude: city.latitude, longitude: city.longitude)
        )
    }

    // 底部卡片:搜索栏 + 输入联想 + 状态信息 + 主操作。
    // 顶圆角 + .regularMaterial 背景;由 safeAreaInset 挂载,内容始终完整可见。
    private var bottomCard: some View {
        VStack(spacing: 12) {
            interceptionCard
            cityPresetsRow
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
            }
        }
        .padding(.horizontal, 16)
    }

    // 状态文案(MapHomeView 内重写,不动 SpoofingState.swift)
    private var statusPrimaryText: String {
        switch spoofingState {
        case .off: return "Select a location to start spoofing"
        case .pending(_, let isClosing): return isClosing ? "Disabling…" : "Activating…"
        case .on(let name): return "Active: \(name)"
        case .failed(let reason): return "Failed: \(reason)"
        }
    }

    private var statusSubText: String? {
        if case .pending = spoofingState { return "Please restart Location Services" }
        return nil
    }
    private var indicatorColor: Color {
        switch spoofingState {
        case .off:      return .gray
        case .pending:  return .yellow
        case .on:       return .blue
        case .failed:   return .red
        }
    }


    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search a place or tap the map", text: $searchText)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit { performSearch() }
                    .onChange(of: searchText) { _, new in searchCompleter.updateQuery(new) }
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.regularMaterial)
            .cornerRadius(12)

            Button(action: { showFavoritesSheet = true }) {
                Image(systemName: "star.fill")
                    .font(.title3)
                    .foregroundColor(.yellow)
                    .padding(12)
                    .background(.regularMaterial)
                    .clipShape(Circle())
            }
            Button(action: { showHistory = true }) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundColor(.purple)
                    .padding(12)
                    .background(.regularMaterial)
                    .clipShape(Circle())
            }
            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundColor(.primary)
                    .padding(12)
                    .background(.regularMaterial)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var locationSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "mappin.circle.fill")
                    .foregroundColor(.red)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedLocationName ?? "Unknown location")
                        .font(.headline)
                    if let coord = selectedCoordinate {
                        Text(String(format: "%.4f, %.4f", coord.latitude, coord.longitude))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
            }

            // Movement simulation: applied at Set Location / VPN reconnect
            VStack(alignment: .leading, spacing: 6) {
                Text("Movement")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Picker("Movement", selection: $movementMode) {
                    Text("Frozen").tag(0)
                    Text("Drift").tag(1)
                    Text("Walk").tag(2)
                    Text("Route").tag(3)
                }
                .pickerStyle(.segmented)
                .onChange(of: movementMode) { _, newValue in
                    LocationConfiguration.shared.movementMode = newValue
                    DiagLog.add("[Movement] mode → \(newValue) — applied on next Set Location or VPN reconnect")
                }
                Text("Applied when you tap Set Location or reconnect the VPN.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            // Route playback fields (A → B): A = the location above, B + speed entered here
            if movementMode == 3 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Route playback (A → B)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("A = the location above. Enter point B and the speed:")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    HStack(spacing: 8) {
                        TextField("B latitude", text: $routeBLat)
                            .keyboardType(.numbersAndPunctuation)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("B longitude", text: $routeBLon)
                            .keyboardType(.numbersAndPunctuation)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    HStack(spacing: 8) {
                        TextField("Speed km/h", text: $routeSpeed)
                            .keyboardType(.numbersAndPunctuation)
                            .textFieldStyle(.roundedBorder)
                        if routeBCoord == nil || routeSpeedMpsValue == nil {
                            Text("Invalid B or speed")
                                .font(.caption)
                                .foregroundColor(.red)
                        } else {
                            Text("Route ready ✓")
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    }
                    Text("The spoofed position moves A → B → A at the set speed. On the map: A orange, B blue, live position purple with a trail.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            // 手动输入坐标:README 承诺的功能 — 可精准定位到具体建筑/门口,
            // 而不是地图上的兴趣点中心。
            VStack(alignment: .leading, spacing: 6) {
                Text("Or enter exact coordinates")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 8) {
                    TextField("Latitude (-90…90)", text: $manualLat)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Longitude (-180…180)", text: $manualLon)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(action: { useManualCoordinates() }) {
                        Text("Use")
                            .fontWeight(.semibold)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.blue.opacity(0.12))
                            .foregroundColor(.blue)
                            .cornerRadius(8)
                    }
                }
                if let err = manualError {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }

            HStack(spacing: 12) {
                Button(action: { addCurrentSelectionToFavorites() }) {
                    HStack {
                        Image(systemName: justFavorited ? "checkmark.circle.fill" : "star")
                        Text(justFavorited ? "Saved" : "Save")
                            .fontWeight(justFavorited ? .semibold : .regular)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(justFavorited ? Color.green.opacity(0.15) : Color(UIColor.tertiarySystemBackground))
                    .foregroundColor(justFavorited ? Color.green : Color.primary)
                    .cornerRadius(12)
                    .animation(.easeInOut(duration: 0.2), value: justFavorited)
                }
                .disabled(justFavorited)
                Button(action: { setAsLocation() }) {
                    Text(isSpoofing ? "Activating…" : "Set Location")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(isSpoofing ? Color.gray : Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
                .disabled(isSpoofing)
            }
        }
        .padding()
    }

    /// 手动坐标入口:校验范围后走统一的 applySelectedLocation 流程。
    private func useManualCoordinates() {
        let latText = manualLat.replacing(",", with: ".").trimmingCharacters(in: .whitespaces)
        let lonText = manualLon.replacing(",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let lat = Double(latText), let lon = Double(lonText),
              lat >= -90, lat <= 90, lon >= -180, lon <= 180,
              !(lat == 0 && lon == 0) else {
            manualError = "Enter a valid latitude (-90…90) and longitude (-180…180)"
            return
        }
        manualError = nil
        keyboardDismiss()
        applySelectedLocation(
            name: String(format: "Manual %.4f, %.4f", lat, lon),
            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)
        )
    }

    private func keyboardDismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var restartLocationGuide: some View {
        VStack(spacing: 20) {
            Text("Final step")
                .font(.title2).fontWeight(.bold)
            Text("Turn Location Services off and back on")
                .font(.title3)
            Text("On iOS 26 or later, restart the whole device after this — the system caches the old location and toggling alone is not enough.")
                .font(.footnote)
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 12) {
                Text("① Open iPhone Settings").font(.body)
                Text("② Tap Privacy & Security").font(.body)
                Text("③ Tap Location Services").font(.body)
                Text("④ Turn off Location Services").font(.body)
                Text("⑤ Wait 3 seconds").font(.body).foregroundColor(.red)
                Text("⑥ Turn Location Services back on").font(.body)
            }
            .padding()
            Spacer()
            Button("Done") {
                showRestartLocationGuide = false
                // فتح قائمة التحقق: الفحوصات الحية تحتاج VPN متصلًا، لذا الفصل يتم عند الإنهاء
                showVerifySheet = true
                DiagLog.add("[verify] opened after restart guide (VPN still connected)")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(12)
        }
        .padding(24)
    }

    private var disableRestartGuide: some View {
        VStack(spacing: 20) {
            Text("Spoofing disabled")
                .font(.title2).fontWeight(.bold)
            Text("Final step: restart Location Services for your real location to return")
                .font(.title3)
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                Text("Follow these steps:")
                    .font(.body)
                Text("① Open iPhone Settings").font(.body)
                Text("② Tap Privacy & Security").font(.body)
                Text("③ Tap Location Services").font(.body)
                Text("④ Turn off Location Services").font(.body)
                Text("⑤ Wait 3 seconds").font(.body).foregroundColor(.red)
                Text("⑥ Turn Location Services back on").font(.body)
            }
            .padding()
            Spacer()
            Button("Done") {
                showRestartPhoneGuide = false
                spoofingState = .off
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color.green)
            .foregroundColor(.white)
            .cornerRadius(12)
        }
        .padding(24)
    }

    private var favoritesSheet: some View {
        NavigationView {
            List {
                // 最近使用
                if !recentLocations.isEmpty {
                    Section("Recent") {
                        ForEach(recentLocations) { saved in
                            Button(action: { selectFavorite(saved) }) {
                                favoriteRow(saved: saved, iconName: "clock", iconColor: .orange)
                            }
                        }
                    }
                }

                // 我的收藏
                Section("Favorites") {
                    if savedLocations.isEmpty {
                        Text("No saved locations yet")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(savedLocations) { saved in
                            Button(action: { selectFavorite(saved) }) {
                                favoriteRow(saved: saved, iconName: "star.fill", iconColor: .yellow)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    deleteFavorite(saved)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Saved Locations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { showFavoritesSheet = false }
                }
            }
        }
    }

    @ViewBuilder
    private func favoriteRow(saved: SavedLocation, iconName: String, iconColor: Color) -> some View {
        HStack {
            Image(systemName: iconName)
                .foregroundColor(iconColor)
            VStack(alignment: .leading) {
                Text(saved.name)
                    .foregroundColor(.primary)
                Text(String(format: "%.4f, %.4f", saved.latitude, saved.longitude))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
    }

    // MARK: - 动作

    private func selectCoordinate(_ coordinate: CLLocationCoordinate2D) {
        selectedCoordinate = coordinate
        selectedLocationName = nil
        showLocationSheet = true

        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(location) { placemarks, _ in
            if let placemark = placemarks?.first {
                let name = [placemark.name, placemark.locality, placemark.country]
                    .compactMap { $0 }
                    .joined(separator: ", ")
                DispatchQueue.main.async {
                    self.selectedLocationName = name.isEmpty ? "Unknown location" : name
                }
            }
        }
    }

    private func handleMapSelection(_ selection: MapSelection<MKMapItem>?) {
        guard let selection else { return }

        // 自定义 Marker 走 .value;POI 走 .feature
        if let mapItem = selection.value {
            applyMapItem(mapItem)
            return
        }
        guard let feature = selection.feature else { return }

        // POI:用 MKMapItemRequest 异步换成 MKMapItem,取 name + coordinate
        Task { @MainActor in
            do {
                let mapItem = try await MKMapItemRequest(feature: feature).mapItem
                applyMapItem(mapItem)
            } catch {
                // 兜底:直接用 feature 自带字段
                applySelectedLocation(
                    name: feature.title ?? "Unknown place",
                    coordinate: feature.coordinate
                )
            }
        }
    }

    private func applyMapItem(_ mapItem: MKMapItem) {
        applySelectedLocation(
            name: mapItem.name ?? "Unknown place",
            coordinate: mapItem.placemark.coordinate
        )
    }

    private func applySelectedLocation(name: String, coordinate: CLLocationCoordinate2D) {
        selectedCoordinate = coordinate
        selectedLocationName = name
        showLocationSheet = true
        withAnimation {
            cameraPosition = .region(MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            ))
        }
    }

    private func performSearch() {
        guard !searchText.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText
        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            if let item = response?.mapItems.first {
                let coord = item.placemark.coordinate
                DispatchQueue.main.async {
                    self.cameraPosition = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                    ))
                    self.selectedCoordinate = coord
                    self.selectedLocationName = item.name
                    self.showLocationSheet = true
                }
            }
        }
    }

    /// 用户从联想列表选中某条 → 用 MKLocalSearch 解析成 MKMapItem → 移镜头 + 弹位置抽屉。
    /// 选中后清空 searchText 与 completer.results,自然收起联想列表与键盘。
    private func selectCompletion(_ completion: MKLocalSearchCompletion) {
        let request = MKLocalSearch.Request(completion: completion)
        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            guard let item = response?.mapItems.first else { return }
            DispatchQueue.main.async {
                let coord = item.placemark.coordinate
                withAnimation {
                    self.cameraPosition = .region(MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))
                }
                self.selectedCoordinate = coord
                self.selectedLocationName = item.name ?? completion.title
                self.showLocationSheet = true
                self.searchText = ""
                self.searchCompleter.clear()
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
    }

    private func setAsLocation() {
        guard let coord = selectedCoordinate else { return }
        let name = selectedLocationName ?? "Unknown location"
        spoofedDisplayCoord = coord  // GCJ-02 显示坐标,用户点"我已完成"后地图移到这里
        DiagLog.add("Set Location entry: coord=(\(coord.latitude), \(coord.longitude)) name=\(name) vpnConnected=\(vpnConnected) → \(vpnConnected ? "hot-restart" : "cold-start") branch")

        // 进入 pending 状态(尚未生效)
        spoofingState = .pending(name: name, isClosing: false)
        isSpoofing = true

        // GCJ-02 转 WGS-84
        let converted = CoordinateConverter.gcj02ToWgs84(lat: coord.latitude, lng: coord.longitude)
        // 真实性抖动:±0.00018°(约 ±20 米)— 从不落在地标正中心,
        // DNS/WiFi 采样与建筑门口的偏差才像真实手机。App 与 Go 读同一份坐标,确认流程不受影响。
        let jitterLat = converted.latitude + Double.random(in: -0.00018...0.00018)
        let jitterLon = converted.longitude + Double.random(in: -0.00018...0.00018)
        LocationConfiguration.shared.setCoordinates(latitude: jitterLat, longitude: jitterLon)
        UserDefaults.standard.set(name, forKey: "currentLocationName")
        currentLocationName = name
        DiagLog.add("Coordinates written (WGS-84 + jitter ±20m) to LocationConfiguration + UserDefaults")

        // 收藏/最近存原始 GCJ-02 坐标(用于显示和地图回显),设为定位时才在 setAsLocation 内转 WGS-84
        addToRecentLocations(name: name, latitude: coord.latitude, longitude: coord.longitude)

        // Route playback: validate and persist B + speed when mode 3
        if movementMode == 3 {
            guard let b = routeBCoord, let mps = routeSpeedMpsValue else {
                spoofingState = .failed(reason: "Route playback needs a valid point B and speed.")
                isSpoofing = false
                showLocationSheet = false
                return
            }
            LocationConfiguration.shared.setRoute(bLat: b.latitude, bLon: b.longitude, speedKmh: mps * 3.6)
            routePositionCoord = nil
            routeTrail = []
            DiagLog.add("[Route] armed: A=(jittered point) B=(\(b.latitude), \(b.longitude)) speed=\(routeSpeed) km/h — takes effect when the tunnel restarts")
        }

        // 检查 VPN 状态,需要时自动连(带最多 3 次整体重试)
        if !vpnConnected {
            connectVPNWithRetry(expectedLat: jitterLat, expectedLon: jitterLon)
        } else {
            // VPN 已连:无感重启 tunnel,让 Network Extension 重读新坐标。
            // 临时观察者驱动 stop→等disconnect→start→等connect 两阶段状态机,8 秒超时。
            showLocationSheet = false
            restartVPNWithRetry(expectedLat: jitterLat, expectedLon: jitterLon)
        }
    }

    private func loadRecentLocations() {
        if let data = UserDefaults.standard.data(forKey: "recentLocations"),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            recentLocations = decoded
        }
    }

    private func saveRecentLocations() {
        if let encoded = try? JSONEncoder().encode(recentLocations) {
            UserDefaults.standard.set(encoded, forKey: "recentLocations")
        }
    }

    private func addToRecentLocations(name: String, latitude: Double, longitude: Double) {
        // 去重:相同 name 移到顶部
        recentLocations.removeAll { $0.name == name }
        let new = SavedLocation(name: name, latitude: latitude, longitude: longitude)
        recentLocations.insert(new, at: 0)
        // 限制最多 5 个
        if recentLocations.count > 5 {
            recentLocations = Array(recentLocations.prefix(5))
        }
        saveRecentLocations()
    }

    /// 主动探测 NE Tunnel 进程内 Go 代理 (127.0.0.1:8888) 的 TCP 就绪状态。
    /// 127.0.0.1 在 NEProxySettings 例外清单里(见 Tunnel/PacketTunnelProvider.swift),
    /// 本次 connect 不会被代理拦截,直达 Tunnel 进程的 Go HTTP server。
    /// 轮询每 0.3 秒,单次 connect 超时 1 秒(防 socket 挂在 preparing/waiting),
    /// 总超时由参数控制;探到 .ready → completion(true),否则到总超时 → completion(false)。
    private func probeGoProxyReady(timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        let started = Date()
        let deadline = started.addingTimeInterval(timeout)
        DiagLog.add("[probe] Probing Go proxy 127.0.0.1:8888 (timeout \(Int(timeout))s)")

        var attemptCount = 0
        func attempt() {
            attemptCount += 1
            let myAttempt = attemptCount
            let conn = NWConnection(host: "127.0.0.1", port: 8888, using: .tcp)
            var settled = false

            let retryOrFail: () -> Void = {
                if Date() < deadline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        attempt()
                    }
                } else {
                    let elapsed = Date().timeIntervalSince(started)
                    DiagLog.add("[probe] Attempt \(myAttempt) timed out, Go readiness probe gave up (\(String(format: "%.2f", elapsed))s)")
                    completion(false)
                }
            }

            conn.stateUpdateHandler = { state in
                guard !settled else { return }
                switch state {
                case .ready:
                    settled = true
                    let elapsed = Date().timeIntervalSince(started)
                    DiagLog.add("[probe] Attempt \(myAttempt) TCP .ready, Go proxy available (\(String(format: "%.2f", elapsed))s)")
                    conn.cancel()
                    completion(true)
                case .failed, .cancelled:
                    settled = true
                    conn.cancel()
                    retryOrFail()
                default:
                    break  // .setup / .waiting / .preparing 等中间态忽略,等 ready/failed/单次超时
                }
            }
            conn.start(queue: .main)

            // 单次 connect 1 秒兜底
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard !settled else { return }
                settled = true
                DiagLog.add("[probe] Attempt \(myAttempt) 1s timeout, retrying")
                conn.cancel()
                retryOrFail()
            }
        }
        attempt()
    }

    /// 通过 NETunnelProviderSession.sendProviderMessage 向 Tunnel 进程查询 Go 代理当前持有的坐标。
    /// Tunnel 协议:发 "getCoords" UTF-8,收 17 字节(1 字节 enabled + 8 字节 lat LE + 8 字节 lon LE)。
    /// 回调在主线程触发;session 不可用或 sendProviderMessage 抛错均回 nil。
    private func queryGoCoordsViaIPC(completion: @escaping ((lat: Double, lon: Double, enabled: Bool)?) -> Void) {
        guard let manager = ContentView.vpnManager,
              let session = manager.connection as? NETunnelProviderSession else {
            DiagLog.add("[IPC] session unavailable (manager nil or connection not NETunnelProviderSession)")
            completion(nil)
            return
        }
        let request = Data("getCoords".utf8)
        do {
            try session.sendProviderMessage(request) { response in
                DispatchQueue.main.async {
                    guard let data = response, data.count == 17 else {
                        completion(nil)
                        return
                    }
                    let enabled = data[0] != 0
                    let lat = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 1, as: Double.self) }
                    let lon = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 9, as: Double.self) }
                    completion((lat: lat, lon: lon, enabled: enabled))
                }
            }
        } catch {
            DiagLog.add("[IPC] sendProviderMessage error:\(error.localizedDescription)")
            completion(nil)
        }
    }

    /// استعلام إحداثيات Go عبر HTTP مباشر على 127.0.0.1:8888/coords — لا يعتمد على IPC إطلاقًا。
    /// 127.0.0.1 مستثنى من قائمة البروكسي في إعدادات النفق، فالطلب يصل لسيرفر Go مباشرة。
    private func queryGoCoordsViaTCP(completion: @escaping ((lat: Double, lon: Double, enabled: Bool)?) -> Void) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8888/coords")!)
        request.timeoutInterval = 2
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let lat = obj["lat"] as? Double,
                      let lon = obj["lon"] as? Double,
                      let enabled = obj["enabled"] as? Bool else {
                    completion(nil)
                    return
                }
                completion((lat: lat, lon: lon, enabled: enabled))
            }
        }.resume()
    }

    /// جلب الموقع الفعلي المتحرك من /coords أثناء تشغيل المسار (كل 10 ثوانٍ) لرسم الدبوس والمسار。
    private func pollRoutePosition() {
        guard movementMode == 3, case .on = spoofingState, vpnConnected else { return }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8888/coords")!)
        request.timeoutInterval = 3
        URLSession.shared.dataTask(with: request) { data, _, error in
            DispatchQueue.main.async {
                guard error == nil, let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      obj["enabled"] as? Bool == true,
                      let elat = obj["elat"] as? Double,
                      let elon = obj["elon"] as? Double else { return }
                let moved = routePositionCoord == nil
                    || abs(routePositionCoord!.latitude - elat) > 1e-9
                    || abs(routePositionCoord!.longitude - elon) > 1e-9
                guard moved else { return }
                routePositionCoord = CLLocationCoordinate2D(latitude: elat, longitude: elon)
                routeTrail.append(routePositionCoord!)
                if routeTrail.count > 30 {
                    routeTrail.removeFirst(routeTrail.count - 30)
                }
            }
        }.resume()
    }

    /// 弹"重启定位服务"教学前,确认 Go 已加载新坐标——根治 App Group UserDefaults 跨进程同步竞态。
    /// 循环查询 Go 当前持有的坐标(TCP 优先,IPC 回退),与 expected(WGS-84)做 epsilon (1e-5) 比对。
    /// 匹配 → completion(true, nil);不匹配或查询失败 → 0.3 秒后重试;到总超时 → completion(false, reason)。
    private func confirmCoordsReady(expectedLat: Double, expectedLon: Double, timeout: TimeInterval, completion: @escaping (Bool, String?) -> Void) {
        let started = Date()
        let deadline = started.addingTimeInterval(timeout)
        DiagLog.add("[confirm] Starting expected=(\(String(format: "%.6f", expectedLat)), \(String(format: "%.6f", expectedLon))) timeout \(Int(timeout))s)")

        var attemptCount = 0
        var lastTCPConnected = false
        var lastTCPEnabled: Bool? = nil

        func checkResult(_ result: (lat: Double, lon: Double, enabled: Bool)?, source: String, myAttempt: Int) {
            if let r = result {
                let dLat = abs(r.lat - expectedLat)
                let dLon = abs(r.lon - expectedLon)
                if dLat < 1e-5 && dLon < 1e-5 {
                    let elapsed = Date().timeIntervalSince(started)
                    DiagLog.add("[confirm] Attempt \(myAttempt) matched via \(source) Go=(\(String(format: "%.6f", r.lat)), \(String(format: "%.6f", r.lon))) enabled=\(r.enabled) (\(String(format: "%.2f", elapsed))s)")
                    completion(true, nil)
                    return
                }
                DiagLog.add("[confirm] Attempt \(myAttempt) mismatch via \(source) Go=(\(String(format: "%.6f", r.lat)), \(String(format: "%.6f", r.lon))) enabled=\(r.enabled) dLat=\(String(format: "%.6f", dLat)) dLon=\(String(format: "%.6f", dLon))")
            } else {
                DiagLog.add("[confirm] Attempt \(myAttempt) \(source) query failed, retry in 0.3s")
            }
            if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { attempt() }
            } else {
                let elapsed = Date().timeIntervalSince(started)
                DiagLog.add("[confirm] Attempt \(myAttempt) timed out, coord confirmation gave up (\(String(format: "%.2f", elapsed))s)")
                let reason: String
                if !lastTCPConnected {
                    reason = "Could not query the Go proxy over TCP. Please retry; if it persists, send the Flow Logs."
                } else if lastTCPEnabled == false {
                    reason = "The tunnel is running WITHOUT coordinates (spoofing disabled) — the tunnel cannot read the shared App Group data. Re-sign and install keeping the App Group entitlement for both the app and the tunnel."
                } else {
                    reason = "Coordinate confirmation timed out. Please retry."
                }
                completion(false, reason)
            }
        }

        func attempt() {
            attemptCount += 1
            let myAttempt = attemptCount
            // 首选 HTTP /coords 直连(不依赖 IPC),IPC 仅作回退。
            queryGoCoordsViaTCP { tcp in
                if let r = tcp {
                    lastTCPConnected = true
                    lastTCPEnabled = r.enabled
                    checkResult((lat: r.lat, lon: r.lon, enabled: r.enabled), source: "TCP", myAttempt: myAttempt)
                } else {
                    queryGoCoordsViaIPC { result in
                        checkResult(result, source: "IPC", myAttempt: myAttempt)
                    }
                }
            }
        }
        attempt()
    }

    /// فحص واحد (TCP probe + تأكيد الإحداثيات) بلا إعادة محاولة — التكرار في الطبقة الخارجية.
    private func probeAndConfirm(expectedLat: Double, expectedLon: Double, completion: @escaping (Bool, String?) -> Void) {
        DiagLog.add("[probe+confirm] starting (TCP probe 10s, confirm 15s)")
        probeGoProxyReady(timeout: 10) { ready in
            guard ready else {
                completion(false, "Go proxy readiness timed out. Please retry.")
                return
            }
            confirmCoordsReady(expectedLat: expectedLat, expectedLon: expectedLon, timeout: 15) { matched, reason in
                completion(matched, reason)
            }
        }
    }

    /// إعادة محاولة إعادة تشغيل النفق بالكامل حتى 3 مرات مع تراجع ثانيتين — NE غير مستقر على الأجهزة الحقيقية.
    /// تُلغى فورًا إذا غادر المستخدم الشاشة (confirmRetryCancelled في onDisappear).
    private func restartVPNWithRetry(expectedLat: Double, expectedLon: Double) {
        var attempt = 1
        func run() {
            guard !confirmRetryCancelled else {
                DiagLog.add("[retry] cancelled (user left the screen)")
                return
            }
            DiagLog.add("[retry] tunnel restart attempt \(attempt)/3")
            restartVPNForNewCoordinates(expectedLat: expectedLat, expectedLon: expectedLon) { ok, reason in
                if ok { return } // نجاح: واجهة النجاح ظهرت داخل الدالة
                if attempt < 3 && !confirmRetryCancelled {
                    attempt += 1
                    DiagLog.add("[retry] restart attempt failed (\(reason ?? "unknown")) — retrying in 2s")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { run() }
                } else {
                    DiagLog.add("[retry] restart attempts exhausted")
                    spoofingState = .failed(reason: reason ?? "Coordinate confirmation timed out. Please retry.")
                    SpoofSessionLog.shared.end(reason: "Failed: \(reason ?? "coordinate confirmation timed out")")
                    GeoFenceMonitor.shared.stop()
                    ProxyHealthMonitor.shared.stop()
                    LiveActivityManager.shared.endActivity()
                    reconnectMonitor.stop()
                    isSpoofing = false
                }
            }
        }
        run()
    }

    /// إعادة محاولة الاتصال البارد بالكامل حتى 3 مرات مع تراجع ثانيتين.
    private func connectVPNWithRetry(expectedLat: Double, expectedLon: Double) {
        var attempt = 1
        func run() {
            guard !confirmRetryCancelled else {
                DiagLog.add("[retry] cancelled (user left the screen)")
                return
            }
            DiagLog.add("[retry] VPN connect attempt \(attempt)/3")
            connectVPNForSpoofing(expectedLat: expectedLat, expectedLon: expectedLon) { success, errorMsg in
                if success {
                    DiagLog.add("[retry] connect success → close sheet, show restart guide in 1s")
                    DispatchQueue.main.async {
                        showLocationSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                            showRestartLocationGuide = true
                            DiagLog.add("[cold-start] Restart Location Services tutorial shown")
                            isSpoofing = false
                        }
                    }
                    return
                }
                if attempt < 3 && !confirmRetryCancelled {
                    attempt += 1
                    DiagLog.add("[retry] connect attempt failed (\(errorMsg ?? "unknown")) — retrying in 2s")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { run() }
                } else {
                    DiagLog.add("[retry] connect attempts exhausted")
                    spoofingState = .failed(reason: errorMsg ?? "unknown error")
                    SpoofSessionLog.shared.end(reason: "Failed: \(errorMsg ?? "VPN start failed")")
                    GeoFenceMonitor.shared.stop()
                    ProxyHealthMonitor.shared.stop()
                    LiveActivityManager.shared.endActivity()
                    reconnectMonitor.stop()
                    isSpoofing = false
                    showLocationSheet = false
                }
            }
        }
        run()
    }

    /// يُستدعى عند إنهاء قائمة التحقق: pending → on ثم فصل الـ VPN (الموقع صار مخزنًا في النظام).
    private func finishSpoofingSetup() {
        let name = UserDefaults.standard.string(forKey: "currentLocationName") ?? ""
        DiagLog.add("[verify] finished: name=\(name), state→on, will stop VPN")
        if !name.isEmpty {
            spoofingState = .on(name: name)
            // سجل الجلسات: التزييف صار نشطًا (الإحداثيات الأساسية في App Group)
            if let coord = LocationConfiguration.shared.currentCoordinates {
                SpoofSessionLog.shared.begin(name: name, latitude: coord.latitude, longitude: coord.longitude)
            }
            // Geo-fence: ابدأ مراقبة الابتعاد بهدوء إذا كان الخيار مفعلًا
            GeoFenceMonitor.shared.startIfSpoofing()
            // Proxy health: راقب صحة البروكسي الشمالي كل 15 دقيقة بينما التزييف نشط
            ProxyHealthMonitor.shared.startIfSpoofing()
            // Widget state: اكتب الحالة إلى App Group كي يستطيع الويدجت قراءتها
            if let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer") {
                shared.set(true, forKey: "widget_spoofing_active")
                shared.set(name, forKey: "widget_spoofing_name")
            }
            // Live Activity: ابدأ عرض الجلسة على الـ Dynamic Island وقفل الشاشة
            LiveActivityManager.shared.startActivity(
                locationName: name,
                proxyStatus: LocationConfiguration.shared.upstreamProxy.isEmpty ? "Direct" : LocationConfiguration.shared.upstreamProxy
            )
            // 镜头移到伪装位置,用户直观看到"已生效"
            if let target = spoofedDisplayCoord {
                lastKnownUserCoord = target  // 让"回到我的位置"按钮跳到伪装坐标
                withAnimation {
                    cameraPosition = .region(MKCoordinateRegion(
                        center: target,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))
                }
            }
        }
        // 定位已进系统缓存焊死,关 VPN 恢复全手机网络;伪装位置由 iOS 缓存维持,不受影响。
        ContentView.vpnManager?.connection.stopVPNTunnel()
    }

    /// 主动触发 VPN 连接(冷启动场景)。事件驱动等 .connected,然后给 Go 代理一段就绪缓冲再回调。
    /// 复用 RestartState 持有 observer/finished;object: nil 全接收 + 身份过滤;30 秒超时。
    /// 关键:NE status == .connected 不代表 Go 代理 127.0.0.1:8888 已 ListenAndServe,
    /// 所以 .connected 后再延迟 2 秒,确保用户重启定位服务时代理已经能接请求。
    private func connectVPNForSpoofing(expectedLat: Double, expectedLon: Double, completion: @escaping (Bool, String?) -> Void) {
        DiagLog.add("[cold-start] Entering connectVPNForSpoofing")
        DiagLog.add("[cold-start] Preparing VPN config (installAndStartVPN: restart→save→reload→bind)")

        ContentView.installAndStartVPN { result in
            switch result {
            case .failure(let error):
                DiagLog.add("[cold-start] Failed: VPN config prep failed \(error.localizedDescription)")
                completion(false, "VPN config prep failed: \(error.localizedDescription)")
            case .success(let manager):
                DiagLog.add("[cold-start] VPN config ready and enabled, preparing startVPNTunnel")

                let state = RestartState()

                let finish: (Bool, String?) -> Void = { ok, errMsg in
                    guard !state.finished else { return }
                    state.finished = true
                    if let observer = state.observer {
                        NotificationCenter.default.removeObserver(observer)
                    }
                    if ok {
                        DiagLog.add("[cold-start] VPN connected, starting Go proxy readiness + coord confirmation")
                        probeAndConfirm(expectedLat: expectedLat, expectedLon: expectedLon) { ok, reason in
                            if ok {
                                DiagLog.add("[cold-start] Coords confirmed, callback completion(true)")
                                completion(true, nil)
                            } else {
                                DiagLog.add("[cold-start] confirmation failed: \(reason ?? "unknown")")
                                completion(false, reason ?? "coord confirmation failed")
                            }
                        }
                    } else {
                        DiagLog.add("[cold-start] finish failed:\(errMsg ?? "VPN start failed")")
                        completion(false, errMsg ?? "VPN start failed")
                    }
                }

                state.observer = NotificationCenter.default.addObserver(
                    forName: .NEVPNStatusDidChange,
                    object: nil,
                    queue: .main
                ) { notification in
                    guard !state.finished else { return }
                    guard let conn = notification.object as? NEVPNConnection,
                          conn === manager.connection else { return }
                    DiagLog.add("[cold-start] Observer received status change: \(manager.connection.status.diagDesc)")
                    switch manager.connection.status {
                    case .connected:
                        finish(true, nil)
                    case .invalid:
                        finish(false, "VPN config invalid, please retry")
                    default:
                        break  // 忽略 .connecting / .disconnecting / .disconnected / .reasserting 中间态
                    }
                }

                // 兜底:进来时已是 .connected(罕见,但不接住会被 30 秒超时拖死)
                if manager.connection.status == .connected {
                    finish(true, nil)
                    return
                }

                do {
                    try manager.connection.startVPNTunnel()
                    DiagLog.add("[cold-start] startVPNTunnel called, waiting for .connected event")
                } catch {
                    finish(false, "VPN start failed: \(error.localizedDescription)")
                    return
                }

                // 30 秒超时(与 restartVPNForNewCoordinates 保持一致)
                DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) {
                    finish(false, "VPN connection timed out, please retry")
                }
            }
        }
    }

    /// 重连状态持有器:用 class 包住 phase/finished/observer,
    /// 避免 var 被多个 closure 捕获时出现"初始化前捕获"的不稳定写法。
    private final class RestartState {
        var phase = 0
        var finished = false
        var observer: NSObjectProtocol?
    }

    /// VPN 已连状态下切换坐标,需要重启 tunnel 让 NE 重读新坐标。
    /// 用临时独立的 NEVPNStatusDidChange 观察者驱动两阶段状态机:
    /// 阶段0:stopVPNTunnel → 等 .disconnected;阶段1:startVPNTunnel → 等 .connected。
    /// 8 秒超时兜底,RestartState.finished token 防止超时与成功回调冲突。
    /// 整个过程藏在 setAsLocation 已设的 pending 幕布后,成功才弹"重启定位服务"教学。
    private func restartVPNForNewCoordinates(expectedLat: Double, expectedLon: Double, completion: ((Bool, String?) -> Void)? = nil) {
        DiagLog.add("[hot-restart] Entering restartVPNForNewCoordinates")
        guard let manager = ContentView.vpnManager else {
            DiagLog.add("[hot-restart] Failed: vpnManager is nil")
            spoofingState = .failed(reason: "VPN config not initialized. Please restart the app.")
            isSpoofing = false
            return
        }

        let state = RestartState()

        let finish: (Bool, String?) -> Void = { ok, errMsg in
            guard !state.finished else { return }
            state.finished = true
            if let observer = state.observer {
                NotificationCenter.default.removeObserver(observer)
            }
            if ok {
                DiagLog.add("[hot-restart] VPN reconnected, starting Go proxy readiness + coord confirmation")
                probeAndConfirm(expectedLat: expectedLat, expectedLon: expectedLon) { ok, reason in
                    if ok {
                        DiagLog.add("[hot-restart] Coords confirmed, showing restart Location Services tutorial in 0.3s")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showRestartLocationGuide = true
                            DiagLog.add("[hot-restart] Restart Location Services tutorial shown")
                            isSpoofing = false
                        }
                        completion?(true, nil)
                    } else {
                        DiagLog.add("[hot-restart] confirmation failed: \(reason ?? "unknown")")
                        completion?(false, reason ?? "coord confirmation failed")
                    }
                }
            } else {
                DiagLog.add("[hot-restart] finish failed:\(errMsg ?? "VPN reconnect failed")")
                completion?(false, errMsg ?? "VPN reconnect failed")
            }
        }

        // object: nil 全接收,closure 内部用 === 身份过滤;
        // 避免真机上因 object 过滤导致收不到 NEVPNStatusDidChange 而一直超时。
        state.observer = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { notification in
            guard !state.finished else { return }
            // 只处理来自当前 manager.connection 的事件
            guard let conn = notification.object as? NEVPNConnection,
                  conn === manager.connection else { return }
            let status = manager.connection.status
            DiagLog.add("[hot-restart] Observer received status change: \(status.diagDesc) phase=\(state.phase)")
            switch (state.phase, status) {
            case (0, .disconnected), (0, .invalid):
                DiagLog.add("[hot-restart] phase 0→1: tunnel stopped, calling startVPNTunnel waiting for .connected")
                state.phase = 1
                do {
                    try manager.connection.startVPNTunnel()
                } catch {
                    finish(false, "VPN start failed: \(error.localizedDescription)")
                }
            case (1, .connected):
                DiagLog.add("[hot-restart] phase 1 got .connected, calling finish(true)")
                finish(true, nil)
            default:
                break  // 忽略 .connecting / .disconnecting / .reasserting 中间态
            }
        }

        // 异常兜底:若进来时已是 disconnected(理论上 vpnConnected==true 保证不会),
        // 直接跳阶段 1 启动 tunnel,否则触发 stop 等观察者推进。
        if manager.connection.status == .disconnected || manager.connection.status == .invalid {
            state.phase = 1
            do {
                try manager.connection.startVPNTunnel()
            } catch {
                finish(false, "VPN start failed: \(error.localizedDescription)")
            }
        } else {
            DiagLog.add("[hot-restart] Calling stopVPNTunnel, waiting for .disconnected event")
            manager.connection.stopVPNTunnel()
        }

        // 30 秒超时(放宽以适应 GoSpoofer 关闭 drain 与真机 NE 切换的真实耗时)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) {
            finish(false, "VPN reconnect timed out, check network")
        }
    }

    private func disableSpoofing() {
        let oldName = currentLocationName

        // سجل الجلسات: الإيقاف بأمر المستخدم
        SpoofSessionLog.shared.end(reason: "Disabled by user")
        // Geo-fence: أوقف مراقبة الابتعاد
        GeoFenceMonitor.shared.stop()
        // Proxy health: أوقف مراقبة الصحة
        ProxyHealthMonitor.shared.stop()
        // Widget state: صفّر الحالة النشطة واحفظ آخر موقع لبدء من الويدجت
        if let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer") {
            shared.set(false, forKey: "widget_spoofing_active")
            shared.removeObject(forKey: "widget_spoofing_name")
            if let last = spoofedDisplayCoord {
                shared.set(oldName, forKey: "widget_last_name")
                shared.set(last.latitude, forKey: "widget_last_lat")
                shared.set(last.longitude, forKey: "widget_last_lon")
            }
        }
        // Live Activity: أنهِ عرض الجلسة
        LiveActivityManager.shared.endActivity()
        // Auto-reconnect: أوقف مراقبة الشبكة
        reconnectMonitor.stop()
        // Auto-reconnect: أوقف مراقبة الشبكة
        reconnectMonitor.stop()

        // 进入 pending(关闭中)
        spoofingState = .pending(name: oldName, isClosing: true)

        // 关 VPN
        if let manager = ContentView.vpnManager {
            manager.connection.stopVPNTunnel()
        }
        // 清坐标
        LocationConfiguration.shared.clearCoordinates()
        UserDefaults.standard.removeObject(forKey: "currentLocationName")
        currentLocationName = ""
        lastKnownUserCoord = realUserCoord  // 关闭伪装后,"回到我的位置"恢复跳真实坐标

        // 弹出"请重启定位服务"教学
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            showRestartPhoneGuide = true
        }
    }

    private func loadSavedLocations() {
        if let data = UserDefaults.standard.data(forKey: "savedLocations"),
           let decoded = try? JSONDecoder().decode([SavedLocation].self, from: data) {
            savedLocations = decoded
        }
    }

    private func saveSavedLocations() {
        if let encoded = try? JSONEncoder().encode(savedLocations) {
            UserDefaults.standard.set(encoded, forKey: "savedLocations")
        }
    }

    private func addCurrentSelectionToFavorites() {
        guard let coord = selectedCoordinate,
              let name = selectedLocationName else { return }
        // 避免重复
        if savedLocations.contains(where: { $0.name == name }) {
            // 已存在也给反馈,让用户知道点击生效
            triggerFavoritedFeedback()
            return
        }
        let new = SavedLocation(
            name: name,
            latitude: coord.latitude,
            longitude: coord.longitude
        )
        savedLocations.append(new)
        saveSavedLocations()
        triggerFavoritedFeedback()
    }

    private func triggerFavoritedFeedback() {
        // 触感反馈
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        // 视觉反馈
        justFavorited = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            justFavorited = false
        }
    }

    private func selectFavorite(_ saved: SavedLocation) {
        let coord = CLLocationCoordinate2D(latitude: saved.latitude, longitude: saved.longitude)
        selectedCoordinate = coord
        selectedLocationName = saved.name
        cameraPosition = .region(MKCoordinateRegion(
            center: coord,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ))
        showFavoritesSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            showLocationSheet = true
        }
    }

    private func deleteFavorite(_ saved: SavedLocation) {
        savedLocations.removeAll { $0.id == saved.id }
        saveSavedLocations()
    }

    /// Auto-reconnect: عند تغيّر الشبكة أثناء جلسة نشطة — إن كان النفق قد سقط
    /// أعيد تشغيله بالإحداثيات الأخيرة (ما زالت في App Group) ثم يُعاد فحص التحقق عبر TCP.
    private func handleNetworkChange(_ path: NWPath) {
        guard NetworkReconnectMonitor.isAutoReconnectEnabled else { return }
        guard case .on = spoofingState else {
            DiagLog.add("[reconnect] network change ignored (spoofing not active)")
            return
        }
        guard path.status == .satisfied else {
            DiagLog.add("[reconnect] network change ignored (no network yet)")
            return
        }
        guard vpnStatus != .connected else {
            DiagLog.add("[reconnect] network changed but tunnel still connected — nothing to do")
            return
        }
        guard let coord = LocationConfiguration.shared.currentCoordinates else {
            DiagLog.add("[reconnect] tunnel dropped but no stored coordinates")
            return
        }
        guard !isSpoofing else {
            DiagLog.add("[reconnect] another activation flow already running")
            return
        }
        DiagLog.add("[reconnect] tunnel dropped after network change — reconnecting with last coordinates")
        restartVPNWithRetry(expectedLat: coord.latitude, expectedLon: coord.longitude)
    }

    /// Auto-reconnect: عند تغيّر الشبكة أثناء جلسة نشطة — إن كان النفق قد سقط
    /// أعيد تشغيله بالإحداثيات الأخيرة (ما زالت في App Group) ثم يُعاد فحص التحقق عبر TCP.
    private func handleNetworkChange(_ path: NWPath) {
        guard NetworkReconnectMonitor.isAutoReconnectEnabled else { return }
        guard case .on = spoofingState else {
            DiagLog.add("[reconnect] network change ignored (spoofing not active)")
            return
        }
        guard path.status == .satisfied else {
            DiagLog.add("[reconnect] network change ignored (no network yet)")
            return
        }
        guard vpnStatus != .connected else {
            DiagLog.add("[reconnect] network changed but tunnel still connected — nothing to do")
            return
        }
        guard let coord = LocationConfiguration.shared.currentCoordinates else {
            DiagLog.add("[reconnect] tunnel dropped but no stored coordinates")
            return
        }
        guard !isSpoofing else {
            DiagLog.add("[reconnect] another activation flow already running")
            return
        }
        DiagLog.add("[reconnect] tunnel dropped after network change — reconnecting with last coordinates")
        restartVPNWithRetry(expectedLat: coord.latitude, expectedLon: coord.longitude)
    }

    private func refreshVPNStatus() {
        if let manager = ContentView.vpnManager {
            vpnStatus = manager.connection.status
            vpnConnected = (vpnStatus == .connected)
        }
    }

    /// أمر الويدجت: بدء/إيقاف التزييف. يُكتب من AppIntent الويدجت في App Group ويُنفذ عند فتح التطبيق.
    private func handleWidgetCommand() {
        guard let shared = UserDefaults(suiteName: "group.dev.duti.location-spoofer"),
              let command = shared.string(forKey: "widget_command") else { return }
        shared.removeObject(forKey: "widget_command")
        DiagLog.add("[widget] command received: \(command)")
        switch command {
        case "stop":
            if case .on = spoofingState {
                disableSpoofing()
            } else {
                DiagLog.add("[widget] stop ignored (spoofing not active)")
            }
        case "start":
            guard case .off = spoofingState else {
                DiagLog.add("[widget] start ignored (state \(spoofingState.primaryText))")
                return
            }
            guard let lastName = shared.string(forKey: "widget_last_name"),
                  let lastLat = shared.object(forKey: "widget_last_lat") as? Double,
                  let lastLon = shared.object(forKey: "widget_last_lon") as? Double else {
                DiagLog.add("[widget] start ignored (no last used location)")
                return
            }
            selectedLocationName = lastName
            selectedCoordinate = CLLocationCoordinate2D(latitude: lastLat, longitude: lastLon)
            setAsLocation()
        default:
            DiagLog.add("[widget] unknown command: \(command)")
        }
    }
}
