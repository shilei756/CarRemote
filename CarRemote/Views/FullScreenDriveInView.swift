import SwiftUI
import CarCore

/// 1.24 全屏一镜到底开屏：
///  · 全屏黑底 + 红色 S 标 + 路面透视线（含安全区）
///  · 车模从远处沿路面驶入，按主页车模舞台的屏幕坐标精确落位
///  · 停稳后只淡出黑底与 HUD，主页车模区就在同一位置接管，车不跳位、不换大小
///  · 云端 ready 门控 + 8 秒硬超时 + 轻点跳过
struct FullScreenDriveInView: View {
    @EnvironmentObject private var appState: AppState
    /// 由父层控制，动画结束置 false
    @Binding var isShowing: Bool
    /// 主页车模舞台的屏幕坐标（由 DashboardView 上报）
    let stageRect: CGRect

    @State private var phase: Phase = .waiting
    @State private var blackOpacity: Double = 1
    @State private var hudOpacity: Double = 0
    @State private var resolvedRect: CGRect = .zero

    private enum Phase: Equatable { case waiting, driving, holding, fading }

    /// 驶入动画时长（与 viewer.js / Car3DView 的 1.65s 对齐）
    private let driveInDuration: Double = 1.65
    /// 驶入停稳后停留展示时长
    private let holdDuration: Double = 0.40
    /// 硬超时：8 秒内无论如何都结束
    private let hardTimeout: Double = 8.0

    private let modelCode: String
    private let useCloud: Bool
    private let wrapID: String

    init(isShowing: Binding<Bool>, stageRect: CGRect) {
        _isShowing = isShowing
        self.stageRect = stageRect
        let settings = SharedStore.loadSettings()
        modelCode = (settings.carModelStyle.model3DName ?? "c211.glb")
            .replacingOccurrences(of: ".glb", with: "")
        useCloud = SharedStore.cloudCar3D
        wrapID = CarWrapStyle.safeWrapID(SharedStore.loadCarWrap())
    }

    var body: some View {
        ZStack {
            // 1) 整屏黑色底
            Color.black
                .opacity(blackOpacity)
                .ignoresSafeArea()

            // 2) 全屏车模：按主页车模舞台坐标落位，不随开场装饰「换个位置」
            if resolvedRect.width > 0, resolvedRect.height > 0 {
                Group {
                    if useCloud {
                        CloudCar3DView(
                            modelCode: modelCode,
                            doorsAndWindows: nil,
                            lightsOn: false,
                            wheelsSpinning: false,
                            weather: "clear",
                            carWrap: wrapID,
                            onReady: { modelDidBecomeReady() },
                            introStageRect: resolvedRect,
                            // 1.26：开屏是深色影棚，不写入主页白底快照缓存
                            isIntroStage: true
                        )
                    } else {
                        IntroLocalCarView(
                            modelName: "\(modelCode).glb",
                            wrapID: wrapID,
                            introRect: resolvedRect,
                            onReady: { modelDidBecomeReady() }
                        )
                    }
                }
                .opacity(blackOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            // 3) HUD：红色 S 标 + 路面透视线，覆盖在车模之上
            ZStack {
                roadLines
                VStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Text("S")
                            .font(.system(size: 92, weight: .black, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color(red: 1.0, green: 0.20, blue: 0.22),
                                             Color(red: 0.72, green: 0.04, blue: 0.08)],
                                    startPoint: .top, endPoint: .bottom)
                            )
                            .shadow(color: Color.red.opacity(0.8), radius: 26, x: 0, y: 0)
                        Text("S P O R T")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.85))
                    }
                    .padding(.bottom, 64)
                }
            }
            .opacity(hudOpacity)
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { dismissNow() }   // 轻点随时跳过
        .onAppear {
            appState.introPlaying = true
            withAnimation(.easeOut(duration: 0.35)) { hudOpacity = 1 }
            // 等主页车模舞台上报真实坐标；若车况接口慢，超时用估算值兜底
            resolveStageRect()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [self] in
                if resolvedRect == .zero { resolveStageRect() }
            }
            // 硬超时兜底
            DispatchQueue.main.asyncAfter(deadline: .now() + hardTimeout) { [self] in
                if phase == .waiting || phase == .driving { dismissNow() }
            }
        }
        .onReceive(appState.$carStageRect) { rect in
            if resolvedRect == .zero, rect.width > 0, rect.height > 0 {
                resolvedRect = rect
            }
        }
        .onDisappear { appState.introPlaying = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("驶入开场动画，轻点可跳过")
    }

    private func resolveStageRect() {
        guard resolvedRect == .zero else { return }
        if stageRect.width > 0, stageRect.height > 0 {
            resolvedRect = stageRect
        } else if appState.carStageRect.width > 0, appState.carStageRect.height > 0 {
            resolvedRect = appState.carStageRect
        } else {
            // 车况未回来时的估算落位：导航栏 + 顶部行下方、280pt 高
            let w = UIScreen.main.bounds.width - 24
            resolvedRect = CGRect(x: 12, y: 118, width: w, height: 310)
        }
    }

    /// 路面透视线：全屏尺寸，从底部两端收敛到中心偏上的消失点
    private var roadLines: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let vx = w / 2
            let vy = h * 0.40
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: vx - w * 0.75, y: h))
                    p.addLine(to: CGPoint(x: vx - w * 0.014, y: vy))
                }
                .stroke(Color.red.opacity(0.55), lineWidth: 1.6)
                Path { p in
                    p.move(to: CGPoint(x: vx + w * 0.75, y: h))
                    p.addLine(to: CGPoint(x: vx + w * 0.014, y: vy))
                }
                .stroke(Color.red.opacity(0.55), lineWidth: 1.6)
                // 中心虚线
                Path { p in
                    var y = h
                    while y > vy {
                        let t = (y - vy) / max(h - vy, 1)
                        let len = 5 + 18 * t
                        p.move(to: CGPoint(x: vx, y: y))
                        p.addLine(to: CGPoint(x: vx, y: y - len))
                        y -= len + 12 + 30 * t
                    }
                }
                .stroke(Color.red.opacity(0.35), lineWidth: 1.3)
            }
        }
    }

    /// 车模就绪：驶入动画在 ready 时就已由 viewer.js / Car3DView 触发，
    /// 这里等驶入时长 + 停留时长后淡出开场装饰。
    private func modelDidBecomeReady() {
        guard phase == .waiting else { return }
        phase = .driving
        DispatchQueue.main.asyncAfter(deadline: .now() + driveInDuration + holdDuration) {
            self.dismissNow()
        }
    }

    private func dismissNow() {
        guard phase != .fading else { return }
        phase = .fading
        appState.introPlaying = false
        withAnimation(.easeInOut(duration: 0.55)) {
            blackOpacity = 0
            hudOpacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.isShowing = false
        }
    }
}

/// 开屏本地车模包装：独立实例，加载当前车型 GLB 并在挂载后播驶入。
/// 只用于开屏展示，不接任何控车手势。
private struct IntroLocalCarView: UIViewRepresentable {
    let modelName: String
    let wrapID: String
    let introRect: CGRect
    let onReady: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onReady: onReady) }

    final class Coordinator: NSObject {
        let onReady: () -> Void
        init(onReady: @escaping () -> Void) { self.onReady = onReady }
    }

    func makeUIView(context: Context) -> Car3DView {
        let view = Car3DView(frame: .zero)
        view.backgroundColor = .clear
        view.introStageRect = introRect
        view.setOrbit(azimuth: .pi * 0.243, elevation: 0.081)
        let name = modelName
        DispatchQueue.main.async {
            guard !view.isRetired else { return }
            Task.detached(priority: .userInitiated) {
                let build = Car3DView.buildCarModel(named: name)
                await MainActor.run {
                    guard !view.isRetired, let built = build else { return }
                    view.attach(built)
                    context.coordinator.onReady()
                }
            }
        }
        return view
    }

    func updateUIView(_ uiView: Car3DView, context: Context) {}

    static func dismantleUIView(_ uiView: Car3DView, coordinator: Coordinator) {
        uiView.prepareForRemoval()
    }
}
