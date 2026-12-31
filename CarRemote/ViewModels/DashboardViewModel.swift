import SwiftUI
import CarCore
import UIKit
import WidgetKit

/// 仪表盘视图模型：车况刷新 + 控车指令执行（含防误触二次确认）
@MainActor
final class DashboardViewModel: ObservableObject {

    @Published var executingCommand: CarCommand?
    @Published var pendingConfirm: CarCommand?
    @Published var toast: String?
    @Published var showMoreControls = false

    // 位置
    @Published var locationInfo: CarLocationInfo?
    @Published var isLoadingLocation = false

    // 空调
    @Published var acMode: ACMode
    /// 空调居中弹窗三选一通道（官方直连 / 开放免扫码 / 新版调温度）
    @Published var acChannel: ACChannel
    @Published var showACQR = false
    /// 空调开通剩余天数（nil = 未开通或查询失败，界面隐藏）
    @Published var acRemainingDays: Int?
    /// 开空调调温弹窗（兼容旧调用；主界面已改用居中弹窗 showACCenter）
    @Published var showACTempModal = false
    /// 空调居中弹窗（官方 / 开放免扫码 / 新版调温度 三选一）
    @Published var showACCenter = false
    /// 居中弹窗是否由「关空调」入口唤起（决定默认选中「关闭」还是「开启」）
    @Published var acCenterStartsClosed = false
    /// 防误触确认待执行的开空调目标温度（调温弹窗确认后仍需二次确认时携带）
    @Published var pendingTemp: Int?
    /// 防误触确认待执行的开空调目标风量（1~5 档）
    @Published var pendingWind: Int?
    /// 防误触确认待执行的空调通道（居中弹窗选定）
    @Published var pendingChannel: ACChannel?

    // 更多功能面板
    @Published var showHistoryActions = false
    @Published var showMessages = false
    @Published var showTrips = false
    @Published var showEmbed: EmbedTarget?   // "vehicle_status" / "panorama"
    @Published var showWhitelist = false
    /// 车辆位置详情弹窗（点击位置入口才查询并弹出）
    @Published var showLocationDetail = false

    private weak var appState: AppState?

    init(appState: AppState) {
        self.appState = appState
        acMode = SharedStore.loadACMode()
        acChannel = SharedStore.loadACChannel()
    }

    var settings: AppSettings {
        SharedStore.loadSettings()
    }

    // MARK: - 指令执行

    /// 点击控车按钮：新版链路开空调先弹调温窗（网页版 openAcTempModal），
    /// 高危操作先弹防误触确认。
    /// 1.10.0：取消闭锁方式选择层——「闭锁」直接下发普通锁车，
    ///「一键闭锁」作为快捷栏独立按钮直接下发组合指令（LockDoor → 4.5s → CloseWindow）。
    func execute(_ command: CarCommand) {
        // 开/关空调统一弹居中控制台（官方 / 开放免扫码 / 新版调温度 三选一）
        if command == .openAir || command == .closeAir {
            acCenterStartsClosed = (command == .closeAir)
            showACCenter = true
            return
        }
        if settings.needsConfirm(command: command) {
            pendingConfirm = command
            return
        }
        run(command)
    }

    func confirmPending() {
        guard let command = pendingConfirm else { return }
        pendingConfirm = nil
        let temp = pendingTemp
        let wind = pendingWind
        let channel = pendingChannel
        pendingTemp = nil
        pendingWind = nil
        pendingChannel = nil
        run(command, temperature: temp, windLevel: wind, channel: channel)
    }

    func cancelPending() {
        pendingConfirm = nil
        pendingTemp = nil
        pendingWind = nil
        pendingChannel = nil
    }

    /// 调温弹窗默认温度（网页版优先级）：上次使用 > 车机当前设定 > 24
    func defaultACTemp(currentCarTemp: Double?) -> Int {
        if let saved = SharedStore.loadACLastTemp() { return saved }
        if let currentCarTemp, currentCarTemp >= 10, currentCarTemp <= 40 {
            return Int(currentCarTemp.rounded())
        }
        return 24
    }

    /// 调温弹窗「开启空调」：记住温度/风量 →（开了防误触则先确认）→ 随指令下发
    /// （旧入口兼容：走当前选中的通道；居中弹窗请用 confirmACCenter）
    func confirmACTemp(_ temp: Int, wind: Int? = nil) {
        confirmACCenter(.openAir, channel: acChannel, temperature: temp, wind: wind)
    }

    /// 居中弹窗确认：选择通道 + 开/关 → 记住选择 →（开了防误触则先确认）→ 按通道下发
    func confirmACCenter(
        _ command: CarCommand, channel: ACChannel,
        temperature: Int?, wind: Int?
    ) {
        SharedStore.saveACChannel(channel)
        SharedStore.saveACMode(channel == .official ? .official : .new)
        acChannel = channel
        if let temperature { SharedStore.saveACLastTemp(temperature) }
        if let wind { SharedStore.saveACLastWind(wind) }
        if settings.needsConfirm(command: command) {
            pendingConfirm = command
            pendingTemp = temperature
            pendingWind = wind
            pendingChannel = channel
            return
        }
        run(command, temperature: temperature, windLevel: wind, channel: channel)
    }

    private func run(
        _ command: CarCommand, temperature: Int? = nil,
        windLevel: Int? = nil, channel: ACChannel? = nil
    ) {
        guard let appState, let credentials = appState.credentials else {
            // 1.36.0：以前这里静默 return，用户点按钮像「没反应」；
            // 现在给出明确提示并记录，便于定位是登录态丢失还是指令下发失败。
            SharedStore.appendControlLog("\(command.rawValue) 未执行：登录凭据为空")
            toast = "❌ 未登录或登录已失效，请在「我的」重新登录后再试一次～"
            return
        }
        executingCommand = command
        let channel = channel ?? SharedStore.loadACChannel()
        SharedStore.appendControlLog(
            "\(command.rawValue) 开始：token=\(credentials.hasValidAccessToken ? "有" : "无") 通道=\(channel.rawValue) iOS=\(UIDevice.current.systemVersion)"
        )
        // v3.3.1：下发即给「语音 + 文字」执行中反馈，不再静默等待
        toast = "正在执行「\(command.displayName)」指令，车机响应需要几秒钟，请稍候～"
        Task {
            defer { executingCommand = nil }
            do {
                let result: CommandResult
                if command == .openAir || command == .closeAir {
                    // 空调：按用户所选通道三选一下发
                    result = try await runAirConditioning(
                        command: command, credentials: credentials,
                        temperature: temperature, windLevel: windLevel, channel: channel
                    )
                } else {
                    // 其余指令：直连长安链路
                    result = try await CarService.execute(command: command, credentials: credentials)
                }
                SharedStore.appendControlLog(
                    "\(command.rawValue) 返回 ok=\(result.ok) msg=\(result.message)"
                )
                toast = toastText(command: command, result: result, temperature: temperature, windLevel: windLevel, channel: channel)
                WidgetCenter.shared.reloadAllTimelines()
                if result.ok {
                    await appState.refreshStatus()
                }
            } catch {
                SharedStore.appendControlLog("\(command.rawValue) 异常：\(error.localizedDescription)")
                toast = "❌ 「\(command.displayName)」执行失败：\(error.localizedDescription)。请确认网络与登录状态，或稍后再试一次～"
            }
        }
    }

    /// 空调三通道（1.15.4 修正）。
    /// 关键事实（由网站后端 cakoche-shortcut-bridge/server.js 与真车实测确认）：
    ///   · 真正把「温度」调成功的，一直是开放平台 openAir + mapArgsJson={temperature}；
    ///   · 原生 v1（RSA 控车码）从未成功，服务端恒报 -1000「密钥已过期」；
    ///   · 以前「新版」之所以成功，是因为原生失败后自动兜底到了开放平台。
    /// 1.15.2 把新版改成严格走原生、去掉兜底 → 于是直接看到 -1000。
    /// 修正：`.native` / `.open` 都走已验证成功的开放平台调温链路；
    ///       原生 v1 仅在开放平台彻底失败时作为兜底尝试（有控车码才试）。
    /// - `.official` 官方直连：v3 performAction，temperature 写死 "0"，仅开关；
    /// - `.open` / `.native`：开放平台 openAir（mapArgsJson 带 temperature），真能调温。
    private func runAirConditioning(
        command: CarCommand, credentials: Credentials,
        temperature: Int?, windLevel: Int?, channel: ACChannel
    ) async throws -> CommandResult {
        switch channel {
        case .official:
            // 官方直连：performAction 的 temperature 写死 "0"，仅支持开关
            return try await CarService.execute(command: command, credentials: credentials)

        case .open, .native:
            // 主路径：开放平台调温（网站/真车实测成功，不报 -1000）
            let openResult = try await ACService.executeOfficial(
                command: command, credentials: credentials,
                temperature: (command == .openAir) ? temperature : nil
            )
            if openResult.ok { return openResult }
            // 兜底：仅「新版」且配了控车码时，再试原生 v1（多数情况仍 -1000，保留兼容）
            if channel == .native, NativeControlService.isAvailable(credentials: credentials) {
                if command == .openAir {
                    let native = try? await NativeControlService.openAir(
                        credentials: credentials,
                        params: .init(temperature: temperature, windLevel: windLevel)
                    )
                    if let native, native.ok { return native }
                } else {
                    let native = try? await NativeControlService.closeAir(credentials: credentials)
                    if let native, native.ok { return native }
                }
            }
            return openResult
        }
    }

    /// v3.3.1：所有指令结果均做「语音 + 文字」丰富播报，失败原文完整保留并附建议。
    private func toastText(
        command: CarCommand, result: CommandResult,
        temperature: Int? = nil, windLevel: Int? = nil, channel: ACChannel? = nil
    ) -> String {
        let routeName: String
        switch channel {
        case .official: routeName = "官方直连"
        case .open:     routeName = "开放平台"
        case .native:   routeName = "原生通道"
        case nil:       routeName = ""
        }
        let route = routeName.isEmpty ? "" : "[\(routeName)] "

        if result.ok {
            if command == .oneKeyLock {
                return "✅ 执行成功：\(result.message)。已为你一键锁好车门并关闭车窗，出行更安心～"
            }
            if command == .openAir {
                var detail: [String] = []
                if let temperature { detail.append("设定 \(temperature) 摄氏度") }
                if let windLevel { detail.append("\(windLevel) 档风") }
                let suffix = detail.isEmpty ? "" : "，\(detail.joined(separator: "、"))"
                return "✅ \(route)开启空调指令已发送执行成功\(suffix)，车机正在响应，稍后车内就会凉快起来～"
            }
            if command == .closeAir {
                return "✅ \(route)关闭空调指令已发送执行成功，车机正在响应～"
            }
            let hint: String
            switch command {
            case .unlockDoor:      hint = "请留意车辆灯光或解锁提示音"
            case .lockDoor:        hint = "请确认车门已落锁"
            case .openEngine:      hint = "发动机即将启动，请注意周边安全"
            case .closeEngine:     hint = "车辆将逐步熄火断电"
            case .remoteSearchCar: hint = "车辆会闪灯鸣笛，方便你定位"
            case .flashLight:      hint = "车灯正在闪烁提示"
            case .whistle:         hint = "车辆会鸣笛回应你"
            case .openWindow:      hint = "请留意车窗升降，注意安全"
            case .closeWindow, .windowSlit, .closeDormer, .skyWindowLiftUp:
                                   hint = "车窗天窗正在调整，请注意周围"
            default:               hint = "车机正在响应，请稍候片刻"
            }
            return "✅ 「\(command.displayName)」指令已发送执行成功，\(hint)～"
        }
        if command == .oneKeyLock {
            return "❌ 一键锁车执行失败：\(result.message)。建议检查车机是否在线，或稍后重试～"
        }
        return "❌ 「\(command.displayName)」执行失败：\(result.message)。建议确认车辆在线或网络正常后再试一次～"
    }

    // MARK: - 空调模式

    func setACMode(_ mode: ACMode) {
        acMode = mode
        SharedStore.saveACMode(mode)
        if mode == .new {
            // 切到新版时刷新一次开通剩余天数
            Task { await loadACRemainingDays() }
        }
    }

    /// 查询空调开通剩余天数（新版链路专用）
    func loadACRemainingDays() async {
        guard let appState, let credentials = appState.credentials else { return }
        acRemainingDays = await ACService.activationRemainingDays(credentials: credentials)
    }

    // MARK: - 查询车况（对齐网页版 sendQueryStatus：唤醒车机上报最新数据）

    /// 「查询车况」不是简单刷新已缓存的车辆信息，而是下发 UpCarCondition
    /// 唤醒车机重新上报，随后主动读取车辆位置与最新车况（网页版
    /// sendQueryStatus → autoRefreshAfterCmd + loadLocationCard 的等价实现）。
    /// 返回 (是否成功, 反馈文案)，由界面即时展示。
    func queryVehicleCondition() async -> (ok: Bool, message: String) {
        guard let appState, let credentials = appState.credentials else {
            return (false, "未登录，请先登录后再查询")
        }
        do {
            // PIN 校验 → 安全公钥 → 站内加密代理 → execute，链路与网页版完全一致
            let result = try await CarService.performAction(
                action: "UpCarCondition", credentials: credentials
            )
            guard result.ok else {
                return (false, result.message)
            }
            // 唤醒已送达：立即读取一次最新车辆位置，并弹出详情把读回的
            // 地址 / 定位时间 / 经纬度 / 车速直接呈现给「查询车况」的用户
            loadLocation()
            showLocationDetail = true
            // 车机上报存在延迟，按网页版 2 / 8 / 15 秒节奏补刷车况与位置
            Task { [weak self] in
                for delay: UInt64 in [2, 6, 7] {
                    try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                    await self?.appState?.refreshStatus()
                    self?.loadLocation()
                }
            }
            return (true, "车况查询已发送，车辆位置与状态即将更新")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: - 车辆位置

    /// 点击位置入口：查询一次并弹出详情（对齐网页版「点定位 → 弹详情」）
    func queryLocation() {
        loadLocation()
        showLocationDetail = true
    }

    func loadLocation() {
        guard let appState, let credentials = appState.credentials else { return }
        isLoadingLocation = true
        Task {
            defer { isLoadingLocation = false }
            do {
                let (token, updated) = try await AuthService.validAccessToken(for: credentials)
                SharedStore.saveCredentials(updated)
                let cars = try await CarService.fetchCars(accessToken: token)
                guard let car = cars.first else { return }
                locationInfo = try await CarService.fetchLocation(carId: car.carId, accessToken: token)
            } catch {
                // 位置失败静默：保留经纬度兜底展示
            }
        }
    }

    // MARK: - 设置联动

    func toggleConfirm(command: CarCommand) {
        var settings = SharedStore.loadSettings()
        settings.toggleConfirm(command: command)
        SharedStore.saveSettings(settings)
        objectWillChange.send()
    }

    /// 自定义布局弹窗
    @Published var showLayoutEditor = false

    /// 保存自定义布局（控车按钮顺序 + 更多功能磁贴顺序 + 隐藏项），并立即刷新小组件
    func saveLayout(quick: [CarCommand], more: [CarCommand], tools: [MoreTool],
                    hiddenQuick: Set<String>, hiddenMore: Set<String>, hiddenTools: Set<String>) {
        var settings = SharedStore.loadSettings()
        settings.quickCommands = quick.map { $0.rawValue }
        settings.moreCommands = more.map { $0.rawValue }
        settings.moreTools = tools.map { $0.rawValue }
        settings.hiddenQuickCommands = hiddenQuick
        settings.hiddenMoreCommands = hiddenMore
        settings.hiddenTools = hiddenTools
        SharedStore.saveSettings(settings)
        // 布局随车况快照一起共享（重签环境下独立通道可能失效）
        if let status = appState?.status {
            SharedStore.saveStatusSnapshot(StatusSnapshot(
                carName: appState?.carName ?? "我的爱车",
                status: status,
                widgetCommands: settings.widgetCommands
            ))
        }
        WidgetCenter.shared.reloadAllTimelines()
        objectWillChange.send()
    }

    /// 恢复默认布局（同时清除所有隐藏项，回到出厂全部可见）
    func resetLayout() {
        var settings = SharedStore.loadSettings()
        settings.quickCommands = CarCommand.primaryCommands.map { $0.rawValue }
        settings.moreCommands = CarCommand.extraCommands.map { $0.rawValue }
        settings.moreTools = MoreTool.defaultOrder.map { $0.rawValue }
        settings.showAllFeatures()
        SharedStore.saveSettings(settings)
        objectWillChange.send()
    }

    // MARK: - 导航到车（优先拉起高德 App，未安装回退网页版）

    func navigateToCar() {
        guard let status = appState?.status, let location = status.location else { return }
        let name = locationInfo?.address ?? "车辆位置"
        let lat = location.latitude
        let lon = location.longitude
        // 高德 App 导航 Scheme（iosamap://）：直接拉起 App 内导航，而非打开网页
        let appRaw = "iosamap://navi?sourceApplication=\(bundleName)&backScheme=carremote&lat=\(lat)&lon=\(lon)&dev=0&style=2"
        let appString = appRaw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? appRaw
        if let appURL = URL(string: appString) {
            UIApplication.shared.open(appURL, options: [:]) { opened in
                // 高德未安装或拉起失败 → 回退网页版高德导航
                guard !opened else { return }
                let webRaw = "https://uri.amap.com/navigation?to=\(lon),\(lat),\(name)&mode=car&coordinate=gaode&callnative=1"
                if let webURL = URL(string: webRaw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? webRaw) {
                    UIApplication.shared.open(webURL)
                }
            }
            return
        }
        // 极端兜底：直接走网页版
        let webRaw = "https://uri.amap.com/navigation?to=\(lon),\(lat),\(name)&mode=car&coordinate=gaode&callnative=1"
        if let webURL = URL(string: webRaw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? webRaw) {
            UIApplication.shared.open(webURL)
        }
    }

    private var bundleName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.infoDictionary?["CFBundleName"] as? String
            ?? "长安控车"
    }
}

/// 内嵌网页目标（车辆状态 / 360全景）
struct EmbedTarget: Identifiable, Equatable {
    let id: String
    var key: String { id }

    static let vehicleStatus = EmbedTarget(id: "vehicle_status")
    static let panorama = EmbedTarget(id: "panorama")
}

/// 底部 Tab 路由（更多功能磁贴跨页跳转用）
@MainActor
final class TabRouter: ObservableObject {
    static let shared = TabRouter()

    enum Tab: Int, CaseIterable {
        case control = 0
        case status = 1
        case fuel = 2
        case maintenance = 3
        case profile = 4
    }

    @Published var selectedTab: Tab = .control

    func select(_ tab: Tab) {
        selectedTab = tab
    }
}
