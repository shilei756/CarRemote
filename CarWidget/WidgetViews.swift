import WidgetKit
import SwiftUI
import UIKit
import AppIntents
import CarCore

/// 各尺寸小组件视图：实车图 + 状态 + 5 个自定义控车按钮
struct CarWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: CarStatusEntry

    var body: some View {
        // 1.36.0：iOS 15 只有主屏三尺寸，accessory 家族是 iOS 16+ 才有的枚举，
        // 必须按可用性分支，否则 15.0 部署目标编译不过、15.x 也跑不了。
        if #available(iOSApplicationExtension 16.0, *) {
            modernBody
        } else {
            legacyBody
        }
    }

    @available(iOSApplicationExtension 16.0, *)
    @ViewBuilder
    private var modernBody: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        case .accessoryCircular:
            AccessoryCircularView(entry: entry)
        case .accessoryRectangular:
            AccessoryRectangularView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }

    @ViewBuilder
    private var legacyBody: some View {
        switch family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

/// iOS 16+ 才有的 `.compatWidgetAccentable()`（锁屏着色用）；iOS 15 直接返回原视图
private extension View {
    @ViewBuilder
    func compatWidgetAccentable() -> some View {
        if #available(iOSApplicationExtension 16.0, *) {
            self.widgetAccentable()
        } else {
            self
        }
    }
}

// MARK: - iOS 16 兼容：交互式按钮（1.9.0）

/// iOS 17+ 的小组件按钮用 AppIntent 在扩展进程内直接执行（锁屏不解锁也能控车）。
/// iOS 16 没有交互式小组件，改用 Link 深链回主 App，由主 App 弹确认后执行
/// 同一条指令——按钮照样能点、功能不缺失，只是多一步确认。
/// （AppIntent 是 iOS 16 起才有的 API，所以本函数只在 16+ 可用；
///   iOS 15 路径由 QuickControlButtonsLink 直接给 Link。）
@available(iOSApplicationExtension 16.0, *)
@ViewBuilder
private func widgetActionButton<I: AppIntent, Label: View>(
    intent: I,
    command: String,
    @ViewBuilder label: () -> Label
) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
        Button(intent: intent) { label() }
            .buttonStyle(.plain)
    } else {
        Link(destination: widgetActionURL(command)) { label() }
    }
}

/// 小组件 → 主 App 的深链：carremote://widget?cmd=<指令或开关名>
/// cmd 取值：CarCommand.rawValue / "toggleLock" / "toggleEngine" / "pair"
private func widgetActionURL(_ command: String) -> URL {
    var components = URLComponents()
    components.scheme = APIConfig.urlScheme
    components.host = "widget"
    components.queryItems = [URLQueryItem(name: "cmd", value: command)]
    return components.url ?? URL(string: "\(APIConfig.urlScheme)://widget")!
}

// MARK: - 公共元素

private struct LockBadge: View {
    let isUnlocked: Bool
    var body: some View {
        Image(systemName: isUnlocked ? "lock.open.fill" : "lock.fill")
            .font(.caption2.bold())
            .foregroundStyle(isUnlocked ? Color.orange : Color.green)
            .accessibilityLabel(isUnlocked ? "已解锁" : "已锁止")
    }
}

/// 点击反馈横幅：优先展示 1.10.0 防误触的「再点一次确认」（橙色），
/// 其次展示执行结果（绿✓ / 红✗）。两者都直接读小组件沙盒，不依赖时间线条目。
private struct ActionFeedbackBanner: View {
    var body: some View {
        if let text = WidgetGuard.pendingText() {
            HStack(spacing: 4) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 9, weight: .bold))
                Text(text)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.orange)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.14))
            .clipShape(Capsule())
        } else if let action = WidgetSlotRunner.lastAction() {
            HStack(spacing: 4) {
                Image(systemName: action.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 9, weight: .bold))
                Text(action.text)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(action.ok ? Color.green : Color.red)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background((action.ok ? Color.green : Color.red).opacity(0.12))
            .clipShape(Capsule())
        }
    }
}

/// 5 个自定义控车按钮（App 内可改：设置 → 小组件按钮）
private struct QuickControlButtons: View {
    let commands: [String]

    var body: some View {
        // 1.36.0：iOS 16+ 走 AppIntent（iOS 17 进程内直接执行，iOS 16 回退 Link 深链）；
        // iOS 15 没有 AppIntents，直接 Link 深链回 App 弹自定义确认层后执行。
        if #available(iOSApplicationExtension 16.0, *) {
            QuickControlButtonsInteractive(commands: commands)
        } else {
            QuickControlButtonsLink(commands: commands)
        }
    }
}

/// 按钮内容（两种链路共用，保证 iOS 15 与 16+ 外观完全一致）
private struct WidgetSlotLabel: View {
    let command: CarCommand?
    let isPending: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: command?.sfSymbol ?? "questionmark")
                .font(.system(size: 13, weight: .semibold))
            Text(isPending ? "再点一次" : (command?.displayName ?? "未设"))
                .font(.system(size: 8.5, weight: .semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background((isPending ? Color.orange : widgetButtonTint(command)).opacity(isPending ? 0.22 : 0.16))
        .foregroundStyle(isPending ? Color.orange : widgetButtonTint(command))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange, lineWidth: isPending ? 1.5 : 0)
        )
    }
}

/// iOS 16+：AppIntent 按钮（iOS 17 交互式直接执行；iOS 16 自动回退 Link 深链）
@available(iOSApplicationExtension 16.0, *)
private struct QuickControlButtonsInteractive: View {
    let commands: [String]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<5, id: \.self) { index in
                let command = commands.indices.contains(index) ? CarCommand(rawValue: commands[index]) : nil
                slotButton(index, command: command)
            }
        }
    }

    @ViewBuilder
    private func slotButton(_ index: Int, command: CarCommand?) -> some View {
        // 深链直接带指令 rawValue，主 App 无需再读槽位配置
        let cmd = command?.rawValue ?? CarCommand.lockDoor.rawValue
        switch index {
        case 0: slotButtonBody(command, intent: WidgetSlot1Intent(), cmd: cmd)
        case 1: slotButtonBody(command, intent: WidgetSlot2Intent(), cmd: cmd)
        case 2: slotButtonBody(command, intent: WidgetSlot3Intent(), cmd: cmd)
        case 3: slotButtonBody(command, intent: WidgetSlot4Intent(), cmd: cmd)
        default: slotButtonBody(command, intent: WidgetSlot5Intent(), cmd: cmd)
        }
    }

    private func slotButtonBody<I: AppIntent>(_ command: CarCommand?, intent: I, cmd: String) -> some View {
        // 1.10.0：待确认中的按钮变橙并加描边，明确告诉用户「再点的是这个按钮」。
        // 即使 WidgetKit 没来得及重绘，第二次点按仍会在执行入口被正确识别。
        let isPending = WidgetGuard.pendingCommand() == command
        return widgetActionButton(intent: intent, command: cmd) {
            WidgetSlotLabel(command: command, isPending: isPending)
        }
    }
}

/// iOS 15：没有 AppIntents / 交互式按钮，5 个按钮全部用 Link 深链回 App
private struct QuickControlButtonsLink: View {
    let commands: [String]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<5, id: \.self) { index in
                let command = commands.indices.contains(index) ? CarCommand(rawValue: commands[index]) : nil
                Link(destination: widgetActionURL(command?.rawValue ?? CarCommand.lockDoor.rawValue)) {
                    WidgetSlotLabel(command: command, isPending: WidgetGuard.pendingCommand() == command)
                }
            }
        }
    }
}

/// 1.11.8：用户要求小组件按键恢复之前的配色（撤销 1.11.7 的统一绿）。
/// 待确认态仍是橙色（防误触提示），不受此改色影响。
private func widgetButtonTint(_ command: CarCommand?) -> Color {
    switch command {
    case .flashLight: return .blue
    case .unlockDoor: return .orange
    case .lockDoor: return .green
    case .oneKeyLock: return .mint
    case .whistle: return .purple
    case .remoteSearchCar: return .cyan
    case .openEngine: return .red
    case .closeEngine: return .gray
    case .openAir: return .teal
    case .closeAir: return .indigo
    default: return .blue
    }
}

/// 实车图（1.26 恢复静态图片模式：直接使用 Assets.xcassets 中的车型图，
/// 不再使用主 App 离屏渲染的 3D 车模快照——后者在小组件里偶发裁切不全）。
private struct WidgetCarImage: View {
    let style: CarModelStyle
    let isUnlocked: Bool

    private var imageName: String { style.sideImageName }

    var body: some View {
        Group {
            if UIImage(named: imageName) != nil {
                Image(imageName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: style.sfSymbol)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(isUnlocked ? "车辆图片，已解锁" : "车辆图片，已锁止")
    }
}

/// 状态徽章（绿色车辆正常 / 橙色已开锁 / 红色发动机…）
private struct StateBadge: View {
    let summaryText: String
    let level: String

    init(snapshot: StatusSnapshot) {
        self.summaryText = snapshot.summaryText
        self.level = snapshot.level
    }

    var body: some View {
        let (text, color): (String, Color) = {
            switch level {
            case "door": return ("已开锁", Color.orange)
            case "engine": return ("发动机运行", Color.red)
            case "win": return ("车窗未关", Color.blue)
            default: return ("车辆正常", Color.green)
            }
        }()
        return HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }
}

private func relativeTimeText(_ date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    formatter.locale = Locale(identifier: "zh_CN")
    return formatter.localizedString(for: date, relativeTo: Date())
}

private struct NoDataView: View {
    var isLoggedIn: Bool
    var compact = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "car.circle")
                .font(.system(size: compact ? 28 : 40))
                .foregroundStyle(.secondary)
            Text(isLoggedIn ? "暂无车况数据" : "未登录")
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(.secondary)
            Text(isLoggedIn ? "等待刷新，或打开 App 下拉刷新" : "打开 App 登录后自动同步")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            if !isLoggedIn {
                // 数据通道诊断：截图发给开发者定位是哪条共享通道断了
                Text(SharedStore.credentialsDiagnostics())
                    .font(.system(size: 7))
                    .foregroundStyle(.tertiary)
                // 免签/巨魔等无共享权限环境的出路：小组件自己绑定账号
                if WidgetLocalStore.loadCredentials() == nil {
                    Text("免签安装？打开「快捷指令」搜索「小组件独立登录」，填手机号与控车码运行，绑定后全部小组件恢复")
                        .font(.system(size: 7.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 小号

struct SmallWidgetView: View {
    let entry: CarStatusEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(snapshot.carName)
                        .font(.caption.bold())
                        .lineLimit(1)
                    Spacer()
                    LockBadge(isUnlocked: snapshot.doorUnlocked)
                }
                WidgetCarImage(style: entry.carStyle, isUnlocked: snapshot.doorUnlocked)
                    .frame(height: 52)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    Label("\(CarStatus.format(snapshot.remainingRangeKm))km", systemImage: "road.lanes")
                    Label("\(CarStatus.format(snapshot.fuelLeftLiters))L", systemImage: "fuelpump.fill")
                }
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(relativeTimeText(snapshot.updatedAt))
                    .font(.system(size: 8))
                    .foregroundStyle(.tertiary)
            }
            .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        } else {
            NoDataView(isLoggedIn: entry.isLoggedIn, compact: true)
        }
    }
}

// MARK: - 中号（主力布局：实车图 + 状态 + 5 按钮）

struct MediumWidgetView: View {
    let entry: CarStatusEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(spacing: 6) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(snapshot.carName)
                                .font(.system(size: 13, weight: .bold))
                                .lineLimit(1)
                            StateBadge(snapshot: snapshot)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(CarStatus.format(snapshot.remainingRangeKm))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .compatWidgetAccentable()
                            Text("km 续航")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        // 1.11.7：油量/里程/电压分两行完整展示，电压不再被 lineLimit 截断
                        VStack(alignment: .leading, spacing: 1) {
                            Text("油量 \(CarStatus.format(snapshot.fuelLeftLiters)) L · 里程 \(CarStatus.format(snapshot.totalOdometerKm)) km")
                            Text("电压 \(CarStatus.format(snapshot.batteryVoltage)) V")
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        Text("更新于 \(relativeTimeText(snapshot.updatedAt))")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                    WidgetCarImage(style: entry.carStyle, isUnlocked: snapshot.doorUnlocked)
                        .frame(height: 74)
                }
                VStack(spacing: 4) {
                    ActionFeedbackBanner()
                    QuickControlButtons(commands: entry.widgetCommands)
                }
            }
            .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        } else {
            NoDataView(isLoggedIn: entry.isLoggedIn)
        }
    }
}

// MARK: - 大号

struct LargeWidgetView: View {
    let entry: CarStatusEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(snapshot.carName)
                        .font(.title3.bold())
                    StateBadge(snapshot: snapshot)
                    Spacer()
                    LockBadge(isUnlocked: snapshot.doorUnlocked)
                    Text(relativeTimeText(snapshot.updatedAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(CarStatus.format(snapshot.remainingRangeKm))
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .compatWidgetAccentable()
                            Text("km 续航")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text("油量 \(CarStatus.format(snapshot.fuelLeftLiters)) L · 电压 \(CarStatus.format(snapshot.batteryVoltage)) V")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    WidgetCarImage(style: entry.carStyle, isUnlocked: snapshot.doorUnlocked)
                        .frame(height: 84)
                }

                // 胎压四轮
                let pressures = snapshot.tirePressures
                HStack(spacing: 8) {
                    ForEach(Array(pressures.enumerated()), id: \.offset) { index, value in
                        let names = ["左前", "右前", "左后", "右后"]
                        let name = index < names.count ? names[index] : "轮胎"
                        VStack(spacing: 2) {
                            Text(name)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                            Text(CarStatus.format(value))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isLowPressure(value) ? Color.red : Color.primary)
                            Text("kPa")
                                .font(.system(size: 8))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color(.tertiarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    ActionFeedbackBanner()
                    QuickControlButtons(commands: entry.widgetCommands)
                }
            }
            .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        } else {
            NoDataView(isLoggedIn: entry.isLoggedIn)
        }
    }

    private func isLowPressure(_ value: Double?) -> Bool {
        guard let value, value > 0 else { return false }
        return value < 220
    }
}

// MARK: - 锁屏（圆形）

@available(iOSApplicationExtension 16.0, *)
struct AccessoryCircularView: View {
    let entry: CarStatusEntry

    var body: some View {
        if let snapshot = entry.snapshot, let range = snapshot.remainingRangeKm {
            Gauge(value: min(max(range / 600, 0), 1)) {
                Image(systemName: snapshot.doorUnlocked ? "lock.open.fill" : "lock.fill")
            } currentValueLabel: {
                Text("\(CarStatus.format(range))")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "car.circle.fill")
                    .font(.title3)
            }
        }
    }
}

// MARK: - 锁屏快捷控车（独立小组件，iOS 17 交互式不解锁控车）

/// 快捷控车小组件入口（圆形大锁钮 / 矩形三按钮）
@available(iOSApplicationExtension 16.0, *)
struct QuickControlEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: CarStatusEntry

    /// 是否有可用数据来源（共享通道或小组件本地绑定）
    private var hasData: Bool {
        entry.snapshot != nil || WidgetLocalStore.loadCredentials() != nil
    }

    var body: some View {
        let content = Group {
            switch family {
            case .accessoryRectangular:
                QuickRectangularView(entry: entry)
            default:
                QuickCircularView(entry: entry)
            }
        }
        // 1.10.0：iOS 16 锁屏 accessory 上 Link 有可能被整块点击吞掉，
        // 给已绑定状态也补上 widgetURL 兜底，点任意位置至少能回 App 控车。
        .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        if hasData {
            content
        } else {
            // 未绑定（免签/巨魔等无共享权限环境）：
            // iOS 17 点按弹出绑定 Intent；iOS 16 点按唤起 App 看指引
            Group {
                if family == .accessoryRectangular {
                    widgetActionButton(intent: WidgetPairIntent(), command: "pair") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("快捷控车 · 未绑定")
                                .font(.headline)
                                .compatWidgetAccentable()
                            Text("点按绑定，或用「快捷指令」运行「小组件独立登录」")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    widgetActionButton(intent: WidgetPairIntent(), command: "pair") {
                        VStack(spacing: 2) {
                            Image(systemName: "link.circle.fill")
                                .font(.system(size: 20))
                            Text("点按绑定")
                                .font(.system(size: 9, weight: .semibold))
                        }
                    }
                }
            }
            .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        }
    }
}

/// 锁屏圆形：大锁钮，点按智能反向执行（已锁→开锁，已开→闭锁）
@available(iOSApplicationExtension 16.0, *)
struct QuickCircularView: View {
    let entry: CarStatusEntry

    var body: some View {
        let unlocked = entry.snapshot?.doorUnlocked ?? false
        let pending = WidgetGuard.pendingCommand() != nil
        ZStack {
            AccessoryWidgetBackground()
            widgetActionButton(intent: LockToggleIntent(), command: "toggleLock") {
                VStack(spacing: 1) {
                    Image(systemName: pending ? "hand.tap.fill" : (unlocked ? "lock.open.fill" : "lock.fill"))
                        .font(.system(size: 20, weight: .bold))
                    Text(pending ? "再点一次" : (unlocked ? "闭锁" : "开锁"))
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(pending ? Color.orange : (unlocked ? Color.orange : Color.green))
            }
        }
        .accessibilityLabel(pending ? "待确认，再点一次执行" : (unlocked ? "当前已开锁，点按闭锁" : "当前已锁止，点按开锁"))
    }
}

/// 锁屏矩形：车名 + 三个快捷按钮（开关锁 / 点火熄火 / 寻车）
@available(iOSApplicationExtension 16.0, *)
struct QuickRectangularView: View {
    let entry: CarStatusEntry

    var body: some View {
        let unlocked = entry.snapshot?.doorUnlocked ?? false
        let engineOn = entry.snapshot?.engineRunning ?? false
        let pending = WidgetGuard.pendingCommand() != nil
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                // 1.10.0：待确认期间用提示文案替掉车名，锁屏也能看清「再点一次确认」
                Text(WidgetGuard.pendingText() ?? entry.snapshot?.carName ?? "长安控车")
                    .font(pending ? .caption : .headline)
                    .compatWidgetAccentable()
                    .lineLimit(1)
                Spacer()
                if WidgetGuard.pendingCommand() != nil {
                    Image(systemName: "hand.tap.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                } else if let action = WidgetSlotRunner.lastAction() {
                    Image(systemName: action.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(action.ok ? Color.green : Color.red)
                }
            }
            HStack(spacing: 6) {
                quickButton(icon: unlocked ? "lock.fill" : "lock.open.fill",
                            text: unlocked ? "闭锁" : "开锁",
                            tint: unlocked ? .green : .orange,
                            intent: LockToggleIntent(), command: "toggleLock")
                quickButton(icon: engineOn ? "engine.combustion.fill" : "engine.combustion",
                            text: engineOn ? "熄火" : "点火",
                            tint: engineOn ? .gray : .red,
                            intent: EngineToggleIntent(), command: "toggleEngine")
                quickButton(icon: "light.beacon.max",
                            text: "寻车",
                            tint: .cyan,
                            intent: WhistleFindIntent(),
                            command: CarCommand.remoteSearchCar.rawValue)
            }
        }
    }

    private func quickButton<I: AppIntent>(icon: String, text: String, tint: Color,
                                           intent: I, command: String) -> some View {
        widgetActionButton(intent: intent, command: command) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(text)
                    .font(.system(size: 9, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(tint.opacity(0.16))
            .foregroundStyle(tint)
            .clipShape(Capsule())
        }
        .accessibilityLabel(text)
    }
}

// MARK: - 锁屏（矩形）

@available(iOSApplicationExtension 16.0, *)
struct AccessoryRectangularView: View {
    let entry: CarStatusEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(snapshot.carName)
                        .font(.headline)
                        .compatWidgetAccentable()
                        .lineLimit(1)
                    Spacer()
                    // 锁图标本身就是开关锁按钮（iOS 17 交互式，不解锁直接控车）
                    if #available(iOSApplicationExtension 17.0, *) {
                        Button(intent: LockToggleIntent()) {
                            Image(systemName: snapshot.doorUnlocked ? "lock.open.fill" : "lock.fill")
                                .font(.caption)
                                .foregroundStyle(snapshot.doorUnlocked ? Color.orange : Color.green)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(snapshot.doorUnlocked ? "已开锁，点按闭锁" : "已锁止，点按开锁")
                    } else {
                        // 1.10.0：iOS 16 没有交互式小组件，锁图标原来只是静态 Image，
                        // 点了完全没反应。改成 Link 深链回 App → 弹确认 → 执行开关锁，
                        // 与 iOS 17 的 Button(intent:) 链路等价，不丢功能。
                        Link(destination: widgetActionURL("toggleLock")) {
                            Image(systemName: snapshot.doorUnlocked ? "lock.open.fill" : "lock.fill")
                                .font(.caption)
                                .compatWidgetAccentable()
                        }
                        .accessibilityLabel(snapshot.doorUnlocked ? "已开锁，点按闭锁" : "已锁止，点按开锁")
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("续航")
                        .font(.caption)
                    Text(CarStatus.format(snapshot.remainingRangeKm))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .compatWidgetAccentable()
                    Text("km")
                        .font(.caption2)
                    Spacer()
                    Text("油 \(CarStatus.format(snapshot.fuelLeftLiters)) L")
                        .font(.caption)
                }
                Text(snapshot.summaryText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            // iOS 16 锁屏 accessory 的 Link 可能被系统整块点击吞掉，
            // 兜底 widgetURL 保证点任意位置都能回到 App 继续控车，不会「点了没反应」。
            .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        } else {
            Label(entry.isLoggedIn ? "打开 App 查看车况" : "打开 App 登录", systemImage: "car.circle")
                .font(.caption)
                .compatWidgetAccentable()
                .widgetURL(URL(string: APIConfig.urlScheme + "://dashboard"))
        }
    }
}
