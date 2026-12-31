import SwiftUI
import UIKit
import CarCore

/// 「查询车况」即时反馈条的文案与状态
private struct RefreshFeedback: Equatable {
    enum Kind: String { case loading, success, failure }
    var text: String
    var kind: Kind
}

/// 主界面：五个标签（控车 / 车况 / 油耗 / 维保 / 我的）
/// 样式照搬网页版控制台（浅色 + 白卡 + 樱花花瓣 + 浮动车图）
struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var tabRouter = TabRouter.shared
    /// 1.30.0：壁纸模式/夜间/贴片透明度变化后刷新 Tab 栏与 tint
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var wallpaperRevision = 0

    var body: some View {
        _ = wallpaperRevision
        _ = themeManager.theme
        return TabView(selection: $tabRouter.selectedTab) {
            DashboardView(appState: appState)
                .tabItem {
                    Label("控车", systemImage: "car.circle.fill")
                }
                .tag(TabRouter.Tab.control)
            VehicleStatusPage()
                .tabItem {
                    Label("车况", systemImage: "gauge.with.dots.needle.bottom.50percent")
                }
                .tag(TabRouter.Tab.status)
            FuelTrackerView(appState: appState)
                .tabItem {
                    Label("油耗", systemImage: "fuelpump.fill")
                }
                .tag(TabRouter.Tab.fuel)
            MaintenanceView(appState: appState)
                .tabItem {
                    Label("维保", systemImage: "wrench.and.screwdriver.fill")
                }
                .tag(TabRouter.Tab.maintenance)
            SettingsView()
                .tabItem {
                    Label("我的", systemImage: "person.crop.circle.fill")
                }
                .tag(TabRouter.Tab.profile)
        }
        .tint(WebTheme.videoWallpaperActive ? WebTheme.txt : WebTheme.blue)
        .background(TabBarWallpaperConfigurator())
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeWallpaperMode)) { _ in
            wallpaperRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeTileOpacity)) { _ in
            wallpaperRevision += 1
        }
    }
}

/// 控车主界面：照搬网页版控制台结构
/// header（车名+状态点） → 浮动车图 → 车况卡 → 快捷控车 → 更多指令 → 定位卡
struct DashboardView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel: DashboardViewModel

    init(appState: AppState) {
        _viewModel = StateObject(wrappedValue: DashboardViewModel(appState: appState))
    }

    @State private var showWallpaperSheet = false
    /// 1.19.0：个性车皮 sheet
    @State private var showCarWrapSheet = false
    @State private var showNearbyCommunication = false
    @State private var showNameEditor = false
    @State private var nameDraft = ""
    @State private var refreshFeedback: RefreshFeedback?
    @State private var queryingStatus = false
    /// v3.3.1：每次进入 App 只做一次小羊语音 + 文字首次汇报
    @State private var didOpeningReport = false
    /// 1.13.1：控车页滚动状态，驱动 3D 车模滚动时暂停渲染，根治掉帧
    @StateObject private var scrollMonitor = ScrollActivityMonitor()
    /// 1.15.7：手机实时天气（定位 + Open-Meteo），驱动车模太阳/乌云/雨/雪场景
    @StateObject private var weatherService = WeatherService()
    /// 1.16.1：天气效果预览（仅站主入口）。"auto" 用实时天气，否则用手动选的天气。
    @State private var weatherPreview: String = SharedStore.weatherPreview
    /// 1.16.3：车况栏卡片在屏幕坐标的 frame，作为雨-water花/雪堆积落点（含卡片宽度）
    /// 1.28.9：走共享引用对象，滚动时每帧更新不触发 SwiftUI body 重算。
    @State private var impactStore = WeatherImpactStore()
    /// 1.18.0：后台行车轨迹采样由 AppState 登录后常驻启动，不再依赖点火信号。
    /// 这样关闭软件也能记录，事后用车联网行程时间窗口裁剪出真实轨迹。

    private var settings: AppSettings { SharedStore.loadSettings() }

    /// 实际生效的天气：默认跟随手机实时；站主手动预览时覆盖。
    private var effectiveWeather: String {
        weatherPreview == "auto" ? (weatherService.kind?.rawValue ?? "clear") : weatherPreview
    }

    /// 1.15.9：按时段问候（车牌下方）。5-11 早上、11-13 中午、13-18 下午、其余晚上。
    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let period: String
        switch hour {
        case 5..<11:  period = "早上好"
        case 11..<13: period = "中午好"
        case 13..<18: period = "下午好"
        default:      period = "晚上好"
        }
        return "\(period)，尊贵的车主"
    }

    var body: some View {
        NavStack {
            // 壁纸单独作为 background 铺满全屏，不参与内容布局计算。
            // 之前把背景作为 ZStack 兄弟视图 + 给 ScrollView 加 ignoresSafeArea(.top)，
            // 自定义壁纸 scaledToFill 会把外层坐标系撑开、把顶栏推进状态栏区，导致按钮点不到。
            ScrollView {
                    VStack(spacing: 12) {
                      // 1.27.5：顶部行 + 车模舞台占位 + 状态胶囊合成一个容器，
                      // 底层铺满全幅 3D 舞台（满宽、直达车况卡片上沿），消除夜间矩形补丁。
                      VStack(spacing: 12) {
                        // 顶部行：车名 DIY 胶囊 + 刷新钮齐平（iOS 26 导航栏会把按钮重塑成图标导致文字被裁，故放内容区）
                        HStack {
                            // 1.15.9：车牌（车名）胶囊 + 下方时段问候语「XX好，尊贵的车主」
                            VStack(alignment: .leading, spacing: 4) {
                                Button {
                                    nameDraft = appState.customCarName
                                    showNameEditor = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(appState.carName.isEmpty ? "我的爱车" : appState.carName)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(WebTheme.txt)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                        Image(systemName: "pencil")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(WebTheme.faint)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(WebTheme.card2)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(WebTheme.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("编辑车辆名称")

                                Text(greetingText)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(WebTheme.muted)
                                    .accessibilityLabel(greetingText)
                            }
                            Spacer()
                            // 网页版 .icon-round 圆形刷新钮：仅重拉车况（不下发唤醒指令）
                            Button {
                                Task { await refreshStatusOnlyWithFeedback() }
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(.clear)
                                        .frame(width: 34, height: 34)
                                    Circle()
                                        .strokeBorder(WebTheme.controlOutline, lineWidth: WebTheme.controlOutlineWidth)
                                        .frame(width: 34, height: 34)
                                    if appState.isRefreshing {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                            .tint(WebTheme.muted)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(WebTheme.txt)
                                    }
                                }
                            }
                            .accessibilityLabel("刷新车况")
                            .disabled(appState.isRefreshing)
                        }
                        // 1.11.7：整体上移（6 → 2）。ScrollView 默认遵守安全区，
                        // 顶部按键不会与状态栏/灵动岛重合，无需再手动加状态栏高度（会重复留白）。
                        .padding(.top, 2)
                        if let errorMessage = appState.errorMessage {
                            errorBanner(errorMessage)
                        }
                        if let status = appState.status {
                            carStage(status: status)
                        }
                      }
                      // 全幅云端车模舞台：铺满顶部行到车况卡片上沿的全部空间，
                      // 宽度钉死为屏幕全宽（抵消外层 16pt 水平内边距），不改变任何卡片布局高度。
                      .background(alignment: .top) {
                          if let status = appState.status {
                              fullBleedCarStage(status: status)
                                  .frame(width: UIScreen.main.bounds.width)
                                  .frame(maxHeight: .infinity)
                          }
                      }
                        if let status = appState.status {
                            // 1.16.3：上报车况栏卡片的 frame（屏幕坐标），作为水花/积雪落点，
                            // 并将效果严格限制在卡片宽度内，不再画满整屏。
                            vehicleInfoCard(status: status)
                                .background {
                                    // 1.28.9：只有雨雪才需要落点；晴天完全不挂 GeometryReader
                                    if effectiveWeather == "rain" || effectiveWeather == "snow" {
                                        GeometryReader { geo in
                                            Color.clear
                                                .preference(key: WeatherImpactRectKey.self,
                                                            value: geo.frame(in: .global))
                                        }
                                    }
                                }
                            quickControlsCard
                            moreControlsCard
                            // 位置改为点击才查询（对齐网页版），默认只显示入口卡
                            locationEntryCard
                            moreToolsCard
                        } else {
                            loadingOrEmpty
                        }
                        Spacer(minLength: 32)
                        // 1.13.1：零尺寸探针，监听父 ScrollView 拖拽状态，
                        // 滚动时暂停 3D 车模渲染，根治控车页掉帧
                        ScrollActivityProbe(monitor: scrollMonitor)
                            .frame(width: 0, height: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 0)
                }
            .scrollMonitor(scrollMonitor)
            // 1.15.7：把手机实时天气注入到车模舞台（云端 three.js 渲染太阳/乌云/雨/雪）
            // 1.16.1：站主手动预览时以预览值覆盖，方便真机查看全部天气效果
            .environment(\.carWeather, effectiveWeather)
            // 1.16.1：预览值在「我的」里改动后，切回控车页立即生效（TabView 不重建子页）
            .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeWeatherPreview)) { note in
                weatherPreview = note.object as? String ?? "auto"
            }
            // 1.16.3：接收车况栏卡片 frame，驱动水花/积雪落点（写入共享对象，不触发 body 重算）
            .onPreferenceChange(WeatherImpactRectKey.self) { impactStore.rect = $0 }
            // 1.18.0：后台行车轨迹常驻采样由 AppState 登录后统一启动（见 startGpsSampling）
            .refreshable {
                await appState.refreshStatus()
            }
            .task {
                // 1.28：后台刷新在线车皮目录与当前已选车皮贴图（不阻塞首屏）
                Task { await CarWrapCatalogService.refresh() }
                // 1.15.7：进入控车页时请求定位并获取实时天气（上下文驱动，不在启动弹权限）
                weatherService.refresh()
                if viewModel.acMode == .new {
                    await viewModel.loadACRemainingDays()
                }
                // 1.11.7：实时状态轮询 30s → 12s，车况/控车后状态跟随更快；
                // refreshStatus 内部有 isRefreshing 去重，轮询不会叠加请求。
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    if Task.isCancelled { break }
                    await appState.refreshStatus()
                }
            }
            .background {
                // 背景层独立铺满全屏，不进入 ZStack 布局计算，内容严格遵守系统安全区
                ZStack(alignment: .top) {
                    WebConsoleBackground()
                    // 1.16.0：原生全屏天气天空层——云/太阳/雨雪/雾画在主页上方，
                    // 与车模 WebView 完全解耦（进页面即渲染，不等 glb，加载时不糊满屏）。
                    // 只覆盖屏幕上方 340pt（车牌 + 车模区域），内容层在其上正常显示。
                    WeatherSkyView(weather: effectiveWeather)
                        .frame(height: 340)
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea()
            }
            .navigationBarHidden(true)
            // 1.16.3：全屏降水前景层——雨丝/六角雪花贯穿整屏，
            // 雨砸车况栏卡片顶沿溅水花、雪在车况栏卡片顶沿堆积（厚度有上限），
            // 效果严格限制在车况栏卡片宽度内。不拦截任何触摸。
            .overlay {
                WeatherPrecipitationView(weather: effectiveWeather, impactStore: impactStore)
                    .scrollMonitor(scrollMonitor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            // 「查询车况」即时反馈条：位于安全区下方，绝不与状态栏重叠
            .overlay(alignment: .top) {
                if let fb = refreshFeedback {
                    feedbackBanner(fb)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .sheet(isPresented: $showNameEditor) {
                // 弹窗内 TextField 绑定在 iOS 上时序不稳，改用 sheet 表单保证写入可靠
                VStack(spacing: 16) {
                    Text("车辆名称")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(WebTheme.txt)
                        .padding(.top, 24)
                    TextField("给爱车起个名字", text: $nameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 15))
                        .padding(.horizontal, 20)
                    Text("留空则显示官网车辆原名")
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.faint)
                    HStack(spacing: 12) {
                        Button {
                            showNameEditor = false
                        } label: {
                            Text("取消")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(WebTheme.muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(WebTheme.card2)
                                .clipShape(Capsule())
                        }
                        Button {
                            appState.customCarName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            showNameEditor = false
                        } label: {
                            Text("保存")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(WebTheme.blue)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 20)
                    Spacer()
                }
                .compatHeight260Detent()
            }
            .toast(viewModel.toast, isCommand: true)
            .task {
                await runOpeningReportIfNeeded()
            }
            .compatOnChange(of: refreshFeedback?.text) { text in
                if let text, !text.isEmpty {
                    VoiceAnnouncementCenter.shared.speak(text)
                }
            }
            .compatOnChange(of: viewModel.toast) { newValue in
                if newValue != nil {
                    Task {
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        viewModel.toast = nil
                    }
                }
            }
            .sheet(isPresented: $viewModel.showMoreControls) {
                MoreControlsSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.showACQR) {
                ACQRScanSheet {
                    // 开通成功：刷新剩余天数展示
                    Task { await viewModel.loadACRemainingDays() }
                }
                .environmentObject(appState)
            }
            .sheet(isPresented: $viewModel.showHistoryActions) {
                ControlHistorySheet()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $viewModel.showMessages) {
                MessageHistorySheet()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $viewModel.showTrips) {
                TripHistorySheet()
                    .environmentObject(appState)
            }
            .sheet(item: $viewModel.showEmbed) { _ in
                // 原生 UI（替代内嵌网页）；车况已独立成 tab，此处仅剩 360 全景
                PanoramaSheet()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $viewModel.showWhitelist) {
                WhitelistView()
                    .environmentObject(appState)
            }
            .sheet(isPresented: $viewModel.showLocationDetail) {
                locationDetailSheet
            }
            // 1.15.3：由 fullScreenCover 改为 overlay——fullScreenCover 会替换底层
            // 界面（整屏灰底），overlay 则悬浮在原车控页之上，形成真正的居中弹窗。
            .overlay {
                if viewModel.showACCenter {
                    ACCenterSheet(viewModel: viewModel)
                        .environmentObject(appState)
                        .zIndex(100)
                }
            }
            // 1.36.0：高危指令二次确认改用自定义 overlay（替代系统 .alert）。
            // iOS 15 上 .alert 与同链 .sheet 冲突后会静默不弹，点控车按钮像「没反应」。
            .overlay {
                if let command = viewModel.pendingConfirm {
                    ConfirmOverlay(
                        title: "确认执行",
                        message: "「\(command.displayName)」属于高危操作，确认要通过远程指令执行吗？",
                        confirmTitle: "确认执行",
                        destructive: true,
                        onCancel: { viewModel.cancelPending() },
                        onConfirm: { viewModel.confirmPending() }
                    )
                    .zIndex(200)
                }
            }
        }
    }

    private var loadingOrEmpty: some View {
        Group {
            if appState.isRefreshing {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(WebTheme.blue)
                    Text("正在获取车况…")
                        .font(.system(size: 13))
                        .foregroundStyle(WebTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
            } else {
                EmptyStateView(
                    systemImage: "antenna.radiowaves.left.and.right",
                    title: "暂无车况数据",
                    message: "下拉刷新，或点击右上角按钮重新获取"
                )
            }
        }
    }

    // MARK: - v3.3.1 打开 App 首次汇报（小羊语音包 + 两段文字气泡）

    private func runOpeningReportIfNeeded() async {
        guard !didOpeningReport else { return }
        didOpeningReport = true
        var lastTrip: TripRecord? = nil
        if let credentials = appState.credentials,
           let token = credentials.accessToken, !token.isEmpty {
            let carId = SharedStore.loadCachedCarId(for: credentials.phone) ?? ""
            if !carId.isEmpty {
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                df.locale = Locale(identifier: "en_US_POSIX")
                let end = Date()
                let start = Calendar.current.date(byAdding: .day, value: -29, to: end) ?? end
                let trips = try? await HistoryService.trips(
                    carId: carId, accessToken: token,
                    startDate: df.string(from: start), endDate: df.string(from: end)
                )
                lastTrip = trips?.max { ($0.startTime) < ($1.startTime) }
            }
        }
        let report = MascotTipProvider.openingReport(
            status: appState.status,
            lastTrip: lastTrip,
            tankCapacityL: settings.tankCapacityL
        )
        await MainActor.run {
            NotificationCenter.default.post(
                name: .mascotOpeningReport, object: nil,
                userInfo: ["report": report]
            )
        }
    }

    // MARK: - 浮动车模（网页版 car-stage：3D 车模/车图浮动 + 椭圆阴影 + 车况标签）

    /// 1.27.5：全幅云端车模舞台，铺满「车况贴片」上方所有空间。
    /// stageBaseHeight=358 是旧舞台高度，JS 按实际视口高度 / 358 补偿相机距离，
    /// 做到「框放大、车模像素大小不变」，夜间模式下不再有居中的矩形补丁。
    private func fullBleedCarStage(status: CarStatus) -> some View {
        let style = settings.carModelStyle
        let activeGLB = style.model3DName ?? "c211.glb"
        return CarVisual3DStage(
            style: style,
            doorsAndWindows: status.doorsAndWindows,
            vehicleStarted: status.isVehicleStarted,
            wheelsRolling: status.shouldRollWheels,
            car3DEnabled: true,
            fullBleed: true,
            stageBaseHeight: 358
        )
        // 1.28.9：开场动画已移除，去掉每帧上报舞台坐标的 GeometryReader（120Hz 滑动掉帧源）
        .id("car-stage-\(style.rawValue)-\(activeGLB)-\(appState.mythTheme?.rawValue ?? "base")")
    }

    private func carStage(status: CarStatus) -> some View {
        VStack(spacing: 0) {
            // 1.27.5：3D 舞台已铺满整个上半区，这里只保留等高占位（不拦截触摸，
            // 让拖动 / 捏合直接落到下层的全幅 WebView 上）。
            // 1.30.0：车旁小羊精灵（与安卓 v3.2.2 同素材同参数），
            // 覆盖在车模之上，仅小羊本体矩形消费点击，其余手势穿透给车模。
            Color.clear
                .frame(height: 366)
                .allowsHitTesting(false)
                .overlay(
                    MascotSpriteView(
                        status: status,
                        weather: weatherService.kind ?? .clear,
                        paused: scrollMonitor.isScrolling
                    )
                    .frame(width: UIScreen.main.bounds.width - 32, height: 366)
                    .allowsHitTesting(true)
                )

            // 车况状态徽章（网页版 carStateTags）：1.15.7 改为多条横向排布，
            // 有异常时把所有状态（车门未锁/车窗未关/天窗未关/已启动）并排显示，全部正常才显示绿色胶囊。
            let flags = status.stateFlags.flags
            HStack(spacing: 6) {
                if flags.isEmpty {
                    statusPill(text: "车辆正常", key: "ok")
                } else {
                    ForEach(flags, id: \.text) { flag in
                        statusPill(text: flag.text, key: flag.key)
                    }
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("车辆状态：" + (flags.isEmpty ? "车辆正常" : flags.map { $0.text }.joined(separator: "、")))
        }
        .padding(.top, 4)
    }

    /// 单个状态胶囊（横向排布、颜色随状态）
    private func statusPill(text: String, key: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(flagColor(key: key))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(flagColor(key: key))
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(flagColor(key: key).opacity(0.09))
        .clipShape(Capsule())
        .overlay(
            Capsule().strokeBorder(flagColor(key: key).opacity(0.28), lineWidth: 1)
        )
    }

    /// 车模 + 椭圆阴影。
    /// 宽度钉死为屏幕 point 宽度（UIScreen.main.bounds 不随窗口缩放变化），
    /// 这样窗口级「界面大小」缩放时，车模的宽与高按同一比例一起缩小，
    /// 不会出现「自适应宽度不缩、固定 200pt 高度缩了」导致车模被压扁。
    private func carModelContent(status: CarStatus, isCockpit: Bool) -> some View {
        let stageWidth = UIScreen.main.bounds.width - 24
        let style = settings.carModelStyle
        // 1.8.0：座舱模型与车外模型不同的车型（UNI-V c281 / 三代逸动 c589，
        // 座舱统一改用白逸动 c211 完整内饰），把「车外」与「座舱」拆成两个
        // 完全独立的舞台实例，各自从创建到销毁只加载一份 GLB。
        //
        // 旧实现在同一个 CarVisual3DStage 内按模型名改 .id 换 GLB：销毁旧
        // ARView 时没有停掉 SceneEvents.Update 订阅与渲染 session，新旧两个
        // RealityKit 场景会争用主线程，实机表现为「3D 档点座舱直接卡死」。
        // 2D 档没有已运行的 ARView（点座舱是新建舞台），所以一直正常。
        // 车外/座舱同模型的车型保持单实例复用，切换只动相机，不闪占位图。
        // 1.11.3「个是个的」：每个 GLB 自带外观 + 内饰两套几何（Int_P 子树），
        // 进座舱是把相机坐进「自己车」的内饰，而不是换成白逸动 c211 的模型。
        // 因此车外/座舱共用同一个车型 GLB，切换只切相机、绝不销毁重建舞台 ——
        // 上一版按 isCockpit 拆分 id 导致新舞台 cameraEntity 未就绪时切相机被丢弃，
        // 这正是「逸动/UNI-V 进不去座舱」的真正原因。舞台身份只绑车型 GLB：
        // 切车型才重建，切视角只动相机，既保留各自内饰又不卡死。
        let activeGLB = settings.carModelStyle.model3DName ?? "c211.glb"
        return VStack(spacing: 0) {
            // 正式版：一律创建 3D 舞台，不再有 2D 车图档。
            // CAKOCHE：座舱态强制 3D，车外态按用户 3D 开关决定。
            #if !CAKOCHE
            if true {
                CarVisual3DStage(
                    style: settings.carModelStyle,
                    doorsAndWindows: status.doorsAndWindows,
                    vehicleStarted: status.isVehicleStarted,
                    wheelsRolling: status.shouldRollWheels,
                    car3DEnabled: true
                )
                .frame(width: stageWidth)
                // 只按车型 GLB 标识：切车型重建，切座舱视角不重建（只切相机）
                // 1.14.6：附加主题 key，切漫画主题时重建车模以应用卡通材质
                .id("car-stage-\(style.rawValue)-\(activeGLB)-\(appState.mythTheme?.rawValue ?? "base")")
            }
            #else
            if isCockpit || (settings.car3DEnabled && settings.carModelStyle.has3DModel) {
                CarVisual3DStage(
                    style: settings.carModelStyle,
                    doorsAndWindows: status.doorsAndWindows,
                    vehicleStarted: status.isVehicleStarted,
                    wheelsRolling: status.shouldRollWheels,
                    car3DEnabled: settings.car3DEnabled
                )
                .frame(width: stageWidth)
                .id("car-stage-\(style.rawValue)-\(activeGLB)-\(appState.mythTheme?.rawValue ?? "base")")
            } else {
                Image(settings.carModelStyle.sideImageName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: stageWidth, height: 200)
                    .accessibilityLabel("\(settings.carModelStyle.displayName) 车辆图片")
            }
            #endif

            // 椭圆阴影（网页版 .car-shadow：径向渐变椭圆呼吸）
            // 座舱第一视角在车内，地面阴影会穿帮，切座舱时移除。
            if !isCockpit {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.55), .clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 60
                        )
                    )
                    .frame(width: 190, height: 12)
                    .padding(.top, -4)
                    .opacity(0.35)
            }
        }
    }

    /// 胎压小标签（网页版 .tpv：白底圆角小签 + 等宽数字，min-width 27px）
    private func tireBadge(_ tire: TirePressure, label: String) -> some View {
        Text(tire.valueKPa.map { "\(Int($0.rounded()))" } ?? "--")
            .font(.system(size: 10.5, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(tire.isLow ? WebTheme.red : WebTheme.txt)
            .frame(minWidth: 27)
            .padding(.horizontal, 3)
            .padding(.vertical, 2)
            .background(tire.isLow ? WebTheme.red.opacity(0.06) : WebTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(tire.isLow ? WebTheme.red.opacity(0.45) : WebTheme.border, lineWidth: 1)
            )
            .shadow(color: Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.1), radius: 4, x: 0, y: 1)
            .accessibilityLabel("\(label)胎压 \(tire.valueKPa.map { "\(Int($0.rounded())) 千帕" } ?? "无数据")")
    }

    // MARK: - 车况卡（网页版 user-info-container：油量条 + 续航 + 里程 + 温度 + 电瓶条）

    private func vehicleInfoCard(status: CarStatus) -> some View {
        SectionCard(sakura: false) {
            HStack(alignment: .top, spacing: 12) {
                // 左列：油量/续航/里程/温度/电瓶（网页版 card 左列）
                VStack(spacing: 7) {
                    // 第一行：油量 + 续航
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "fuelpump.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(WebTheme.amber)
                        Text(CarStatus.format(status.fuelLeftLiters))
                            .font(.system(size: 16, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(WebTheme.txt)
                        Text("L")
                            .font(.system(size: 11))
                            .foregroundStyle(WebTheme.faint)
                        Text("\(fuelPercent(status.fuelLeftLiters))%")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(WebTheme.muted)
                        Text("/ \(CarStatus.format(SharedStore.loadSettings().tankCapacityL))L 油箱")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(WebTheme.faint)
                        Spacer()
                        Text(CarStatus.format(status.remainingRangeKm))
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(WebTheme.txt)
                        Text("km 续航")
                            .font(.system(size: 10))
                            .foregroundStyle(WebTheme.faint)
                    }
                    // 1.11.8：油量/电压点阵统一为 2 行、同列数同宽、按列填充左对齐（对齐网页版），点击可换色
                    WebDotMatrix(
                        fraction: (status.fuelLeftLiters ?? 0) / SharedStore.loadSettings().tankCapacityL,
                        rows: 2, cols: 38, height: 15,
                        colorHex: DotMatrixColorStore.hex
                    )
                    // 总里程
                    HStack(spacing: 4) {
                        Text("总里程")
                            .font(.system(size: 11))
                            .foregroundStyle(WebTheme.muted)
                        Text(CarStatus.format(status.totalOdometerKm) + " km")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(WebTheme.txt)
                        Spacer()
                    }
                    // 上次行程里程 / 油耗（网页版 igniteCumulativeMileage / igniteCumulativeOil）
                    if status.lastTripKm != nil || status.lastTripOilLiters != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "road.lanes")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.purple)
                            Text("上次行程")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.muted)
                            Text(CarStatus.format(status.lastTripKm) + " km")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.txt)
                            Text("·")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.faint)
                            Text("油耗")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.muted)
                            Text(CarStatus.format(status.lastTripOilLiters) + " L")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.txt)
                            Spacer()
                        }
                    }
                    // 第二行：温度 + 电瓶
                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.blue)
                            Text(CarStatus.format(status.vehicleTempC) + "°C")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.txt)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(voltageColor(status.batteryVoltage))
                            Text(CarStatus.format(status.batteryVoltage) + "V")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(voltageColor(status.batteryVoltage))
                        }
                    }
                    // 1.11.7：电压条改为网页同款点阵 + 充电式脉冲，点击可换颜色
                    // 1.11.8：与油量点阵同为 2 行、同列数同宽、左对齐（对齐网页版）
                    WebDotMatrix(
                        fraction: ((status.batteryVoltage ?? 11) - 10.5) / 4.5,
                        rows: 2, cols: 38, height: 15,
                        colorHex: DotMatrixColorStore.hex
                    )
                    // 空调设定 + 更新时间（1.14.2 紧凑贴片：更新时间齐平到空调行右侧，省一行高度）
                    HStack(spacing: 4) {
                        if status.acTempC != nil {
                            Image(systemName: "snowflake")
                                .font(.system(size: 11))
                                .foregroundStyle(WebTheme.blue)
                            Text("空调 \(CarStatus.format(status.acTempC))°C")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.txt)
                        }
                        Spacer(minLength: 4)
                        if settings.compactStatusCard {
                            Text("更新于 \(updatedTimeText)")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.faint)
                        }
                    }
                    // 非紧凑模式：更新时间单独一行（旧布局，供「我的」里切换）
                    if !settings.compactStatusCard {
                        HStack {
                            Spacer()
                            Text("更新于 \(updatedTimeText)")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.faint)
                        }
                    }
                }

                // 右列：俯视小车图 + 四角胎压签（网页版 car_top_real 40x97 居中 + .tpv 四角）
                ZStack {
                    Image(settings.carModelStyle.topImageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 40, height: 97)
                        .opacity(0.9)
                        .accessibilityLabel("\(settings.carModelStyle.displayName) 俯视图")
                }
                .frame(width: 88, height: 104)
                .overlay(alignment: .topLeading) {
                    tireBadge(status.tirePressures[0], label: "左前").offset(x: -7)
                }
                .overlay(alignment: .topTrailing) {
                    tireBadge(status.tirePressures[1], label: "右前").offset(x: 7)
                }
                .overlay(alignment: .bottomLeading) {
                    tireBadge(status.tirePressures[2], label: "左后").offset(x: -7)
                }
                .overlay(alignment: .bottomTrailing) {
                    tireBadge(status.tirePressures[3], label: "右后").offset(x: 7)
                }
            }
        }
    }

    private func fuelPercent(_ liters: Double?) -> Int {
        guard let liters else { return 0 }
        let capacity = SharedStore.loadSettings().tankCapacityL
        guard capacity > 0 else { return 0 }
        return Int(min(max((liters / capacity) * 100, 0), 100).rounded())
    }

    /// 电瓶电压告警：低于 11.8V 或高于 14.8V 视为异常（燃油车常见区间）
    private func voltageColor(_ voltage: Double?) -> Color {
        guard let voltage else { return WebTheme.green }
        if voltage < 11.8 || voltage > 14.8 { return WebTheme.red }
        return WebTheme.green
    }

    // MARK: - 快捷控车（网页版 quickCard：闪灯/开锁/闭锁/鸣笛，中间两个为描边大钮）

    private var quickControlsCard: some View {
        let commands = settings.visibleQuickCommands
        // 全部按键都处于「贴片化」→ 恢复最初的一整条胶囊（用户：切回贴片要像一开始那样）
        let allAttached = commands.allSatisfy { !settings.isCommandDetached($0) }
        return Group {
            if commands.isEmpty {
                EmptyView()
            } else if allAttached {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(commands.enumerated()), id: \.element) { _, command in
                        ControlButtonView(
                            command: command,
                            isPrimary: command == .unlockDoor
                                || command == .oneKeyLock
                                || command == .lockDoor,
                            isExecuting: viewModel.executingCommand == command
                        ) {
                            viewModel.execute(command)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 8)
                .controlBarStyle()
            } else {
                // 1.14.5：有按键被拆开 → 拆开的各自独立玻璃，其余裸按键保持同一行（位置不变）
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(commands.enumerated()), id: \.element) { _, command in
                        ControlButtonView(
                            command: command,
                            isPrimary: command == .unlockDoor
                                || command == .oneKeyLock
                                || command == .lockDoor,
                            isExecuting: viewModel.executingCommand == command
                        ) {
                            viewModel.execute(command)
                        }
                        .frame(maxWidth: .infinity)
                        .modifier(AdaptiveGlassPill(isDetached: settings.isCommandDetached(command)))
                    }
                }
            }
        }
    }

    // MARK: - 更多指令（网页版 ctrlCard / moreGrid：5 列网格）

    private var moreControlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 标题行：更多控车（1.14.2 默认去掉主页「新版/官方」空调切换，改到「我的」里选；
            // 需要时可在「我的 → 界面布局」重新打开 showACModeOnHome）
            HStack(spacing: 8) {
                Text("更多控车")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                Spacer(minLength: 8)
                if settings.showACModeOnHome {
                    Text("空调")
                        .font(.system(size: 10))
                        .foregroundStyle(WebTheme.faint)
                    acModeSlider
                }
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5),
                spacing: 14
            ) {
                ForEach(Array(settings.visibleMoreCommands.enumerated()), id: \.element) { _, command in
                    CompactControlButton(
                        command: command,
                        isExecuting: viewModel.executingCommand == command
                    ) {
                        viewModel.execute(command)
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(AdaptiveGlassPill(isDetached: settings.isCommandDetached(command)))
                }
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    // MARK: 空调模式胶囊滑块（与车模 3D/2D 切换同款交互）

    private var acModeSlider: some View {
        HStack(spacing: 0) {
            acModeSegment(.new, title: "新版")
            acModeSegment(.official, title: "官方")
        }
        .padding(3)
        .background(Color(.secondarySystemBackground).opacity(0.9))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("空调控制模式")
        .accessibilityHint("可在新版开放平台链路与官方直连链路之间切换")
    }

    private func acModeSegment(_ mode: ACMode, title: String) -> some View {
        let selected = viewModel.acMode == mode
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { viewModel.setACMode(mode) }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? Color.white : WebTheme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(selected ? WebTheme.blue : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode == .new ? "新版（开放平台）" : "官方版（直连）")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: - 定位入口（点击才查询 + 详情弹窗，对齐网页版 locCard 效果）

    private var locationEntryCard: some View {
        Button {
            viewModel.queryLocation()
        } label: {
            SectionCard(sakura: false) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(WebTheme.purple.opacity(0.12))
                            .frame(width: 36, height: 36)
                        Image(systemName: "location.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(WebTheme.purple)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("车辆位置")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WebTheme.txt)
                        Text("点击查询当前位置")
                            .font(.system(size: 11))
                            .foregroundStyle(WebTheme.muted)
                    }
                    Spacer()
                    if viewModel.isLoadingLocation {
                        ProgressView()
                            .tint(WebTheme.muted)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WebTheme.faint)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查询车辆位置")
    }

    /// 位置详情弹窗（网页版 locModal：地址/城市/定位时间/经纬度/车速 + 导航）
    private var locationDetailSheet: some View {
        VStack(spacing: 16) {
            HStack {
                Text("车辆位置详情")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Button {
                    viewModel.showLocationDetail = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(WebTheme.faint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
            if viewModel.isLoadingLocation && viewModel.locationInfo == nil {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(WebTheme.purple)
                    Text("正在定位车辆…")
                        .font(.system(size: 12))
                        .foregroundStyle(WebTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else if let info = viewModel.locationInfo {
                VStack(spacing: 0) {
                    locationDetailRow("地址", icon: "mappin.and.ellipse", value: info.address.isEmpty ? "暂无地址" : info.address)
                    Divider().overlay(WebTheme.border)
                    if !info.city.isEmpty {
                        locationDetailRow("城市", icon: "buildings.2", value: info.city)
                        Divider().overlay(WebTheme.border)
                    }
                    if !info.gpsTime.isEmpty {
                        locationDetailRow("定位时间", icon: "clock", value: info.gpsTime)
                        Divider().overlay(WebTheme.border)
                    }
                    locationDetailRow("经纬度", icon: "scope", value: String(format: "%.6f, %.6f", info.latitude, info.longitude))
                    if let speed = info.speed {
                        Divider().overlay(WebTheme.border)
                        locationDetailRow("车速", icon: "speedometer", value: String(format: "%.0f km/h", speed))
                    }
                }
                .background(WebTheme.card2)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack(spacing: 10) {
                    Button {
                        viewModel.loadLocation()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .semibold))
                            Text("刷新位置")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(WebTheme.txt)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(WebTheme.card2)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        viewModel.navigateToCar()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond")
                                .font(.system(size: 12, weight: .semibold))
                            Text("导航到车")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(WebTheme.navGradient)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "location.slash")
                        .font(.system(size: 26))
                        .foregroundStyle(WebTheme.faint)
                    Text("暂无位置信息，点「刷新位置」重试")
                        .font(.system(size: 12))
                        .foregroundStyle(WebTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                Button {
                    viewModel.loadLocation()
                } label: {
                    Text("刷新位置")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WebTheme.txt)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(WebTheme.card2)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .compatMediumDetent()
        .compatDragIndicator()
    }

    private func locationDetailRow(_ title: String, icon: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(WebTheme.purple)
                .frame(width: 20)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(WebTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(WebTheme.txt)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }


    // MARK: - 更多功能（网页版 moreGrid：磁贴顺序支持自定义）

    private var moreToolsCard: some View {
        let tools = settings.visibleMoreTools
        return Group {
            if tools.isEmpty {
                EmptyView()
            } else {
                SectionCard(title: "更多功能", sakura: false) {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                        spacing: 14
                    ) {
                        ForEach(tools, id: \.self) { tool in
                            // 白名单管理仅管理员可见
                            if tool != .whitelist || appState.isAdminUser {
                                moreToolTile(name: tool.displayName,
                                             symbol: tool.sfSymbol,
                                             color: Color(hex: UInt(tool.colorHex))) {
                                    handleTool(tool)
                                }
                            }
                        }
                        // 1.14.0 近程通信：连车机 WiFi 导出行车记录仪（固定入口，不随布局编辑隐藏）
                        moreToolTile(name: "近程通信", symbol: "wave.3.right.circle.fill",
                                     color: WebTheme.blue) {
                            showNearbyCommunication = true
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
        .sheet(isPresented: $showNearbyCommunication) {
            NearbyCommunicationView()
        }
        .sheet(isPresented: $showWallpaperSheet) {
            WallpaperSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $showCarWrapSheet) {
            NavStack {
                CarWrapView()
            }
        }
        .sheet(isPresented: $viewModel.showLayoutEditor) {
            LayoutEditorSheet(viewModel: viewModel)
        }
    }

    // MARK: - 刷新车况（顶栏圆形钮 / 下拉刷新，仅重拉数据，不下发指令）

    /// 网页版 refreshStatus()：只重拉一次车况快照，轻量、不占用车机指令队列。
    @MainActor
    private func refreshStatusOnlyWithFeedback() async {
        guard !queryingStatus else { return }
        queryingStatus = true
        defer { queryingStatus = false }

        appState.errorMessage = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            refreshFeedback = RefreshFeedback(text: "正在为你刷新最新车况，请稍候几秒～", kind: .loading)
        }
        await appState.refreshStatus()
        let failure = appState.errorMessage ?? ""
        let result = RefreshFeedback(
            text: failure.isEmpty ? "车况已刷新，油量、续航与门窗状态都是最新数据～" : "车况刷新失败：\(failure)。请检查网络或稍后重试～",
            kind: failure.isEmpty ? .success : .failure
        )
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            refreshFeedback = result
        }
        try? await Task.sleep(nanoseconds: 2_600_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) { refreshFeedback = nil }
    }

    // MARK: - 查询车况：唤醒车机 + 即时反馈（对齐网页版 sendQueryStatus）

    /// 网页版「查询车况」= 下发 UpCarCondition 唤醒车机重新上报，再读回最新位置与车况，
    /// 不是简单刷新本地车辆信息。这里保留「正在查询 → 成功/失败」三段式反馈，
    /// 保证点了有反应，并把网页「车辆位置与状态即将更新」的语义传达出来。
    @MainActor
    private func queryStatusWithFeedback() async {
        guard !queryingStatus else { return }
        queryingStatus = true
        defer { queryingStatus = false }

        withAnimation(.easeInOut(duration: 0.2)) {
            refreshFeedback = RefreshFeedback(text: "正在唤醒车机查询最新车况，车辆位置与状态即将更新～", kind: .loading)
        }

        let outcome = await viewModel.queryVehicleCondition()

        let result = RefreshFeedback(
            text: outcome.ok ? "\(outcome.message) 车况查询已送达～" : "车况查询失败：\(outcome.message)。请确认车辆在线后再试～",
            kind: outcome.ok ? .success : .failure
        )
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            refreshFeedback = result
        }

        try? await Task.sleep(nanoseconds: 3_200_000_000)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            refreshFeedback = nil
        }
    }

    private func feedbackBanner(_ fb: RefreshFeedback) -> some View {
        HStack(spacing: 8) {
            if fb.kind == .loading {
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                Image(systemName: fb.kind == .success
                      ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(fb.kind == .success ? WebTheme.green : WebTheme.amber)
            }
            Text(fb.text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WebTheme.txt)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(WebTheme.card)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
        .padding(.horizontal, 24)
        .accessibilityLabel(fb.text)
    }

    /// 磁贴点击分发
    private func handleTool(_ tool: MoreTool) {
        switch tool {
        case .refreshStatus:
            Task { await queryStatusWithFeedback() }
        case .history:
            viewModel.showHistoryActions = true
        case .messages:
            viewModel.showMessages = true
        case .trips:
            viewModel.showTrips = true
        case .acActivate:
            viewModel.showACQR = true
        case .vehicleStatus:
            // 车况已独立成底部「车况」标签页
            TabRouter.shared.select(.status)
        case .panorama:
            viewModel.showEmbed = .panorama
        case .maintenance:
            TabRouter.shared.select(.maintenance)
        case .wallpaper:
            showWallpaperSheet = true
        case .carWrap:
            showCarWrapSheet = true
        case .customize:
            viewModel.showLayoutEditor = true
        case .whitelist:
            viewModel.showWhitelist = true
        }
    }

    /// 网页版 tool-tile：圆角方块底 + 彩色图标 + 名称
    private func moreToolTile(name: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(color.opacity(0.10))
                        .frame(width: 42, height: 42)
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(color)
                }
                Text(name)
                    .font(.system(size: 9.5))
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(name)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 头部与杂项

    private var updatedTimeText: String {
        guard let date = appState.statusUpdatedAt else { return "--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    private func flagSystemImage(key: String) -> String {
        switch key {
        case "door": return "lock.open.fill"
        case "win": return "wind"
        case "engine": return "flame.fill"
        default: return "checkmark.shield.fill"
        }
    }

    private func flagColor(key: String) -> Color {
        switch key {
        case "door": return WebTheme.amber
        case "win": return WebTheme.blue
        case "engine": return WebTheme.red
        default: return WebTheme.green
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(WebTheme.amber)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(WebTheme.muted)
            Spacer()
            Button {
                appState.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(WebTheme.faint)
            }
        }
        .padding(12)
        .background(WebTheme.amber.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 紧凑型指令按钮（网页版 moreGrid 网格单元）

struct CompactControlButton: View {
    let command: CarCommand
    var isExecuting = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // 1.14.5：无圈圆角贴片——图标 + 文字直接排列，不带圆形底/描边圈
            VStack(spacing: 8) {
                ZStack {
                    if isExecuting {
                        ProgressView()
                            .scaleEffect(0.8)
                            .tint(WebTheme.myth != nil ? WebTheme.blue : iconColor)
                    } else {
                        Image(systemName: command.sfSymbol)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(WebTheme.myth != nil ? WebTheme.blue : iconColor)
                    }
                }
                .frame(height: 26)
                Text(command.displayName)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(WebTheme.txt)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel("\(command.displayName)\(command.isDangerous ? "，高危操作" : "")")
        }
        .buttonStyle(.plain)
        .disabled(isExecuting)
    }

    /// 1.11.8：控车按键改黑/灰（撤销统一绿）；主题下已由渐变+白图标接管
    private var iconColor: Color {
        WebTheme.txt
    }
}

/// 更多控车面板（保留入口，快捷排已含全部指令；此面板作为全量指令备用）
struct MoreControlsSheet: View {
    @ObservedObject var viewModel: DashboardViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                        spacing: 18
                    ) {
                        ForEach(Array(CarCommand.extraCommands.enumerated()), id: \.element) { _, command in
                            CompactControlButton(
                                command: command,
                                isExecuting: viewModel.executingCommand == command
                            ) {
                                viewModel.execute(command)
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .inlineTitle("更多控车")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(WebTheme.blue)
                }
            }
        }
        .compatMediumLargeDetents()
    }
}

// MARK: - 开空调调温弹窗（网页版 acTempModal：16~32°C，默认温度 = 上次使用 > 车机当前设定 > 24）

struct ACTempSheet: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var viewModel: DashboardViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var temp = 24
    @State private var wind = 3
    @State private var initialized = false

    var body: some View {
        ZStack {
            WebConsoleBackground()
            VStack(spacing: 16) {
                Text("开启空调")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                    .padding(.top, 20)

                // 车机当前设定温度（网页版 acTempCarVal）
                Text("车机当前设定温度 \(CarStatus.format(appState.status?.acTempC))°C，可在下方选择目标温度一并下发")
                    .font(.system(size: 11))
                    .foregroundStyle(WebTheme.faint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                // − / 温度 / ＋（网页版 acTempAdjust：16~32 钳制）
                HStack(spacing: 24) {
                    Button {
                        temp = max(16, temp - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(WebTheme.txt)
                            .frame(width: 48, height: 48)
                            .background(WebTheme.card2)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(WebTheme.controlOutline, lineWidth: WebTheme.controlOutlineWidth))
                    }
                    .disabled(temp <= 16)
                    .accessibilityLabel("降低目标温度")

                    Text("\(temp)°C")
                        .font(.system(size: 34, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(WebTheme.txt)
                        .frame(minWidth: 120)
                        .accessibilityLabel("目标温度 \(temp) 摄氏度")

                    Button {
                        temp = min(32, temp + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(WebTheme.txt)
                            .frame(width: 48, height: 48)
                            .background(WebTheme.card2)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(WebTheme.controlOutline, lineWidth: WebTheme.controlOutlineWidth))
                    }
                    .disabled(temp >= 32)
                    .accessibilityLabel("升高目标温度")
                }

                Text("16 ~ 32°C ｜ 部分车型支持预设温度，不支持时空调将按车机设定开启")
                    .font(.system(size: 10))
                    .foregroundStyle(WebTheme.faint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                // 风量 1~5 档（官方 App 原生通道；部分车型不支持时忽略）
                VStack(spacing: 8) {
                    HStack {
                        Image(systemName: "wind")
                            .font(.system(size: 13))
                            .foregroundStyle(WebTheme.faint)
                        Text("风量")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WebTheme.muted)
                        Spacer()
                        Text("\(wind) 档")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WebTheme.blue)
                            .monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { level in
                            Button {
                                wind = level
                            } label: {
                                Text("\(level)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(wind == level ? .white : WebTheme.muted)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(wind == level ? WebTheme.blue : WebTheme.card2)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(WebTheme.border, lineWidth: wind == level ? 0 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("风量 \(level) 档")
                        }
                    }
                }
                .padding(.horizontal, 24)

                Spacer()

                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WebTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(WebTheme.card2)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("取消，不执行")

                    Button {
                        confirm()
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.executingCommand == .openAir {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .tint(.white)
                            }
                            Text("开启空调")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(WebTheme.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.executingCommand != nil)
                    .accessibilityLabel("确认以 \(temp) 摄氏度、\(wind) 档风开启空调")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .onAppear {
            guard !initialized else { return }
            temp = viewModel.defaultACTemp(currentCarTemp: appState.status?.acTempC)
            wind = SharedStore.loadACLastWind() ?? 3
            initialized = true
        }
        .compatOnChange(of: viewModel.executingCommand) { newValue in
            // 指令执行完毕（成功或失败）自动关闭，结果由 toast 提示
            if newValue == nil, initialized {
                dismiss()
            }
        }
    }

    /// 确认：防误触开启时先弹确认框（confirmPending 会带上温度/风量），否则直接下发
    private func confirm() {
        viewModel.confirmACTemp(temp, wind: wind)
        if viewModel.pendingConfirm == nil {
            dismiss()
        }
    }
}
