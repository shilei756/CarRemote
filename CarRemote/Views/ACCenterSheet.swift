import SwiftUI
import CarCore

// MARK: - 空调居中控制台（1.15.2）
//
// 点「开/关空调」弹出一个居中玻璃卡片，三选一通道：
//   · 官方 —— 官方直连 performAction（仅开关）
//   · 开放 —— 开放平台免扫码静默授权（仅开关/可带温度）
//   · 新版 —— 开放平台 openAir 带温度（网站/真车实测成功）；原生 RSA 仅兜底
// 布局对齐设计稿：左侧竖排三通道、中间大温度 + 设定/车外温度、右侧 −/+ 与 开启/关闭。
// 遵守 Apple HIG：44pt 触控目标、Dynamic Type、语义色不单独承载信息、可点遮罩关闭。

struct ACCenterSheet: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var viewModel: DashboardViewModel

    /// 1.15.3：改用 overlay 呈现，dismiss 环境值会误关父页面，统一走标志位关闭
    private func close() { viewModel.showACCenter = false }

    @State private var channel: ACChannel
    @State private var temp: Int
    @State private var wind: Int
    @State private var running: Bool
    /// 是否已发起过指令：避免进入弹窗时因上一条残留 toast 立即被关闭
    @State private var didStart = false

    init(viewModel: DashboardViewModel) {
        self.viewModel = viewModel
        let savedChannel = SharedStore.loadACChannel()
        _channel = State(initialValue: savedChannel)
        _temp = State(initialValue: viewModel.defaultACTemp(
            currentCarTemp: nil
        ))
        _wind = State(initialValue: SharedStore.loadACLastWind() ?? 3)
        _running = State(initialValue: !viewModel.acCenterStartsClosed)
    }

    private var outdoorTempText: String {
        if let v = appState.status?.vehicleTempC {
            return "车外 \(CarStatus.format(v))°C"
        }
        return "车外 --"
    }

    var body: some View {
        ZStack {
            // 遮罩：点击空白处关闭（提供滑动之外的第二条关闭路径）
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .accessibilityHidden(true)

            card
                .padding(.horizontal, 20)
        }
        .onAppear {
            // 车机当前温度作为默认目标（上次使用 > 车机当前 > 24）
            temp = viewModel.defaultACTemp(currentCarTemp: appState.status?.acTempC)
        }
        .compatOnChange(of: viewModel.executingCommand) { newValue in
            if let newValue {
                didStart = true
            } else if didStart {
                // 指令执行完毕（回到 nil）：结果由 toast 提示后自动收起
                didStart = false
                close()
            }
        }
    }

    // MARK: 卡片
    private var card: some View {
        VStack(spacing: 0) {
            // 顶部：标题 + 运行状态 + 关闭按钮
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("空调")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(WebTheme.txt)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(running ? WebTheme.green : WebTheme.faint)
                            .frame(width: 7, height: 7)
                        Text(running ? "运行中" : "已关闭")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(running ? WebTheme.green : WebTheme.faint)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(running ? "空调运行中" : "空调已关闭")
                }
                Spacer(minLength: 8)
                Button { close() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(WebTheme.faint)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭空调控制台")
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)

            // 主体：左三通道 / 中温度 / 右开关
            HStack(alignment: .center, spacing: 4) {
                channelColumn
                Spacer(minLength: 2)
                temperatureColumn
                Spacer(minLength: 2)
                powerColumn
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 18)

            // 底部说明
            Text(channelHint)
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.faint)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 460)
        .background(CardBackground())
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(WebTheme.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 30, x: 0, y: 12)
        .accessibilityAddTraits(.isModal)
    }

    // MARK: 左：三通道
    private var channelColumn: some View {
        VStack(spacing: 10) {
            ForEach(ACChannel.allCases, id: \.self) { ch in
                channelPill(ch)
            }
        }
    }

    private func channelPill(_ ch: ACChannel) -> some View {
        let selected = channel == ch
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { channel = ch }
        } label: {
            VStack(spacing: 1) {
                Text(ch.rawValue)
                    .font(.system(size: 14, weight: .semibold))
                Text(ch.subtitle)
                    .font(.system(size: 8.5))
                    .opacity(selected ? 0.85 : 0.7)
            }
            .foregroundStyle(selected ? WebTheme.txt : WebTheme.muted)
            .frame(width: 66, height: 54)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? WebTheme.card : WebTheme.card2.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        selected ? WebTheme.txt.opacity(0.55) : WebTheme.border,
                        lineWidth: selected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel("通道 \(ch.rawValue)，\(ch.subtitle)")
        .accessibilityHint(channelHint(for: ch))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : [.isButton])
    }

    // MARK: 中：温度
    private var temperatureColumn: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                roundStep(symbol: "minus", label: "降低温度") {
                    temp = max(16, temp - 1)
                }
                .disabled(temp <= 16)

                Text("\(temp)")
                    .font(.system(size: 50, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WebTheme.txt)
                    .frame(minWidth: 62)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("目标温度 \(temp) 摄氏度")

                roundStep(symbol: "plus", label: "升高温度") {
                    temp = min(32, temp + 1)
                }
                .disabled(temp >= 32)
            }

            Text("°C")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(WebTheme.faint)
                .accessibilityHidden(true)

            Text("设定温度")
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.faint)

            Text(outdoorTempText)
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.faint)
        }
    }

    private func roundStep(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WebTheme.txt)
                .frame(width: 42, height: 42)
                .background(WebTheme.card2.opacity(0.7))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(WebTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel(label)
    }

    // MARK: 右：开启 / 关闭
    private var powerColumn: some View {
        VStack(spacing: 10) {
            powerPill(title: "开启", on: running) {
                guard !busy else { return }
                confirm(.openAir)
            }
            powerPill(title: "关闭", on: !running) {
                guard !busy else { return }
                confirm(.closeAir)
            }
        }
    }

    private var busy: Bool { viewModel.executingCommand != nil }

    private func powerPill(title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if busy {
                    ProgressView()
                        .scaleEffect(0.7)
                }
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(on ? WebTheme.txt : WebTheme.muted)
            .frame(width: 66, height: 54)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(on ? WebTheme.card : WebTheme.card2.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(on ? WebTheme.txt.opacity(0.55) : WebTheme.border, lineWidth: on ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .disabled(busy)
        .accessibilityLabel("\(title)空调")
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : [.isButton])
    }

    // MARK: 执行
    private func confirm(_ command: CarCommand) {
        didStart = true
        running = (command == .openAir)
        let windToSend = (channel == .native) ? wind : nil
        let tempToSend = (channel == .official) ? nil : temp
        viewModel.confirmACCenter(
            command, channel: channel,
            temperature: tempToSend, wind: windToSend
        )
        // 总是先收起控制台：若触发防误触确认，父视图的 .alert 才能正常显示
        close()
    }

    // MARK: 文案
    private var channelHint: String { channelHint(for: channel) }

    private func channelHint(for ch: ACChannel) -> String {
        switch ch {
        case .official:
            return "官方直连 · 仅开关，按车机上次温度开启"
        case .open:
            return "开放平台免扫码 · 可带温度，部分车型以车机设定为准"
        case .native:
            return "开放平台调温（实测成功）· 温度真下发，无需控车码"
        }
    }
}

// MARK: - 卡片背景（深浅主题自适应的磨砂玻璃）
private struct CardBackground: View {
    var body: some View {
        Rectangle().fill(.regularMaterial)
    }
}
