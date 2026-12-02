import SwiftUI
import CarCore
import WidgetKit

/// 全局状态机：登录 → 卡密体验网关 → 主界面。
/// 白名单/封禁/卡密的判定逻辑与网页版保持一致。
@MainActor
final class AppState: ObservableObject {

    enum Phase: Equatable {
        case loading
        case needsActivation   // 激活码门禁：未激活先输激活码
        case loggedOut
        case needsCard
        case ready
    }

    @Published var phase: Phase = .loading {
        didSet {
            // 1.10.0：会话恢复期间（loading）到达的小组件深链先暂存，
            // 等状态落定后再补处理。之前 .loading 会被 handleWidgetURL 的
            // `phase == .ready` 守卫直接挡掉，指令凭空丢失 —— 这是 iOS 16
            // 深链链路「点了小组件却没执行」的主因。
            if oldValue == .loading, phase != .loading, let url = deferredWidgetURL {
                deferredWidgetURL = nil
                Task { handleWidgetURL(url) }
            }
        }
    }
    @Published var credentials: Credentials?
    @Published var cardStatus: CardService.CardStatus?
    /// 左上角展示名：DIY 名优先，其次官网车名
    @Published var carName: String = APIConfig.defaultCarName
    /// 用户 DIY 车辆名称（左上角长方形可点击编辑；空串 = 跟随官网原名）
    @Published var customCarName: String = SharedStore.loadCustomCarName() {
        didSet {
            guard customCarName != oldValue else { return }
            SharedStore.saveCustomCarName(customCarName)
            applyCarName()
        }
    }
    @Published var status: CarStatus?
    @Published var statusUpdatedAt: Date?
    @Published var isRefreshing = false
    @Published var errorMessage: String?
    /// 当前账号是否有管理入口（网页版 applyAdminEntry：/admin/is_admin）
    @Published var isAdminUser = false
    /// 当前神兽主题（网页版 localStorage myth_theme；变化时整树重算配色）
    @Published var mythTheme: MythTheme? {
        didSet { SharedStore.saveMythTheme(mythTheme) }
    }

    // MARK: - iOS 16 小组件深链控车（1.9.0）
    /// iOS 16 没有交互式小组件，点按钮会深链回 App，这里先弹确认再执行
    @Published var pendingWidgetCommand: CarCommand?
    /// 执行结果 / 绑定指引（一次性提示）
    @Published var widgetCommandResult: String?
    /// 1.10.0：启动 / 会话恢复阶段暂存的小组件深链，状态落定后补处理
    private var deferredWidgetURL: URL?

    private var foregroundBeated = false

    init() {
        restore()
        mythTheme = SharedStore.loadMythTheme()
        applyCarName()
    }

    /// carName = DIY 名（非空）→ 官网原名 → 默认名
    private func applyCarName() {
        let custom = customCarName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            carName = custom
        } else if let snapshotName = SharedStore.loadStatusSnapshot()?.carName, !snapshotName.isEmpty {
            carName = snapshotName
        } else {
            carName = APIConfig.defaultCarName
        }
    }

    // MARK: - 会话恢复

    private func restore() {
        // 激活码门禁：未激活的设备一律先进激活页，不加载任何授权态。
        guard SharedStore.loadActivatedPhone() != nil else {
            phase = .needsActivation
            return
        }
        guard let credentials = SharedStore.loadCredentials() else {
            phase = .loggedOut
            return
        }
        self.credentials = credentials
        // 关键：从 Keychain 恢复会话时必须回写 App Group 兜底副本。
        // 覆盖安装场景下 Keychain 保留旧凭据、defaults 里没有（从没重新登录过），
        // 小组件进程读不到凭据会一直显示「未登录」。
        SharedStore.saveCredentials(credentials)

        // 秒开：已有车况快照时，先用上次数据把控车页渲染出来，
        // 授权校验与车况刷新全部在后台异步跑，不再阻塞首屏。
#if CAKOCHE
        // CAKOCHE「非白名单禁止登录」：绝不允许凭旧快照绕过网站授权校验。
        // 快照只作为校验通过后的首屏数据，phase 必须等 verifyAccess 落定。
        if let snapshot = SharedStore.loadStatusSnapshot() {
            self.status = CarStatus(snapshot: snapshot)
            self.statusUpdatedAt = snapshot.updatedAt
            applyCarName()
        }
        Task { await verifyAccess(credentials, restoredSession: true) }
#else
        if let snapshot = SharedStore.loadStatusSnapshot() {
            self.status = CarStatus(snapshot: snapshot)
            self.statusUpdatedAt = snapshot.updatedAt
            applyCarName()
            // 立刻进入主界面（首屏构建即可见，无需等待网络）
            phase = .ready
            // 后台校验授权；若已失效会在回调里踢回登录 / 卡密网关
            Task { await verifyAccess(credentials, restoredSession: true, showLoading: false) }
        } else {
            // 无快照（极少见，如快照被清）：走原有「先校验再进」流程，避免空壳闪烁
            Task { await verifyAccess(credentials, restoredSession: true) }
        }
#endif
    }

    /// 登录后 / 恢复会话后校验授权（白名单 + 卡密）。
    /// restoredSession = 再次打开 App 时的会话恢复：此时权限失效直接踢出登录态
    ///（清凭据回登录页）；刚登录 / 刚验证卡密的场景仍走卡密网关，避免反复踢出。
    /// showLoading = 是否在等待期间展示启动占位（校验网络）；秒开场景传 false，
    /// 因为界面已用快照先行渲染，无需再回退到加载态。
    private func verifyAccess(_ credentials: Credentials, restoredSession: Bool = false, showLoading: Bool = true) async {
        if showLoading { phase = .loading }
#if CAKOCHE
        // CAKOCHE 保留原有网站白名单 + 卡密校验逻辑，不动。
        do {
            let status = try await CardService.status(phone: credentials.phone)
            cardStatus = status
            guard status.isRegular else {
                forceLogout(message: "该账号未在网站白名单内。CAKOCHE 仅限授权用户使用，请联系站主开通。")
                return
            }
            phase = .ready
        } catch {
            forceLogout(message: "无法验证网站授权，请联网后重试。CAKOCHE 仅限白名单用户使用。")
            return
        }
#else
        // 直连模式：使用权由「激活码门禁 + 本地绑定手机号」保证，
        // 不再查询自建网站的卡密 / 白名单 / 用量 / 管理入口。
        // 激活门禁已在 restore()/activationCompleted() 前置于此，此处直接放行。
        phase = .ready
#endif
        if phase == .ready {
            // 直连模式不调用 reportUsage / refreshAdminRole（均为自建网站接口）。
            // 车况刷新走长安官方接口，保留。
            await refreshStatus()
#if CAKOCHE
            await reportUsage()
            await refreshAdminRole()
            startAccessMonitor()
#endif
        }
    }

    /// 探测当前账号是否为管理员（决定白名单管理入口显隐）
    func refreshAdminRole() async {
        guard let credentials else {
            isAdminUser = false
            return
        }
        isAdminUser = await AdminService.isAdmin(phone: credentials.phone)
    }

    // MARK: - 登录 / 登出

    /// 激活码验证通过：记下绑定的手机号，进入登录（验证码登录页会预填该手机号）。
    func activationCompleted(phone: String) {
        errorMessage = nil
        SharedStore.saveActivatedPhone(phone)
        // 若该手机号已有有效凭据，直接恢复；否则去登录页
        if let credentials = SharedStore.loadCredentials(), credentials.phone == phone {
            self.credentials = credentials
            foregroundBeated = false
            Task { await verifyAccess(credentials) }
        } else {
            phase = .loggedOut
        }
    }

    func loginCompleted(_ credentials: Credentials) {
        errorMessage = nil
        SharedStore.saveCredentials(credentials)
        self.credentials = credentials
        foregroundBeated = false
        Task { await verifyAccess(credentials) }
    }

    func cardVerified() {
        guard let credentials else { return }
        Task { await verifyAccess(credentials) }
    }

    func logout() {
        SharedStore.saveCredentials(nil)
        SharedStore.clearStatusSnapshot()
        credentials = nil
        cardStatus = nil
        status = nil
        statusUpdatedAt = nil
        isAdminUser = false
        errorMessage = nil
        stopAccessMonitor()
        phase = .loggedOut
    }

    /// 强制退出（体验到期 / 被移出白名单，含使用中到期）：清凭据并提示，不保留会话
    func forceLogout(message: String) {
        logout()
        errorMessage = message
    }

    // MARK: - 权限复查（对齐网页版：每 60 秒 + 回前台各查一次）

    private var accessTimer: Timer?

    func startAccessMonitor() {
        stopAccessMonitor()
        accessTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { await self?.recheckAccess() }
        }
    }

    func stopAccessMonitor() {
        accessTimer?.invalidate()
        accessTimer = nil
    }

    /// 复查账号权限。发现无权使用时直接踢出登录态（使用中到期也踢）：
    /// 清凭据回登录页，并在登录页横幅展示原因（对齐网页版 revokedMask 的严格程度）。
    func recheckAccess() async {
        guard phase == .ready, let credentials else { return }
#if CAKOCHE
        // CAKOCHE：运行中每 60 秒 / 回前台复查，一旦不再属于白名单立即踢出。
        if let status = try? await CardService.status(phone: credentials.phone), !status.isRegular {
            forceLogout(message: "该账号已不在网站白名单内，已退出登录。")
            return
        }
        if let ok = await CardService.authStatus(phone: credentials.phone, pin: credentials.pin), ok == false {
            forceLogout(message: "账号授权已被撤销，请联系站主。")
        }
#else
        // 直连模式：使用权由激活码门禁保证，不查询自建网站卡密 / 白名单，无需运行时复查。
        _ = credentials
#endif
    }
    // MARK: - iOS 16 小组件深链控车

    /// 解析 carremote://widget?cmd=xxx。cmd 为 CarCommand.rawValue，
    /// 或 "toggleLock" / "toggleEngine"（智能反向）/ "pair"（绑定指引）。
    func handleWidgetURL(_ url: URL) {
        guard url.scheme == APIConfig.urlScheme, url.host == "widget",
              let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "cmd" })?.value else { return }

        if raw == "pair" {
            widgetCommandResult = "请在「快捷指令」App 中搜索「小组件独立登录」，填手机号与控车码运行一次即可绑定；绑定后主屏与锁屏小组件都会恢复。"
            return
        }
        // 1.10.0：冷启动 / 会话恢复阶段先暂存，phase 落定后自动补处理，
        // 不再因为 `.loading` 直接丢弃这次点按。
        if phase == .loading {
            deferredWidgetURL = url
            return
        }
        guard phase == .ready, credentials != nil else {
            widgetCommandResult = "请先打开「长安控车」App 登录，之后就能用小组件控车。"
            return
        }

        let command: CarCommand?
        switch raw {
        case "toggleLock":
            command = SharedStore.loadStatusSnapshot()?.doorUnlocked == true ? .lockDoor : .unlockDoor
        case "toggleEngine":
            command = SharedStore.loadStatusSnapshot()?.engineRunning == true ? .closeEngine : .openEngine
        default:
            command = CarCommand(rawValue: raw)
        }
        guard let command else { return }
        pendingWidgetCommand = command
    }

    func cancelWidgetCommand() {
        pendingWidgetCommand = nil
    }

    func confirmWidgetCommand() async {
        guard let command = pendingWidgetCommand, let credentials else {
            pendingWidgetCommand = nil
            return
        }
        pendingWidgetCommand = nil
        do {
            let result = try await CarService.execute(command: command, credentials: credentials)
            widgetCommandResult = result.ok
                ? "「\(command.displayName)」已执行"
                : "「\(command.displayName)」失败：\(CarIntentRunner.cleanReason(result.message))"
            WidgetCenter.shared.reloadAllTimelines()
            await refreshStatus()
        } catch {
            widgetCommandResult = "「\(command.displayName)」失败：\(CarIntentRunner.cleanReason(error.localizedDescription))"
        }
    }

    // MARK: - 前台 / 用量上报

    func handleForeground() async {
        guard phase == .ready else { return }
#if CAKOCHE
        if !foregroundBeated {
            foregroundBeated = true
            await reportUsage()
        }
#endif
        await refreshStatus()
        await recheckAccess()
#if CAKOCHE
        // 空调到期自动续期走自建网站，直连模式不调用。
        if let credentials {
            Task { await ACService.tryAutoRenew(credentials: credentials) }
        }
#endif
    }

    private func reportUsage() async {
        guard let credentials else { return }
        await UsageService.beat(phone: credentials.phone)
    }

    // MARK: - 车况刷新

    /// 车架号自动识别车模（1.2.7 / 1.11.1）：
    /// CAKOCHE 走 CakocheModels（14 款），正式版走 CarModelStyle（8 款外观）。
    /// 两者都尊重各自的「自动/手选」开关，识别失败时保持现状不打断用户。
    private func applyAutoModel(seriesCode: String?) {
        guard let code = seriesCode, !code.isEmpty else { return }
        #if CAKOCHE
        CakocheModels.applyAutoModelIfNeeded(seriesCode: code)
        #else
        guard SharedStore.modelAuto,
              let style = CarModelStyle.from(seriesCode: code) else { return }
        var s = SharedStore.loadSettings()
        guard s.carModelStyle != style else { return }
        s.carModelStyle = style
        s.tankCapacityL = style.tankCapacityL
        SharedStore.saveSettings(s)
        NotificationCenter.default.post(name: SharedStore.didAutoModelStyle, object: style)
        #endif
    }

    func refreshStatus() async {
        guard let credentials, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let (status, car, updatedCredentials) = try await CarService.refresh(credentials: credentials)
            SharedStore.saveCredentials(updatedCredentials)
            self.status = status
            self.statusUpdatedAt = Date()
            // 车架号 seriesCode 自动识别车模（自动模式下、车型变化时切换；手选不覆盖）
            applyAutoModel(seriesCode: status.seriesCode)
            SharedStore.saveStatusSnapshot(StatusSnapshot(
                carName: car.displayName,
                status: status,
                // 按钮配置随快照共享（重签环境下独立通道可能失效）
                widgetCommands: SharedStore.loadSettings().widgetCommands
            ))
            applyCarName()
            errorMessage = nil
            // 车辆异常持续提醒：每次拿到新车况都评估（内部幂等，恢复后自动取消预约）
            VehicleAlertService.evaluate(status: status,
                                         enabled: SharedStore.loadSettings().vehicleAlertEnabled)
            // 车况快照已更新，立即刷新桌面小组件
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // 任务被系统取消（切标签页/重复下拉/轮询重启）不视为网络故障，静默忽略
            if Task.isCancelled { return }
            if let urlError = error as? URLError, urlError.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
    }
}
