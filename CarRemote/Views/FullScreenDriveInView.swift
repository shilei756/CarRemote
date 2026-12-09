import SwiftUI
import CarCore

/// 1.23 全屏开屏：黑色路面铺满整个屏幕（含安全区），红色 S 标 + 路面透视线，
/// 一台车模从远处沿路驶入停稳，停留片刻后整屏淡出，露出主控界面。
///
/// 关键改动（相对 1.22 挂在车模舞台内的半屏浮层）：
///  · 覆盖整个屏幕（WindowGroup 顶层），不再只盖住 280pt 的车模舞台
///  · 内嵌独立车模（跟随 cloudCar3D 设置），车模 ready 才进入「驶入 → 展示 → 淡出」，
///    解决「云端还没加载好就放人进控车页」
///  · 有 8 秒硬超时兜底，任何情况下都不会卡死在开屏
struct FullScreenDriveInView: View {
    /// 由父层控制，动画结束置 false
    @Binding var isShowing: Bool

    /// 车型代号（c211 / s311 ...）
    private let modelCode: String
    /// 是否用云端车模（与主界面同一设置）
    private let useCloud: Bool
    /// 车皮 ID
    private let wrapID: String

    @State private var phase: Phase = .waiting
    @State private var blackOpacity: Double = 1
    @State private var hudOpacity: Double = 0

    private enum Phase: Equatable { case waiting, driving, holding, fading }

    /// 驶入动画时长（与 viewer.js / Car3DView 的 1.35s 对齐）
    private let driveInDuration: Double = 1.35
    /// 驶入停稳后停留展示时长
    private let holdDuration: Double = 0.45
    /// 硬超时：8 秒内无论如何都结束（云端极慢/失败时兜底）
    private let hardTimeout: Double = 8.0

    init(isShowing: Binding<Bool>) {
        _isShowing = isShowing
        let settings = SharedStore.loadSettings()
        modelCode = (settings.carModelStyle.model3DName ?? "c211.glb")
            .replacingOccurrences(of: ".glb", with: "")
        useCloud = SharedStore.cloudCar3D
        wrapID = CarWrapStyle.safeWrapID(SharedStore.loadCarWrap())
    }

    var body: some View {
        ZStack {
            // 1) 整屏黑色底：随淡出一起消失
            Color.black
                .opacity(blackOpacity)
                .ignoresSafeArea()

            // 2) 全屏车模：跟随用户设置，云端或本地
            Group {
                if useCloud {
                    CloudCar3DView(
                        modelCode: modelCode,
                        doorsAndWindows: nil,
                        lightsOn: false,
                        wheelsSpinning: false,
                        weather: "clear",
                        carWrap: wrapID,
                        onReady: { modelDidBecomeReady() }
                    )
                } else {
                    IntroLocalCarView(
                        modelName: "\(modelCode).glb",
                        wrapID: wrapID,
                        onReady: { modelDidBecomeReady() }
                    )
                }
            }
            .opacity(blackOpacity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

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
            withAnimation(.easeOut(duration: 0.35)) { hudOpacity = 1 }
            // 硬超时兜底
            DispatchQueue.main.asyncAfter(deadline: .now() + hardTimeout) { [self] in
                if phase == .waiting || phase == .driving { dismissNow() }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("驶入开场动画，轻点可跳过")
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
    /// 这里等驶入时长 + 停留时长后淡出整屏。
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
    let onReady: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onReady: onReady) }

    final class Coordinator: NSObject {
        let onReady: () -> Void
        init(onReady: @escaping () -> Void) { self.onReady = onReady }
    }

    func makeUIView(context: Context) -> Car3DView {
        let view = Car3DView(frame: .zero)
        view.backgroundColor = .clear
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
