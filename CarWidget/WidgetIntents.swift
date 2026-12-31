import AppIntents
import CarCore
import WidgetKit

/// 小组件 5 个可自定义按钮的执行逻辑：
/// 按槽位读取 App 里配置的指令（设置 → 小组件按钮），
/// 用当前登录用户的凭据在小组件进程内直接执行（不跳转 App）。
enum WidgetSlotRunner {

    static func command(forSlot slot: Int) -> CarCommand? {
        let settings = SharedStore.loadSettings()
        var commands = settings.widgetCommands
        if commands.count != 5 {
            commands = CarModelStyle.defaultWidgetCommands
        }
        guard slot >= 1, slot <= commands.count,
              let command = CarCommand(rawValue: commands[slot - 1]) else { return nil }
        return command
    }

    @MainActor
    static func perform(slot: Int) async -> String {
        await perform(command: command(forSlot: slot))
    }

    /// 空调链路（1.11.0）：完全跟随用户在「设置 → 新版空调」里选的模式。
    ///
    /// 正式版小组件的 bundle id 不带 cakoche 前缀，所以 `ACService.useNewChannel()`
    /// 在这里等价于 `SharedStore.loadACMode() == .new`。这里显式读 acMode，
    /// 不依赖 bundle id 判定，语义更直白：用户选新版就走开放平台，选官方版就直连。
    static var usesNewAC: Bool { SharedStore.loadACMode() == .new }

    /// 开空调目标温度：用户上次设定 > 车机当前设定 > 24（与主 App defaultACTemp 一致）
    static func acTemperature(snapshot: StatusSnapshot? = nil) -> Int {
        if let saved = SharedStore.loadACLastTemp() { return saved }
        if let current = snapshot?.acTempC, (16...32).contains(Int(current.rounded())) {
            return Int(current.rounded())
        }
        return 24
    }

    /// 执行单条指令（锁屏快捷按钮、槽位按钮、快捷指令共用）。
    /// 结果落盘并刷新时间线：小组件界面显示绿✓/红✗横幅作为点击反馈
    @MainActor
    static func perform(command: CarCommand?, temperature: Int? = nil) async -> String {
        // 1.10.0 A 方案防误触：开关打开时，高危指令第一次点按只登记「待确认」，
        // 8 秒内第二次点按同一按钮才真正下发。拦截放在执行入口而非 SwiftUI 状态，
        // 因此不依赖 WidgetKit 重绘，连点两次也不会丢指令。
        if let hint = WidgetGuard.registerTap(command: command) {
            WidgetCenter.shared.reloadAllTimelines()
            return hint
        }

        let text: String
        let ok: Bool
        // 凭据双通道：共享通道（App Group / Keychain）读不到时，退回小组件
        // 自己沙盒里「小组件独立登录」绑定的账号（免签 / 巨魔环境）。
        let credentials = SharedStore.loadCredentials() ?? WidgetLocalStore.loadCredentials()
        if let credentials, let command {
            do {
                let isAC = (command == .openAir || command == .closeAir)
                let result: CommandResult
                if isAC, Self.usesNewAC {
                    // 新版（长安开放平台 / 网页版 newAC）：支持带目标温度，
                    // 授权统一由站主网站下发（/api/open/token + /api/ac/*）。
                    let temp = command == .openAir
                        ? (temperature ?? Self.acTemperature())
                        : nil
                    result = try await ACService.executeOfficial(
                        command: command, credentials: credentials, temperature: temp)
                } else {
                    // 官方版（网页版 performAction 直连）及其余 14 条指令：车联网直连。
                    // 官方版按车机当前设定执行，不下发温度，与主 App 行为一致。
                    result = try await CarService.execute(command: command, credentials: credentials)
                }
                ok = result.ok
                if result.ok {
                    let mode = isAC ? (Self.usesNewAC ? "新版" : "官方版") : ""
                    if command == .openAir, Self.usesNewAC {
                        let t = temperature ?? Self.acTemperature()
                        text = "空调已开启（\(mode) \(t)℃）"
                    } else if isAC {
                        text = "\(command.displayName)成功（\(mode)）"
                    } else {
                        text = "\(command.displayName)成功"
                    }
                } else {
                    var reason = CarIntentRunner.cleanReason(result.message)
                    if isAC, Self.usesNewAC,
                       reason.contains("开通") || reason.contains("凭证") || reason.contains("授权") {
                        reason += "，请在 App 内扫码开通新版空调"
                    }
                    text = "\(command.displayName)失败：\(reason)"
                }
            } catch {
                var reason = CarIntentRunner.cleanReason(error.localizedDescription)
                if (command == .openAir || command == .closeAir), Self.usesNewAC,
                   reason.contains("开通") || reason.contains("凭证") || reason.contains("授权") {
                    reason += "，请在 App 内扫码开通新版空调"
                }
                ok = false
                text = "\(command.displayName)失败：\(reason)"
            }
            // 执行成功后本地同步翻转状态：锁屏按钮图标立即反映最新锁态/发动机态
            if ok { syncSnapshotState(command: command) }
        } else if credentials == nil {
            text = "请先在「长安控车」App 登录，或用「快捷指令」运行「小组件独立登录」绑定"
            ok = false
        } else {
            text = "请在 App「设置 → 小组件按钮」中配置该按钮"
            ok = false
        }
        Self.saveFeedback(text: text, ok: ok)
        WidgetCenter.shared.reloadAllTimelines()
        return text
    }

    /// 指令执行成功后更新本地快照的车况状态位（下次时间线渲染即生效）
    private static func syncSnapshotState(command: CarCommand) {
        guard var snapshot = SharedStore.loadStatusSnapshot() ?? WidgetLocalStore.loadSnapshot() else { return }
        switch command {
        case .unlockDoor: snapshot.doorUnlocked = true
        case .lockDoor, .oneKeyLock: snapshot.doorUnlocked = false
        case .openEngine: snapshot.engineRunning = true
        case .closeEngine: snapshot.engineRunning = false
        default: return
        }
        snapshot.updatedAt = Date()
        // 双写：免签环境共享通道失效时，小组件自己的沙盒才是唯一有效通道
        SharedStore.saveStatusSnapshot(snapshot)
        WidgetLocalStore.saveSnapshot(snapshot)
    }

    // MARK: 执行结果反馈（小组件进程本地存储，时间线渲染时读取）

    struct LastAction: Codable {
        let text: String
        let ok: Bool
        let at: Date
    }

    private static let feedbackKey = "widget.lastAction"

    static func saveFeedback(text: String, ok: Bool) {
        if let data = try? JSONEncoder().encode(LastAction(text: text, ok: ok, at: Date())) {
            UserDefaults.standard.set(data, forKey: feedbackKey)
        }
    }

    /// 35 秒内的执行结果（用于小组件横幅反馈；WidgetKit 最小重绘粒度为分钟级，无法 2 秒消失）
    static func lastAction() -> LastAction? {
        guard let data = UserDefaults.standard.data(forKey: feedbackKey),
              let action = try? JSONDecoder().decode(LastAction.self, from: data),
              Date().timeIntervalSince(action.at) < 35 else { return nil }
        return action
    }
}

// MARK: - 五个槽位 Intent（按钮绑定的具体类型）

@available(iOSApplicationExtension 16.0, *)
public struct WidgetSlot1Intent: AppIntent {
    public static var title: LocalizedStringResource = "小组件按钮 1"
    public static var description: IntentDescription = "执行小组件第 1 个按钮配置的指令"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(slot: 1)))
    }
}

@available(iOSApplicationExtension 16.0, *)
public struct WidgetSlot2Intent: AppIntent {
    public static var title: LocalizedStringResource = "小组件按钮 2"
    public static var description: IntentDescription = "执行小组件第 2 个按钮配置的指令"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(slot: 2)))
    }
}

@available(iOSApplicationExtension 16.0, *)
public struct WidgetSlot3Intent: AppIntent {
    public static var title: LocalizedStringResource = "小组件按钮 3"
    public static var description: IntentDescription = "执行小组件第 3 个按钮配置的指令"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(slot: 3)))
    }
}

@available(iOSApplicationExtension 16.0, *)
public struct WidgetSlot4Intent: AppIntent {
    public static var title: LocalizedStringResource = "小组件按钮 4"
    public static var description: IntentDescription = "执行小组件第 4 个按钮配置的指令"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(slot: 4)))
    }
}

@available(iOSApplicationExtension 16.0, *)
public struct WidgetSlot5Intent: AppIntent {
    public static var title: LocalizedStringResource = "小组件按钮 5"
    public static var description: IntentDescription = "执行小组件第 5 个按钮配置的指令"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(slot: 5)))
    }
}

// MARK: - 锁屏快捷控车 Intent（iOS 17 交互式小组件，不解锁手机直接执行）

/// 开关车门锁（智能反向）：已锁止 → 开锁；已开锁 → 闭锁
@available(iOSApplicationExtension 16.0, *)
public struct LockToggleIntent: AppIntent {
    public static var title: LocalizedStringResource = "开关车门锁"
    public static var description: IntentDescription = "车门已锁则开锁，已开锁则闭锁（不解锁手机直接控车）"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        // 双通道读快照：免签 / 巨魔环境共享快照读不到时，用「小组件独立登录」
        // 存在本地沙盒的那份，避免反向判断退化成永远开锁 / 永远点火。
        let snapshot = SharedStore.loadStatusSnapshot() ?? WidgetLocalStore.loadSnapshot()
        let command: CarCommand = snapshot?.doorUnlocked == true ? .lockDoor : .unlockDoor
        return .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(command: command)))
    }
}

/// 点火/熄火（智能反向）：发动机未运行 → 点火；运行中 → 熄火
@available(iOSApplicationExtension 16.0, *)
public struct EngineToggleIntent: AppIntent {
    public static var title: LocalizedStringResource = "点火 / 熄火"
    public static var description: IntentDescription = "发动机未运行则远程点火，运行中则熄火（不解锁手机直接控车）"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = SharedStore.loadStatusSnapshot() ?? WidgetLocalStore.loadSnapshot()
        let command: CarCommand = snapshot?.engineRunning == true ? .closeEngine : .openEngine
        return .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(command: command)))
    }
}

/// 寻车：鸣笛 + 闪灯（车钥匙找车同款效果）
@available(iOSApplicationExtension 16.0, *)
public struct WhistleFindIntent: AppIntent {
    public static var title: LocalizedStringResource = "寻车"
    public static var description: IntentDescription = "鸣笛闪灯帮助快速找到爱车（不解锁手机直接执行）"
    public static var openAppWhenRun: Bool = false
    public init() {}
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        return .result(dialog: IntentDialog(stringLiteral: await WidgetSlotRunner.perform(command: .remoteSearchCar)))
    }
}

// MARK: - 小组件独立登录（免签/巨魔等无 App Group 环境的兜底）

/// 免签安装环境下 App Group/钥匙串共享组不存在，小组件读不到主 App 数据。
/// 登录走站主自有后端（手机号+控车码），小组件进程可以自行登录：
/// 在小组件「编辑」里填手机号与控车码 → 点按小组件完成绑定，
/// 凭据与快照存小组件自己的沙盒，全部小组件（主屏+锁屏）同步生效。
@available(iOSApplicationExtension 16.0, *)
public struct WidgetPairIntent: AppIntent {
    public static var title: LocalizedStringResource = "小组件独立登录"
    public static var description: IntentDescription = IntentDescription(
        "填写手机号与控车码，小组件自行登录拉取车况（无需 App 共享权限）",
        categoryName: "账号"
    )

    @Parameter(title: "手机号", default: "")
    public var phone: String

    @Parameter(title: "控车码", default: "")
    public var pin: String

    public init() {}

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String
        let phone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let pin = pin.trimmingCharacters(in: .whitespacesAndNewlines)

        if phone.isEmpty || pin.isEmpty {
            if let bound = WidgetLocalStore.loadCredentials() {
                text = "已绑定 \(maskedPhone(bound.phone))，全部小组件正常工作。\n如需换号：在「快捷指令」里运行本指令并填新的手机号与控车码。"
            } else {
                text = "绑定方法：打开「快捷指令」App → 搜索「小组件独立登录」→ 填手机号与控车码运行即可。绑定一次，全部小组件（主屏+锁屏）生效。"
            }
        } else {
            do {
                let credentials = try await AuthService.login(phone: phone, pin: pin)
                WidgetLocalStore.saveCredentials(credentials)
                WidgetCenter.shared.reloadAllTimelines()
                text = "绑定成功：\(maskedPhone(credentials.phone)) 已登录，稍后自动同步车况。全部小组件（主屏+锁屏）即刻生效。"            } catch {
                text = "绑定失败：\(CarIntentRunner.cleanReason(error.localizedDescription))"
            }
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }

    private func maskedPhone(_ phone: String) -> String {
        guard phone.count == 11 else { return phone }
        let idx = phone.index(phone.startIndex, offsetBy: 3)
        let tail = phone.index(phone.endIndex, offsetBy: -4)
        return phone[..<idx] + "****" + phone[tail...]
    }
}
