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

/// 网页版快捷按钮：白底圆钮 + 底部小标签；主控（开锁/闭锁）为 54px 描边大钮
struct ControlButtonView: View {
    let command: CarCommand
    var isPrimary = false
    var isExecuting = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    // 主题下：按键本体整体换成主题渐变（QQ 式换肤，不只换描边）；
                    // 经典模式：白底圆钮（.cbtn / .cbig 均为白底）
                    if WebTheme.myth != nil {
                        Circle()
                            .fill(LinearGradient(
                                colors: [WebTheme.blue, WebTheme.purple],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: isPrimary ? 54 : 46, height: isPrimary ? 54 : 46)
                            .shadow(color: WebTheme.blue.opacity(isPrimary ? 0.35 : 0.22),
                                    radius: isPrimary ? 14 : 8, x: 0, y: 4)
                    } else {
                        Circle()
                            .fill(WebTheme.card)
                            .frame(width: isPrimary ? 54 : 46, height: isPrimary ? 54 : 46)
                        if isPrimary {
                            // 大钮描边：开锁=绿、闭锁=灰（.cbig.unlock / .cbig.lock）
                            Circle()
                                .strokeBorder(borderColor, lineWidth: 2.5)
                                .frame(width: 54, height: 54)
                                .shadow(color: shadowColor, radius: 14, x: 0, y: 4)
                        } else {
                            Circle()
                                .strokeBorder(WebTheme.border, lineWidth: 1)
                                .frame(width: 46, height: 46)
                                .shadow(color: Color(red: 15/255, green: 23/255, blue: 42/255).opacity(0.05), radius: 8, x: 0, y: 2)
                        }
                    }
                    if isExecuting {
                        ProgressView()
                            .tint(WebTheme.myth != nil ? .white : iconColor)
                    } else {
                        Image(systemName: displaySymbol)
                            .font(.system(size: isPrimary ? 24 : 19, weight: .semibold))
                            .foregroundStyle(WebTheme.myth != nil ? .white : iconColor)
                    }
                }
                Text(command.displayName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(WebTheme.myth != nil ? WebTheme.blue : WebTheme.muted)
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
        content
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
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
                    .background(WebTheme.card2.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(WebTheme.border, lineWidth: 1)
                    )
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

// MARK: - 轻提示（网页版 toast：右上滑入，红/绿底色）

struct ToastModifier: ViewModifier {
    let message: String?
    var isError = false

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            content
            if let message {
                HStack(spacing: 6) {
                    Image(systemName: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 14))
                    Text(message)
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isError ? Color(hex: 0xdc2626) : Color(hex: 0x059669))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 6)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35), value: message)
    }
}

extension View {
    func toast(_ message: String?) -> some View {
        modifier(ToastModifier(message: message))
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
