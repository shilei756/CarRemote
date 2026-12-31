import SwiftUI
import CarCore

// MARK: - 卡片容器（网页版 .card：白底圆角 20 + 轻阴影 + 顶部樱花花瓣）

struct SectionCard<Content: View>: View {
    var title: String?
    /// 是否显示顶部樱花花瓣飘落（网页版 .myth-card 的 card-snow）
    /// 默认读「背景壁纸」设置：纯净背景（sakuraEnabled=false）时不显示
    var sakura: Bool = SharedStore.loadSakuraEnabled()
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .overlay(alignment: .top) {
            // 神兽主题下樱花不生效（网页版：神兽与经典樱花二选一）
            if sakura && WebTheme.myth == nil {
                SakuraOverlay()
                    .frame(height: 16)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension SectionCard {
    /// 无标题卡片
    init(@ViewBuilder content: () -> Content) {
        self.init(title: nil, content: content)
    }
}

// MARK: - 卡片标题（网页版 .card-title）

struct CardTitleText: View {
    let text: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WebTheme.txt)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(WebTheme.faint)
            }
        }
    }
}

// MARK: - 状态数值块（网页版车况数据行：图标 + 标签 + 数值）

struct StatusTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var systemImage: String?
    var tint: Color = WebTheme.blue

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 12))
                    .foregroundStyle(tint)
                    .frame(width: 20)
            }
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.muted)
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(WebTheme.txt)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10))
                        .foregroundStyle(WebTheme.faint)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.card2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 状态旗标（网页版车况标签胶囊）

struct FlagChip: View {
    let text: String
    let systemImage: String
    var color: Color = WebTheme.amber

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 10.5, weight: .bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(color.opacity(0.12))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

// MARK: - 控车按钮（网页版 .cbtn / .cbig）

/// 快捷控车按键（1.14.5）：无圈圆角贴片——图标 + 文字直接排列，外壳由 AdaptiveGlassPill 提供液态玻璃
struct ControlButtonView: View {
    let command: CarCommand
    var isPrimary = false
    var isExecuting = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // 1.14.5：改成参考图的「无圈圆角贴片」——图标 + 文字直接排列，不带圆形底/描边圈。
            // 外壳由 AdaptiveGlassPill 提供（独立液态玻璃 / 贴片）。
            VStack(spacing: 9) {
                ZStack {
                    if isExecuting {
                        ProgressView()
                            .tint(WebTheme.myth != nil ? WebTheme.blue : iconColor)
                    } else {
                        Image(systemName: displaySymbol)
                            .font(.system(size: isPrimary ? 26 : 22, weight: .semibold))
                            .foregroundStyle(WebTheme.videoWallpaperActive
                                             ? WebTheme.txt
                                             : (WebTheme.myth != nil ? WebTheme.blue : iconColor))
                    }
                }
                .frame(height: 30)
                Text(command.displayName)
                    .font(.system(size: 12, weight: .medium))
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

    /// 一键闭锁 1.11.3：正式版改用空心图标（实心圆点太难看）；CAKOCHE 保持原样
    private var displaySymbol: String {
        #if CAKOCHE
        return command.sfSymbol
        #else
        if command == .oneKeyLock { return "lock.circle" }
        return command.sfSymbol
        #endif
    }

    /// 1.11.8：用户要求控车按键改黑/灰（撤销 1.11.7 的统一绿）。
    /// 经典模式用中性灰描边+灰图标；主题（QQ 式换肤）下仍走主题渐变+白图标。
    private var borderColor: Color {
        WebTheme.muted
    }

    private var shadowColor: Color {
        Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.12)
    }

    private var iconColor: Color {
        WebTheme.txt
    }
}

// MARK: - 自适应玻璃按键外壳（1.14.4）

/// 按「该指令是否被拆开」给按键套外壳：
/// - 拆开（isDetached=true）：单独一块液态玻璃胶囊；
/// - 未拆（贴片化）：浅色圆角贴片，与旧版整条贴片观感一致。
/// 按键本身的布局、顺序、尺寸完全不变，只换外壳。
struct AdaptiveGlassPill: ViewModifier {
    let isDetached: Bool

    func body(content: Content) -> some View {
        // 拆开：留白 + 独立玻璃贴片；贴片化：不加任何外壳，回到整条/整卡里的裸按键（一开始那样）
        content
            .padding(.vertical, isDetached ? 10 : 0)
            .padding(.horizontal, isDetached ? 4 : 0)
            .modifier(PillShell(isDetached: isDetached))
    }

    private struct PillShell: ViewModifier {
        let isDetached: Bool
        @ViewBuilder
        func body(content: Content) -> some View {
            if isDetached {
                content.liquidGlassPill()
            } else {
                content
            }
        }
    }
}

// MARK: - 迷你圆形刷新按钮（网页版 .mini-refresh）

struct MiniRefreshButton: View {
    var isRunning = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isRunning {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(WebTheme.muted)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text("刷新")
                    .font(.system(size: 11))
            }
            .foregroundStyle(WebTheme.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(WebTheme.card2)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
        .accessibilityLabel("刷新")
    }
}

// MARK: - 进度条（网页版 .ftrack / .btrack）

struct WebTrack<Fill: ShapeStyle>: View {
    var fraction: Double
    var fill: Fill
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(WebTheme.track)
                Capsule()
                    .fill(fill)
                    .frame(width: geo.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - 车辆可视化（网页版真实车型侧视图）

struct CarVisualView: View {
    let style: CarModelStyle
    let isUnlocked: Bool

    var body: some View {
        Image(style.sideImageName)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isUnlocked ? "\(style.displayName) 车辆图片，当前已解锁" : "\(style.displayName) 车辆图片，当前已锁止")
    }
}

// MARK: - 全 App 统一「语音 + 文字」播报（v3.3.1：所有 toast 自动播报）

/// 每条文字提示出现时同步进行中文语音播报，内容更丰富也不怕错过。
/// 语音由 VoiceAnnouncementCenter 串行队列驱动，切后台立即停播；
/// 文字保留红/绿状态区分，并支持多行长文案与无障碍朗读。
struct ToastModifier: ViewModifier {
    let message: String?
    var isError = false
    /// 1.35.0 主控页 toast 归入「控车语音播报」，其余页面归入「其他提示语音」
    var isCommand = false

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            content
            if let message, !message.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .padding(.top, 1)
                    Text(message)
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: UIScreen.main.bounds.width - 32, alignment: .leading)
                .background(isError ? Color(hex: 0xdc2626) : Color(hex: 0x059669))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 6)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(message)
            }
        }
        .animation(.spring(response: 0.35), value: message)
        .compatOnChange(of: message) { newValue in
            if let text = newValue, !text.isEmpty {
                HapticsManager.notify(isError: isError)
                VoiceAnnouncementCenter.shared.speak(text, category: isCommand ? .command : .general)
                NotificationCenter.default.post(
                    name: .mascotActionTip,
                    object: nil,
                    userInfo: ["text": MascotTipProvider.actionTip(text)]
                )
                NotificationCenter.default.post(
                    name: .mascotResultReaction,
                    object: nil,
                    userInfo: ["isError": isError, "text": text]
                )
            }
        }
    }
}

extension View {
    func toast(_ message: String?, isCommand: Bool = false) -> some View {
        modifier(ToastModifier(message: message, isCommand: isCommand))
    }
}

// MARK: - 二次确认层（1.36.0：替代系统 .alert）

/// 高危指令二次确认卡片（自定义 overlay，不走系统 .alert）。
///
/// 为什么不用 `.alert`：iOS 15（含 15.3.1）上同一视图链挂着多个 `.sheet` 之后，
/// `.alert` 会静默不再弹出——用户点「开锁 / 闭锁 / 点火 / 熄火」看起来就是「没反应、
/// 不执行命令」。改成与空调居中弹窗一致的 overlay 卡片，任何系统版本都能稳定显示，
/// 遮罩点按取消、按钮 44pt 触控目标、带无障碍模态标记。
struct ConfirmOverlay: View {
    let title: String
    let message: String
    var confirmTitle: String = "确认执行"
    var destructive: Bool = true
    var showsCancel: Bool = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(WebTheme.txt)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(WebTheme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if showsCancel {
                        Button(action: onCancel) {
                            Text("取消")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(WebTheme.txt)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(WebTheme.card2)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("取消，不执行")
                    }

                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                            .background(destructive ? Color(hex: 0xDC2626) : WebTheme.blue)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(confirmTitle)
                }
                .padding(.top, 4)
            }
            .padding(18)
            .frame(maxWidth: 320)
            .background(WebTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 24, x: 0, y: 10)
            .padding(.horizontal, 28)
        }
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - 空状态

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    var message: String = ""

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundStyle(WebTheme.faint)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WebTheme.muted)
            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(WebTheme.faint)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
