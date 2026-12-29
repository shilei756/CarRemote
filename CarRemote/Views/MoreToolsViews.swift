import SwiftUI
import CarCore

// 相册选择器 PhotoLibraryPicker 已迁移到独立文件 PhotoLibraryPicker.swift，
// 使用自研 Photos 框架 + UICollectionView 实现（彻底解决 PHPicker 有限权限下点不动的问题）。

/// 把图片等比缩放到最大边不超过 maxSide，再压成 JPEG Data（控制壁纸体积）
func downscaleToJPEG(_ image: UIImage, maxSide: CGFloat = 1280, quality: CGFloat = 0.82) -> Data? {
    let side = max(image.size.width, image.size.height)
    guard side > maxSide else {
        return image.jpegData(compressionQuality: quality)
    }
    let scale = maxSide / side
    let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: newSize))
    }
    return resized.jpegData(compressionQuality: quality)
}

// MARK: - 空调开通扫码（网页版 openAcQrScan / startAcQr / pollAcStatus）

/// 扫码开通空调：展示二维码 → 轮询扫码状态 → 授权成功
struct ACQRScanSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    /// 开通成功回调（供外部刷新剩余天数）
    var onActivated: () -> Void = {}

    @State private var qrImage: UIImage?
    @State private var qrURL: URL?
    @State private var statusText = "正在生成二维码…"
    @State private var statusColor: Color = WebTheme.muted
    @State private var errorText: String?
    @State private var qrId = ""
    @State private var deadline: Date?
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                VStack(spacing: 16) {
                    Text("空调开通（新版）")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(WebTheme.txt)
                    Text("新版空调指令通过长安开放平台下发，需先用「长安汽车」App 扫码授权")
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(WebTheme.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(WebTheme.border, lineWidth: 1)
                            )
                        if let qrImage {
                            Image(uiImage: qrImage)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: 180, height: 180)
                        } else if qrURL != nil {
                            AsyncImage(url: qrURL) { image in
                                image.resizable().interpolation(.none)
                            } placeholder: {
                                ProgressView()
                            }
                            .frame(width: 180, height: 180)
                        } else {
                            ProgressView()
                                .frame(width: 180, height: 180)
                        }
                    }
                    .frame(width: 212, height: 212)

                    Text(statusText)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(statusColor)

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(WebTheme.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    HStack(spacing: 12) {
                        Button("刷新二维码") {
                            start(force: false)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(WebTheme.navGradient)
                        .clipShape(Capsule())

                        if appState.credentials != nil {
                            Button("已开通，去用新版") {
                                dismiss()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WebTheme.blue)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(WebTheme.blue.opacity(0.10))
                            .clipShape(Capsule())
                        }
                    }
                    Spacer()
                }
                .padding(.top, 20)
            }
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(WebTheme.blue)
                }
            }
            .onAppear { start(force: false) }
            .onDisappear { pollTask?.cancel() }
        }
    }

    private func start(force: Bool) {
        guard let credentials = appState.credentials else { return }
        pollTask?.cancel()
        errorText = nil
        statusText = "正在生成二维码…"
        statusColor = WebTheme.muted
        qrImage = nil
        qrURL = nil
        pollTask = Task {
            do {
                let qr = try await ACService.requestQRCode(phone: credentials.phone, force: force)
                if Task.isCancelled { return }
                qrId = qr.id
                deadline = Date().addingTimeInterval(Double(qr.ttl))
                if let data = qr.imageData, let image = UIImage(data: data) {
                    qrImage = image
                } else if let url = qr.imageURL {
                    qrURL = url
                }
                statusText = "请用长安汽车 App 扫码"
                statusColor = WebTheme.txt
                startPolling()
            } catch {
                if Task.isCancelled { return }
                statusText = "生成失败"
                statusColor = WebTheme.red
                errorText = error.localizedDescription
            }
        }
    }

    private func startPolling() {
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                guard !qrId.isEmpty else { continue }
                if let deadline, Date() > deadline {
                    statusText = "二维码已过期"
                    statusColor = WebTheme.red
                    errorText = "请点击「刷新二维码」后重新扫码"
                    return
                }
                do {
                    let status = try await ACService.pollStatus(qrcodeId: qrId)
                    if Task.isCancelled { return }
                    switch status.result {
                    case .unauthorized:
                        statusText = "请用长安汽车 App 扫码"
                        statusColor = WebTheme.txt
                    case .scanned:
                        statusText = "已扫码，请在手机上点「确认授权」"
                        statusColor = WebTheme.amber
                    case .authorized:
                        statusText = "✅ 开通成功！空调已可用"
                        statusColor = WebTheme.green
                        // 保存授权成功返回的新鲜 refresh_token（首次刷新它才有车控权限）
                        if let rt = status.refreshToken, !rt.isEmpty {
                            SharedStore.saveACOpenRefreshToken(rt)
                        }
                        onActivated()
                        return
                    }
                } catch {
                    if Task.isCancelled { return }
                    statusText = "二维码已失效"
                    statusColor = WebTheme.red
                    errorText = error.localizedDescription
                    return
                }
            }
        }
    }
}

// MARK: - 操作历史

struct ControlHistorySheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var records: [ControlActionRecord] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                Group {
                    if isLoading {
                        VStack(spacing: 12) {
                            ProgressView().tint(WebTheme.blue)
                            Text("加载中…").font(.system(size: 13)).foregroundStyle(WebTheme.muted)
                        }
                    } else if let errorText {
                        EmptyStateView(systemImage: "exclamationmark.triangle", title: "加载失败", message: errorText)
                    } else if records.isEmpty {
                        EmptyStateView(systemImage: "clock.arrow.circlepath", title: "暂无操作历史", message: "执行控车指令后会显示在这里")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(records) { record in
                                    SectionCard(sakura: false) {
                                        HStack(alignment: .top, spacing: 10) {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 6) {
                                                    Text(record.cmdDescription)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(WebTheme.txt)
                                                    Text(record.statusText)
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(record.isSuccess ? WebTheme.green : WebTheme.red)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background((record.isSuccess ? WebTheme.green : WebTheme.red).opacity(0.12))
                                                        .clipShape(Capsule())
                                                }
                                                if !record.resultDesc.isEmpty {
                                                    Text(record.resultDesc)
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(WebTheme.muted)
                                                        .lineLimit(2)
                                                }
                                            }
                                            Spacer()
                                            Text(record.createAt)
                                                .font(.system(size: 9.5))
                                                .monospacedDigit()
                                                .foregroundStyle(WebTheme.faint)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .inlineTitle("操作历史")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(WebTheme.blue)
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let credentials = appState.credentials else { return }
        do {
            let (token, updated) = try await AuthService.validAccessToken(for: credentials)
            SharedStore.saveCredentials(updated)
            let cars = try await CarService.fetchCars(accessToken: token)
            guard let car = cars.first else { throw APIError.server("未获取到车辆信息") }
            records = try await HistoryService.controlActions(carId: car.carId, accessToken: token)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - 消息记录

struct MessageHistorySheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var records: [MessageRecord] = []
    @State private var isLoading = true
    @State private var errorText: String?

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                Group {
                    if isLoading {
                        VStack(spacing: 12) {
                            ProgressView().tint(WebTheme.blue)
                            Text("加载中…").font(.system(size: 13)).foregroundStyle(WebTheme.muted)
                        }
                    } else if let errorText {
                        EmptyStateView(systemImage: "exclamationmark.triangle", title: "加载失败", message: errorText)
                    } else if records.isEmpty {
                        EmptyStateView(systemImage: "bubble.left.and.text.bubble.right", title: "暂无消息", message: "近 30 天的车辆消息会显示在这里")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(records) { record in
                                    SectionCard(sakura: false) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(record.msgTime)
                                                .font(.system(size: 9.5))
                                                .monospacedDigit()
                                                .foregroundStyle(WebTheme.faint)
                                            Text(record.msgContent)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(WebTheme.txt)
                                            if !record.typeName.isEmpty {
                                                Text(record.typeName)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(WebTheme.muted)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .inlineTitle("消息记录")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(WebTheme.blue)
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let credentials = appState.credentials else { return }
        do {
            let (token, updated) = try await AuthService.validAccessToken(for: credentials)
            SharedStore.saveCredentials(updated)
            let cars = try await CarService.fetchCars(accessToken: token)
            guard let car = cars.first else { throw APIError.server("未获取到车辆信息") }
            records = try await HistoryService.messages(carId: car.carId, accessToken: token)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - 我的行程

struct TripHistorySheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var records: [TripRecord] = []
    @State private var isLoading = true
    @State private var errorText: String?
    /// 1.17.0：当前要回放的行程
    @State private var replayRecord: TripRecord?

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                Group {
                    if isLoading {
                        VStack(spacing: 12) {
                            ProgressView().tint(WebTheme.blue)
                            Text("加载中…").font(.system(size: 13)).foregroundStyle(WebTheme.muted)
                        }
                    } else if let errorText {
                        EmptyStateView(systemImage: "exclamationmark.triangle", title: "加载失败", message: errorText)
                    } else if records.isEmpty {
                        EmptyStateView(systemImage: "road.lanes", title: "暂无行程", message: "近 30 天的行程会显示在这里")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(records) { record in
                                    SectionCard(sakura: false) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Text(record.startTime)
                                                    .font(.system(size: 11))
                                                    .monospacedDigit()
                                                    .foregroundStyle(WebTheme.muted)
                                                Image(systemName: "arrow.right")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(WebTheme.faint)
                                                Text(record.endTime)
                                                    .font(.system(size: 11))
                                                    .monospacedDigit()
                                                    .foregroundStyle(WebTheme.muted)
                                            }
                                            HStack(spacing: 5) {
                                                Circle().fill(WebTheme.green).frame(width: 6, height: 6)
                                                Text(record.startAddress)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(WebTheme.txt)
                                                    .lineLimit(1)
                                            }
                                            HStack(spacing: 5) {
                                                Circle().fill(WebTheme.red).frame(width: 6, height: 6)
                                                Text(record.endAddress)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(WebTheme.txt)
                                                    .lineLimit(1)
                                            }
                                            HStack(spacing: 12) {
                                                tripStat(title: "里程", value: record.mileage.map { CarStatus.format($0) + " km" } ?? "--")
                                                tripStat(title: "耗时", value: record.spendTime.map { CarStatus.format($0) + " 分" } ?? "--")
                                                tripStat(title: "均速", value: record.avgSpeed.map { CarStatus.format($0) + " km/h" } ?? "--")
                                                tripStat(title: "油耗", value: record.oil.map { CarStatus.format($0) + " L" } ?? "--")
                                            }
                                            // 1.17.1：每条行程都给「查看轨迹」入口（无逐点轨迹时用起终点定位）
                                            Button {
                                                replayRecord = record
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: "map.fill")
                                                    Text("查看轨迹")
                                                    Spacer()
                                                    if record.hasTrack {
                                                        Text("\(record.points.count) 个点")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(WebTheme.faint)
                                                    } else {
                                                        Text("起终点定位")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(WebTheme.faint)
                                                    }
                                                    Image(systemName: "chevron.right")
                                                        .font(.system(size: 10))
                                                }
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(WebTheme.blue)
                                                .padding(.top, 6)
                                            }
                                            .accessibilityLabel("查看行程轨迹回放")
                                            Divider().background(WebTheme.border)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .inlineTitle("我的行程")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(WebTheme.blue)
                }
            }
            .task {
                // 1.18.0：用户主动进入「我的行程」→ 上下文触发后台定位授权，
                // 之后关闭软件也能记录真实轨迹（只记时速>10km的点）。
                if GpsTrackRecorder.isEnabled {
                    GpsTrackRecorder.shared.requestBackgroundPermission()
                    GpsTrackRecorder.shared.startMonitoringIfNeeded()
                }
                await load()
            }
            .sheet(item: $replayRecord) { rec in
                TrackReplayView(record: rec)
            }
        }
    }

    private func tripStat(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(WebTheme.faint)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(WebTheme.txt)
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        guard let credentials = appState.credentials else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let end = formatter.string(from: Date())
        let start = formatter.string(from: Date().addingTimeInterval(-29 * 24 * 3600))
        do {
            let (token, updated) = try await AuthService.validAccessToken(for: credentials)
            SharedStore.saveCredentials(updated)
            let cars = try await CarService.fetchCars(accessToken: token)
            guard let car = cars.first else { throw APIError.server("未获取到车辆信息") }
            let remote = try await HistoryService.trips(carId: car.carId, accessToken: token, startDate: start, endDate: end)

            // 1.17.0：合并手机 GPS 兜底行程（仅保留车联网无轨迹的新增段）
            let local = SharedStore.loadGpsTracks()
            var merged = remote
            for g in local {
                // 若已有时间相近且带轨迹的车联网行程，则不重复加入
                let duplicate = remote.contains { r in
                    r.hasTrack && r.startTime.prefix(16) == g.startTime.prefix(16)
                }
                if !duplicate {
                    merged.append(TripRecord(
                        drivingHistoryId: "gps-\(g.id)",
                        startTime: g.startTime, endTime: g.endTime,
                        startAddress: g.startAddress, endAddress: g.endAddress,
                        mileage: g.mileageKm, spendTime: nil, avgSpeed: nil,
                        oil: nil, points: g.points,
                        startCoordinate: g.points.first, endCoordinate: g.points.last
                    ))
                }
            }
            records = merged.sorted { $0.startTime > $1.startTime }
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - 车辆状态 / 360全景（内嵌网页版页面）

struct EmbedWebSheet: View {
    let key: String
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                if let url = embedURL {
                    WebViewBridge(url: url)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    EmptyStateView(systemImage: "globe", title: "暂不可用", message: "请先登录后重试")
                }
            }
            .inlineTitle(key == "vehicle_status" ? "车辆状态" : "360全景")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { dismiss() }.foregroundStyle(WebTheme.blue)
                }
            }
        }
    }

    /// 与网页版 credQuery 一致：phone + ref_token + pin + embed=1
    private var embedURL: URL? {
        guard let credentials = appState.credentials else { return nil }
        var components = URLComponents(string: APIConfig.siteBaseURL + "/" + key)
        components?.queryItems = [
            URLQueryItem(name: "phone", value: credentials.phone),
            URLQueryItem(name: "ref_token", value: credentials.refToken),
            URLQueryItem(name: "pin", value: credentials.pin),
            URLQueryItem(name: "embed", value: "1")
        ]
        return components?.url
    }
}

// MARK: - 背景壁纸

struct WallpaperSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    /// true = 由「我的」页 NavigationLink 推入（不自带 NavStack、点选即时保存）
    var isPushed = false
    @State private var sakuraEnabled = SharedStore.loadSakuraEnabled()
    /// 神兽主题授权（网页版 /myth/check）
    @State private var mythAllowed = false
    @State private var mythChecked = false
    /// 自定义壁纸选择
    @State private var showImagePicker = false
    @State private var hasCustomWallpaper: Bool = SharedStore.loadCustomWallpaper() != nil
    /// 1.30.0 动态视频壁纸
    @State private var showVideoPicker = false
    @State private var hasVideoWallpaper: Bool = SharedStore.loadWallpaperMode() == "video"
    @State private var videoThumbnail: UIImage? = SharedStore.videoWallpaperThumbnail()
    @State private var tileOpacityMode: String = SharedStore.loadTileOpacityMode()
    @State private var videoError: String?

    /// 当前神兽主题（AppState 持久化发布属性，变化时整树换色）
    private var myth: MythTheme? {
        get { appState.mythTheme }
        nonmutating set { appState.mythTheme = newValue }
    }

    var body: some View {
        Group {
            if isPushed {
                // 1.18.2：壁纸改为 .background 挂载，不参与 ZStack 布局计算，
                // 老版本存下的大图不会再把这个页面撑开。
                ScrollView { options }
                    .background { WebConsoleBackground() }
            } else {
                NavStack {
                    ScrollView { options }
                        .background { WebConsoleBackground() }
                    .inlineTitle("背景壁纸")
                    .toolbar {
                        ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                            Button("完成") {
                                SharedStore.saveSakuraEnabled(sakuraEnabled)
                                dismiss()
                            }
                            .foregroundStyle(WebTheme.blue)
                        }
                    }
                }
            }
        }
        .task {
            // 网页版 mythEntry：服务端授权判定后才显示「神兽」主题区；
            // 1.11.2 酷炫科技主题对所有用户开放，不依赖此处授权。
            guard !mythChecked, let phone = appState.credentials?.phone else { return }
            mythChecked = true
            let access = await MythService.check(phone: phone)
            mythAllowed = access.allowed
        }
        // 1.18.3：相册改为 fullScreenCover 全屏呈现。
        // 壁纸页本身是 .sheet 弹出的，之前这里再用 .sheet 弹 PHPicker 会形成
        // sheet-on-sheet，系统把相册降级为半屏卡片、手势被外层劫持 → 点不动滑不动。
        .fullScreenCover(isPresented: $showImagePicker) {
            PhotoLibraryPicker(
                onPick: { image in
                    if let data = downscaleToJPEG(image) {
                        SharedStore.saveCustomWallpaper(data)
                        SharedStore.saveWallpaperMode("image")
                        hasCustomWallpaper = true
                        hasVideoWallpaper = false
                        SharedStore.deleteVideoWallpaper()
                    }
                },
                onCancel: { },
                onDismiss: { showImagePicker = false }
            )
            .background(WebTheme.bg0.ignoresSafeArea())
        }
        // 1.30.0：动态视频壁纸同样全屏呈现，避免嵌套 sheet 导致手势被劫持
        .fullScreenCover(isPresented: $showVideoPicker) {
                VideoWallpaperPicker(
                    onPicked: { url in
                        if url == nil {
                            videoError = "视频超过 80MB 或读取失败，已保留原壁纸"
                        } else {
                            videoError = nil
                            hasVideoWallpaper = true
                            videoThumbnail = SharedStore.videoWallpaperThumbnail()
                            hasCustomWallpaper = false
                        }
                    },
                    onDismiss: { showVideoPicker = false }
                )
                .background(WebTheme.bg0.ignoresSafeArea())
            }
    }

    /// 壁纸选项（push 模式下点选即时保存）
    private var options: some View {
        VStack(spacing: 14) {
            wallpaperOption(
                title: "樱花飘落",
                subtitle: "卡片顶部花瓣缓缓飘落（网页版默认）",
                symbol: "snowflake",
                selected: sakuraEnabled && !hasCustomWallpaper && !hasVideoWallpaper
            ) {
                sakuraEnabled = true
                SharedStore.saveCustomWallpaper(nil)
                SharedStore.deleteVideoWallpaper()
                hasCustomWallpaper = false
                hasVideoWallpaper = false
                if isPushed { SharedStore.saveSakuraEnabled(true) }
            }
            wallpaperOption(
                title: "纯净背景",
                subtitle: "仅保留浅色背景与光晕，无花瓣动画",
                symbol: "circle",
                selected: !sakuraEnabled && !hasCustomWallpaper && !hasVideoWallpaper
            ) {
                sakuraEnabled = false
                SharedStore.saveCustomWallpaper(nil)
                SharedStore.deleteVideoWallpaper()
                hasCustomWallpaper = false
                hasVideoWallpaper = false
                if isPushed { SharedStore.saveSakuraEnabled(false) }
            }
            // 自定义图片：从相册上传作为背景
            wallpaperOption(
                title: "自定义图片",
                subtitle: "从相册选择一张图作为背景（适配液态玻璃控车栏）",
                symbol: "photo.on.rectangle.angled",
                selected: hasCustomWallpaper && !hasVideoWallpaper
            ) {
                showImagePicker = true
            }
            // 1.30.0 动态视频壁纸：全屏铺满、静音循环、夜间自动收起
            wallpaperOption(
                title: "动态视频",
                subtitle: hasVideoWallpaper ? "已启用 · 全屏铺满静音循环，长按移除" : "从相册选一段视频（≤80MB）作全屏动态壁纸",
                symbol: "film.stack",
                selected: hasVideoWallpaper,
                thumbnail: videoThumbnail
            ) {
                showVideoPicker = true
            }
            .contextMenu {
                if hasVideoWallpaper {
                    Button(role: .destructive) {
                        SharedStore.deleteVideoWallpaper()
                        hasVideoWallpaper = false
                        videoThumbnail = nil
                        videoError = nil
                        SharedStore.saveWallpaperMode("preset")
                    } label: {
                        Label("移除动态视频壁纸", systemImage: "trash")
                    }
                }
            }
            if let videoError {
                Text(videoError)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WebTheme.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasVideoWallpaper {
                // 1.30.0 贴片透明度三档：对齐安卓 255 / 36 / 8
                VStack(alignment: .leading, spacing: 8) {
                    Text("贴片透明度")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WebTheme.muted)
                    HStack(spacing: 8) {
                        ForEach(Array([
                            ("solid", "实心"), ("semi", "半透"), ("transparent", "极透")
                        ].enumerated()), id: \.offset) { _, item in
                            let key = item.0
                            let label = item.1
                            Button {
                                tileOpacityMode = key
                                SharedStore.saveTileOpacityMode(key)
                            } label: {
                                Text(label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(tileOpacityMode == key ? WebTheme.txt : WebTheme.muted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(tileOpacityMode == key ? WebTheme.card2 : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(tileOpacityMode == key ? WebTheme.blue : WebTheme.border,
                                                          lineWidth: tileOpacityMode == key ? 1.5 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(12)
                .background(WebTheme.card2)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if hasCustomWallpaper {
                Button {
                    SharedStore.saveCustomWallpaper(nil)
                    SharedStore.saveWallpaperMode("preset")
                    hasCustomWallpaper = false
                } label: {
                    HStack {
                        Spacer()
                        Text("移除自定义壁纸")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WebTheme.red)
                        Spacer()
                    }
                    .padding(.vertical, 11)
                    .background(WebTheme.card2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(WebTheme.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            // 1.11.2 QQ 式酷炫主题：所有正式版用户可用，不受神兽白名单限制
            techSection
            // 1.14.6 漫画主题：全局页面 + 3D 车模一起变，所有用户可用
            comicSection
            if mythAllowed {
                mythSection
            }
            Spacer(minLength: 32)
        }
        .padding(16)
    }

    /// 神兽主题区（网页版 mythPage：四张主题卡 + 恢复经典默认）
    private var mythSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WebTheme.blue)
                Text("神兽主题")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Text("整套界面换装")
                    .font(.system(size: 10))
                    .foregroundStyle(WebTheme.faint)
            }
            Text("背景、卡片、按键、图标、顶底栏全部随神兽换色（网页版同款）")
                .font(.system(size: 10.5))
                .foregroundStyle(WebTheme.muted)

            ForEach(MythTheme.allCases.filter { !$0.isTech }, id: \.self) { theme in
                mythOption(theme)
            }
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - 1.11.2 QQ 式酷炫主题（所有用户可用）

    private var techThemes: [MythTheme] { [.neon, .aurora, .cyber] }

    private var techSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x00e5ff))
                Text("酷炫主题")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Text("QQ 式 · 全局换肤")
                    .font(.system(size: 10))
                    .foregroundStyle(WebTheme.faint)
            }
            Text("第一款霓虹科技最酷炫：背景、卡片、按键、图标、底栏与系统控件一起变")
                .font(.system(size: 10.5))
                .foregroundStyle(WebTheme.muted)
            Text("深色主题需到「我的 → 主题模式」选夜间，系统控件才会一起变黑")
                .font(.system(size: 9.5))
                .foregroundStyle(WebTheme.faint)

            ForEach(techThemes, id: \.self) { theme in
                techOption(theme)
            }

            Button {
                myth = nil
            } label: {
                HStack {
                    Spacer()
                    Text("恢复经典默认")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WebTheme.muted)
                    Spacer()
                }
                .padding(.vertical, 11)
                .background(WebTheme.card2)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(WebTheme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .glassCard()
    }

    // MARK: - 1.14.6 漫画主题（全局含 3D 车模，所有用户可用）

    private var comicSection: some View {
        let selected = myth == .comic
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { myth = selected ? nil : .comic }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color(hex: 0xfff6cc), Color(hex: 0xffe066), Color(hex: 0xe63329)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    // 漫画网点装饰
                    ComicDots()
                        .opacity(0.35)
                    Text("MANGA")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .italic()
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                }
                .frame(width: 54, height: 54)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(hex: 0x1a1a1a), lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("漫画主题")
                            .font(.system(size: 14, weight: .black))
                            .foregroundStyle(WebTheme.txt)
                        if selected {
                            Text("使用中")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Color(hex: 0xe63329).opacity(0.16))
                                .foregroundStyle(Color(hex: 0xe63329))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                    Text("热血·黑白漫画家")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xe63329))
                    Text("亮黄网点底、粗黑描边、漫画红按钮，连 3D 车模一起变漫画风")
                        .font(.system(size: 9.5))
                        .foregroundStyle(WebTheme.faint)
                        .lineLimit(2)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(hex: 0xe63329))
                }
            }
            .padding(10)
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Color(hex: 0xe63329) : WebTheme.border, lineWidth: selected ? 2.5 : 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    /// 单个科技主题卡：预览渐变 + 发光符号，选中态整卡描边发光
    private func techOption(_ theme: MythTheme) -> some View {
        let selected = myth == theme
        let main = Color(hex: theme.mainHex)
        let gold = Color(hex: theme.goldHex)
        let symbol: String = {
            switch theme {
            case .neon: return "bolt.fill"
            case .aurora: return "sparkles"
            case .cyber: return "gearshape.2.fill"
            default: return "star.fill"
            }
        }()
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { myth = theme }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(
                            colors: theme.previewHexes.map { Color(hex: $0) },
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: main, radius: 8)
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(theme.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(WebTheme.txt)
                        if selected {
                            Text("使用中")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(main.opacity(0.16))
                                .foregroundStyle(main)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                    Text(theme.subtitle)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(main)
                    Text(theme.desc)
                        .font(.system(size: 9.5))
                        .foregroundStyle(WebTheme.faint)
                        .lineLimit(2)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(main)
                }
            }
            .padding(10)
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [main, gold],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: selected ? 2 : 0.6
                    )
            )
        }
        .buttonStyle(.plain)
    }

    /// 单个神兽主题卡（网页版 mythList 行）
    private func mythOption(_ theme: MythTheme) -> some View {
        let selected = myth == theme
        return Button {
            myth = theme
        } label: {
            HStack(spacing: 12) {
                // 渐变预览块 + 神兽图标
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: theme.previewHexes.map { Color(hex: $0) },
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(theme.imageName)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                        .opacity(0.85)
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(theme.name)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(WebTheme.txt)
                        if selected {
                            Text("使用中")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(WebTheme.green.opacity(0.12))
                                .foregroundStyle(WebTheme.green)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                    Text(theme.subtitle)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(hex: theme.mainHex))
                    Text(theme.desc)
                        .font(.system(size: 9.5))
                        .foregroundStyle(WebTheme.faint)
                        .lineLimit(2)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(hex: theme.mainHex))
                }
            }
            .padding(10)
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? Color(hex: theme.mainHex) : WebTheme.border, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func wallpaperOption(title: String, subtitle: String, symbol: String, selected: Bool,
                                 thumbnail: UIImage? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? WebTheme.blue : WebTheme.border, lineWidth: selected ? 1.5 : 1)
                        )
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(selected ? WebTheme.blue : WebTheme.muted)
                        .frame(width: 40, height: 40)
                        .background((selected ? WebTheme.blue : WebTheme.muted).opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WebTheme.txt)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(WebTheme.muted)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(WebTheme.blue)
                }
            }
            .padding(14)
            .glassCard()
        }
        .buttonStyle(.plain)
    }
}
