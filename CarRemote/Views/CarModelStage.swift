import SwiftUI
import RealityKit
import CarCore
import Combine

// =============================================================
// 3D 车模舞台（智慧云控风格交互）
//
// 交互设计（对齐长安智慧云控车模页）：
//   - 左右滑动车模 → 360° 旋转（轨道方位角；纵向滑动透传给仪表盘滚动，不冲突）
//   - 捏合 → 缩放视距；双击 → 重置视角
//   - 长按车模上的部件（车门/尾门/天窗）→ 直接开合（智慧云控「触控点控车」）
//   - 车模随真实车况自动同步（1.1.4 起）：
//       · 车门：逐扇独立。未锁的车门在车模上呈开启状态
//         （接口 `leftFrontDoorStatus` / `rightFrontDoorStatus` /
//           `leftRearDoorStatus` / `rightRearDoorStatus` / `trunk` / `hood`，
//           取值 1 = 该门已解锁）
//       · 车窗：逐扇独立。未关的车窗在车模上降下
//         （接口 `diverWindow`(主驾) / `passengerWindow`(副驾) /
//           `leftRearWindow` / `rightRearWindow`，取值 1 = 未关）
//       · 天窗：`sunroof` 字段
//   - 车模下方**不再提供手动开门/开窗按钮**：车门车窗完全由真实车况驱动，
//     避免「本机预览」与真实车况互相打架（长安远程指令没有单门/单窗控制接口）。
//
// 注意：车门车窗的联动以「刷新车况」为准，刷新后车模自动回归真实状态。
// =============================================================

// MARK: - 车模状态（单一数据源）

final class Car3DModelState: ObservableObject {
    /// 开启中的部件（车门 / 尾门 / 天窗）
    @Published private(set) var openParts: Set<CarPart> = []
    /// 是否存在未关的车窗（全车聚合，仅用于 UI 展示）
    @Published private(set) var windowsOpen = false
    /// 车灯是否点亮（1.1.4 起：**由真实车况驱动**——车辆已启动才亮灯，熄火即灭灯）
    @Published private(set) var lightsOn = false
    /// 车轮是否转动（1.1.4 起：**由真实车况驱动**——行驶中才滚动，静止不动）
    @Published private(set) var wheelsSpinning = false
    /// 模型可用的部件（加载后由场景节点决定）
    @Published private(set) var availableParts: Set<CarPart> = []
    /// 是否有可独立升降的车窗
    @Published private(set) var hasWindows = false
    /// 是否有可点亮的灯光件（外购单 mesh 模没有）
    @Published private(set) var hasLights = false
    /// 是否有可转动的车轮件
    @Published private(set) var hasWheels = false
    /// 场景是否已挂载（glb 解析 + 索引完成）
    @Published private(set) var isLoaded = false
    /// 加载是否失败（失败时 UI 自动回退 2D 车图）
    @Published private(set) var loadFailed = false

    private weak var sceneView: Car3DView?

    /// 最近一次同步的真实车况（值没变就不动车模，避免覆盖用户的本地预览）
    private var lastSyncedStatus: CarStatus.DoorsAndWindows?

    /// 加载代次：每次创建新视图 +1，旧加载完成时按代次丢弃。
    /// 防止 SwiftUI 重建 representable 时，旧 Task 把已废弃的视图挂成当前场景。
    private var loadGeneration = 0

    private static let doorParts: [CarPart] = [.doorFrontLeft, .doorFrontRight, .doorRearLeft, .doorRearRight]

    // MARK: 挂载

    func attach(_ view: Car3DView) {
        guard !view.isRetired else { return }
        sceneView = view
        availableParts = view.availableParts
        hasWindows = view.hasWindows
        hasLights = view.hasLights
        hasWheels = view.hasWheels
        // 视图重建后把当前开合态应用回去
        for part in openParts { view.setPart(part, open: true, duration: 0.001) }
        if windowsOpen {
            for part in Self.doorParts { view.setWindow(part, open: true, duration: 0.001) }
        }
        view.setLights(headlight: lightsOn, taillight: lightsOn)
        if wheelsSpinning { view.startWheels(rpm: 5) } else { view.stopWheels() }
        // 重放加载完成前到达的真实车况（真实状态优先于本地预览）
        if let last = lastSyncedStatus {
            applyStatus(last, to: view, duration: 0.001)
        }
        // 重放当前视角模式（车外/车内），避免视图重建后回退到默认车外
        view.setViewMode(viewMode)
    }

    /// 1.21：请求当前已挂载车模截图供桌面小组件读取（仅当车模在 window 上渲染时才有效）。
    func captureWidgetCar() {
        sceneView?.captureWidgetSnapshot()
    }

    func ensureAttached(_ view: Car3DView) {
        guard !view.isRetired else { return }
        if sceneView !== view { attach(view) }
    }

    func detach() {
        sceneView = nil
    }

    // MARK: 加载（后台解析 → 主线程挂载）

    /// 开始一次加载，返回代次（调用方在完成回调里比对）
    func beginLoad() -> Int {
        loadGeneration += 1
        isLoaded = false
        loadFailed = false
        return loadGeneration
    }

    /// 后台加载完成（主线程调用）：代次不匹配、或视图已被 dismantleUIView
    /// 标记废弃（1.8.0），一律丢弃，绝不把模型挂到已移除的 ARView 上。
    func completeLoad(generation: Int, view: Car3DView, model: RKCarModel?) {
        guard generation == loadGeneration, !view.isRetired else { return }
        if let model, view.attach(model) {
            attach(view)
            isLoaded = true
            // 1.21：车模在 window 上渲染稳定后，切固定角度截图存 App Group 供桌面小组件读取。
            // 离屏 ARView 无渲染帧，必须复用这个已挂载的真实车模。
            // 1.22：等驶入动画(1.35s)完成后再截图，避免切固定角度和驶入抢相机。
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak view] in
                view?.captureWidgetSnapshot()
            }
        } else {
            loadFailed = true
        }
    }

    // MARK: 部件控制（触控点控车的本地预览）

    func toggle(_ part: CarPart) {
        setPart(part, open: !openParts.contains(part))
    }

    private func setPart(_ part: CarPart, open: Bool) {
        if open { openParts.insert(part) } else { openParts.remove(part) }
        sceneView?.setPart(part, open: open)
    }

    func toggleLights() {
        lightsOn.toggle()
        sceneView?.setLights(headlight: lightsOn, taillight: lightsOn)
    }

    func toggleWheels() {
        wheelsSpinning.toggle()
        if wheelsSpinning {
            sceneView?.startWheels(rpm: 5)
        } else {
            sceneView?.stopWheels()
        }
    }

    func resetView() {
        sceneView?.resetCamera()
    }

    /// 「我的爱车」同款俯视图（0.8s 缓动切到车顶正上方）
    func topView() {
        sceneView?.setTopView()
    }

    /// 车内 / 车外视角切换（复用车模自带座舱几何）
    @Published var viewMode: Car3DView.ViewMode = .exterior
    func setViewMode(_ mode: Car3DView.ViewMode) {
        viewMode = mode
        sceneView?.setViewMode(mode)
    }

    // MARK: 车辆启停 / 行驶状态同步（灯与车轮完全由真实车况驱动）

    /// 车辆已启动 → 点亮大灯；车辆行驶中 → 车轮滚动。
    /// 车辆静止（未启动/未行驶）时车模必须完全静止且不亮灯，
    /// 否则会出现「车况正常但车轮在转、大灯常亮」的违和感（1.1.4 实机反馈）。
    func syncVehicleState(started: Bool, driving: Bool) {
        if lightsOn != started {
            lightsOn = started
            sceneView?.setLights(headlight: started, taillight: started)
        }
        if wheelsSpinning != driving {
            wheelsSpinning = driving
            if driving {
                sceneView?.startWheels(rpm: 5)
            } else {
                sceneView?.stopWheels()
            }
        }
    }

    // MARK: 真实车况同步

    /// 用真实车况驱动车模：逐扇车门（未锁即呈开启态）+ 逐扇车窗（未关即降下）+ 天窗。
    /// 只有状态值发生变化时才应用，避免把用户的本地预览覆盖掉。
    func syncStatus(_ status: CarStatus.DoorsAndWindows) {
        if let last = lastSyncedStatus, last == status { return }
        lastSyncedStatus = status
        guard let view = sceneView else { return }
        applyStatus(status, to: view, duration: 0.45)
    }

    /// 把逐门逐窗状态落到车模实体上
    private func applyStatus(_ s: CarStatus.DoorsAndWindows, to view: Car3DView, duration: TimeInterval) {
        // 车门：未锁 → 车模上开启（逐扇独立）
        let doors: [(CarPart, Bool)] = [
            (.doorFrontLeft,  s.leftFrontDoorUnlocked),
            (.doorFrontRight, s.rightFrontDoorUnlocked),
            (.doorRearLeft,   s.leftRearDoorUnlocked),
            (.doorRearRight,  s.rightRearDoorUnlocked),
            (.trunk,          s.trunkUnlocked),
            (.hood,           s.hoodUnlocked)
        ]
        for (part, unlocked) in doors {
            if openParts.contains(part) != unlocked {
                if unlocked { openParts.insert(part) } else { openParts.remove(part) }
            }
            // 车况驱动时车窗不跟随车门（车窗只由车窗状态字段决定）
            view.setPartFromStatus(part, open: unlocked, duration: duration)
        }

        // 车窗：未关 → 降下（逐扇独立）
        let windows: [(CarPart, Bool)] = [
            (.doorFrontLeft,  s.leftFrontWindowOpen),
            (.doorFrontRight, s.rightFrontWindowOpen),
            (.doorRearLeft,   s.leftRearWindowOpen),
            (.doorRearRight,  s.rightRearWindowOpen)
        ]
        for (part, open) in windows {
            view.setWindow(part, open: open, duration: duration)
        }
        windowsOpen = s.anyWindowOpen

        // 天窗
        if openParts.contains(.sunroof) != s.sunroofOpen {
            if s.sunroofOpen { openParts.insert(.sunroof) } else { openParts.remove(.sunroof) }
        }
        view.setPartFromStatus(.sunroof, open: s.sunroofOpen, duration: duration)

        // 门灯 / 把手：任一门未锁即点亮
        view.setUnlocked(s.anyDoorUnlocked)
    }
}

// MARK: - UIViewRepresentable（RealityKit + 智慧云控手势）

struct CarModel3DRepresentable: UIViewRepresentable {
    @ObservedObject var state: Car3DModelState
    let modelName: String
    /// 「我的爱车」车模库同款拖拽：纵向滑动也旋转（仰角）。
    /// 仪表盘舞台保持 false（纵向滑动透传给页面滚动），独立车模库页用 true。
    var verticalPanRotates = false
    /// 1.6.0：座舱第一视角锁定 —— 禁用全景展示自转、不挂手势识别器，
    /// 避免用户拖拽把相机拉出车外、把车内视角转坏。
    var cockpitLocked = false
    /// 1.13.1：控车页滚动状态（nil = 不在控车页/不感知滚动）
    var scrollMonitor: ScrollActivityMonitor? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(state: state)
    }

    func makeUIView(context: Context) -> Car3DView {
        let view = Car3DView(frame: .zero)
        view.backgroundColor = .clear
        context.coordinator.view = view
        context.coordinator.allowsVerticalRotation = verticalPanRotates
        // 1.13.1：订阅控车页滚动，滚动期间暂停 ARView 渲染根治掉帧
        context.coordinator.bindScrollMonitor(scrollMonitor, to: view)

        // 1.18.3：本地车模与云端 three.js 完全对齐——
        // 云端 viewer.js 用 CAM_DIR(0.68,0.08,0.71) 静态展示、autoRotate=false。
        // 换算到 RealityKit 轨道相机：azimuth≈0.243π、elevation≈0.081，且**不自转**。
        // 之前用 enableShowcase 会缓慢自转（云端早已停转），两边观感不一致；
        // 这里改成 setOrbit 静态落到同一角度，拖拽/捏合仍可用。
        // 座舱第一视角不启用：相机要固定在驾驶位，不能绕车转。
        if modelName.hasSuffix(".glb"), !cockpitLocked {
            #if CAKOCHE
            view.enableShowcase(initialAzimuth: .pi * 0.75)
            #else
            view.setOrbit(azimuth: .pi * 0.243, elevation: 0.081)
            #endif
        }

        // 异步加载：glb 解析 + 贴图解码放后台线程（6MB 车模 + 25 个 PBR 材质，
        // 旧设备上同步加载可达数秒，会阻塞主线程让页面转场卡死甚至被系统看门狗杀掉）。
        // 完成后回主线程挂载；解析失败由 completeLoad 置位，UI 自动回退 2D 车图。
        //
        // 1.8.0：beginLoad 推迟到下一个 runloop。makeUIView 处于 SwiftUI 视图
        // 更新阶段，在这里改 @ObservedObject 的 @Published 会立刻触发新一轮
        // body 计算；座舱/车外切换又恰好会重建 representable，两者叠加会把
        // 主线程更新循环占满。视图若已被移除则跳过，不做无谓解析。
        let name = modelName
        let state = self.state
        DispatchQueue.main.async {
            guard !view.isRetired else { return }
            let generation = state.beginLoad()
            Task.detached(priority: .userInitiated) {
                let build = Car3DView.buildCarModel(named: name)
                await MainActor.run {
                    state.completeLoad(generation: generation, view: view, model: build)
                }
            }
        }

        // 座舱第一视角锁定：手势照常挂载但禁用，切回车辆时再启用，
        // 这样座舱/车外共用同一份已加载模型，切换不用重新解析 GLB。
        let gestures: [UIGestureRecognizer] = {
            // 1.18.3「滑动框」：横向/纵向滑动 → 旋转车模，独占手势不再与外层
            // ScrollView 并存（之前并存导致滑车模带动整页滚动）。view 的
            // didMoveToWindow 会把这个 pan 设为外层 scroll.pan 的 toFail 依赖。
            let pan = UIPanGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.handlePan(_:)))
            pan.delegate = context.coordinator
            view.carPan = pan

            // 捏合 → 缩放
            let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.handlePinch(_:)))
            pinch.delegate = context.coordinator

            // 长按车身部件 → 直接开合（智慧云控「触控点控车」）
            let longPress = UILongPressGestureRecognizer(target: context.coordinator,
                                                         action: #selector(Coordinator.handleLongPress(_:)))
            longPress.minimumPressDuration = 0.45
            longPress.allowableMovement = 12
            longPress.delegate = context.coordinator

            // 双击 → 重置视角
            let doubleTap = UITapGestureRecognizer(target: context.coordinator,
                                                   action: #selector(Coordinator.handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.delegate = context.coordinator
            return [pan, pinch, longPress, doubleTap]
        }()
        for g in gestures {
            g.name = "car3d-interaction"
            g.isEnabled = !cockpitLocked
            view.addGestureRecognizer(g)
        }

        return view
    }

    func updateUIView(_ uiView: Car3DView, context: Context) {
        // 1.18.3：兜底安装「滑动框」（didMoveToWindow 时 carPan 可能尚未赋值）
        uiView.installScrollGuard()
        context.coordinator.view = uiView
        // 1.8.0：仅在模型已挂载后才 ensureAttached。加载期间反复 attach 一个
        // 空视图会连改多个 @Published，在视图更新阶段触发递归重算；
        // 加载完成的挂载统一由 completeLoad 负责。
        if state.isLoaded { state.ensureAttached(uiView) }
        // 座舱第一视角锁定手势，避免拖拽把相机拉出车外。
        for g in uiView.gestureRecognizers ?? [] where g.name == "car3d-interaction" {
            g.isEnabled = !cockpitLocked
        }
    }

    /// 1.8.0：视图销毁时必须显式停掉 RealityKit 每帧订阅与渲染 session。
    /// 旧版缺这一步，换模型重建 ARView 时旧场景仍逐帧回调，新旧两个
    /// RealityKit 场景争用主线程 → 3D 档点座舱卡死（2D 档无旧 ARView 故正常）。
    static func dismantleUIView(_ uiView: Car3DView, coordinator: Coordinator) {
        coordinator.scrollCancellable?.cancel()
        uiView.prepareForRemoval()
        coordinator.state.detach()
        coordinator.view = nil
    }

    // MARK: 手势协调器

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let state: Car3DModelState
        weak var view: Car3DView?

        /// 1.13.1：订阅控车页滚动状态，直接驱动 ARView 暂停/恢复渲染
        fileprivate var scrollCancellable: AnyCancellable?
        func bindScrollMonitor(_ monitor: ScrollActivityMonitor?, to view: Car3DView) {
            scrollCancellable?.cancel()
            guard let monitor else {
                view.setRenderingSuspended(false)
                return
            }
            scrollCancellable = monitor.$isScrolling
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak view] scrolling in
                    view?.setRenderingSuspended(scrolling)
                }
        }

        private enum PanDirection { case horizontal, vertical }
        private var panDirection: PanDirection?
        private var panStart: CGPoint = .zero
        private var lastX: CGFloat = 0
        private var lastY: CGFloat = 0
        /// 1.22：拖拽速度采样（弧度/秒），松手交给 Car3DView 做阻尼惯性
        private var lastPanTime: CFTimeInterval = 0
        private var velAz: Float = 0
        private var velEl: Float = 0
        /// 纵向滑动是否旋转仰角（车模库页 = true；仪表盘舞台 = false，纵向透传滚动）
        var allowsVerticalRotation = false

        init(state: Car3DModelState) {
            self.state = state
        }

        /// 1.18.3「滑动框」：车模 pan 不再与外层 ScrollView 的 pan 并存——
        /// 之前并存导致滑车模时整页跟着滚。现在 pan 独占车模区域，配合
        /// Car3DView 里 scroll.pan.require(toFail: carPan) 实现真正隔离。
        /// 仅允许 pan 与 pinch 并存（双指缩放时系统会产生 pan 分量）。
        /// 长按与双击保持独占，避免拖拽中误触发。
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UILongPressGestureRecognizer || gestureRecognizer is UITapGestureRecognizer {
                return false
            }
            if gestureRecognizer is UIPanGestureRecognizer {
                return other is UIPinchGestureRecognizer
            }
            if gestureRecognizer is UIPinchGestureRecognizer {
                return other is UIPanGestureRecognizer
            }
            return false
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view else { return }
            let point = gesture.location(in: view)
            switch gesture.state {
            case .began:
                // 1.22：用户上手 → 立即打断驶入/惯性，避免和手势抢相机
                view.interruptAutoMotion()
                panDirection = nil
                panStart = point
                lastX = point.x
                lastY = point.y
                lastPanTime = CACurrentMediaTime()
                velAz = 0; velEl = 0
            case .changed:
                if panDirection == nil {
                    let dx = abs(point.x - panStart.x)
                    let dy = abs(point.y - panStart.y)
                    if dx > 8 || dy > 8 {
                        panDirection = dx > dy ? .horizontal : .vertical
                    } else {
                        return   // 还没走出死区，等待
                    }
                }
                // 「我的爱车」同款拖拽：横向转方位角；纵向默认透传给页面滚动，
                // 仅在独立车模库页（allowsVerticalRotation）纵向转仰角。
                guard panDirection == .horizontal || allowsVerticalRotation else { return }
                let now = CACurrentMediaTime()
                let dt = max(now - lastPanTime, 1.0/120.0)
                lastPanTime = now
                if panDirection == .horizontal {
                    // 取反：RealityKit 轨道相机 azimuth 增大时车模视觉上向右转，
                    // 与「拖动车模跟随手指」的自然预期相反（1.1.3 实机反馈）
                    let delta = -Float(point.x - lastX) * 0.0085
                    view.setOrbit(azimuth: view.orbitAzimuth + delta)
                    velAz = delta / Float(dt)     // 弧度/秒，供松手惯性衰减
                    lastX = point.x
                } else {
                    let delta = Float(point.y - lastY) * 0.006
                    view.setOrbit(elevation: view.orbitElevation + delta)
                    velEl = delta / Float(dt)
                    lastY = point.y
                }
            case .ended, .cancelled:
                // 1.22：松手按最后速度启动指数阻尼惯性，对齐云端 damping 丝滑感
                view.notePanVelocity(az: velAz, el: velEl)
                view.startInertia()
                panDirection = nil
            default:
                panDirection = nil
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view else { return }
            switch gesture.state {
            case .changed, .ended:
                let factor = Float(gesture.scale)
                guard factor > 0.01, factor < 100 else { return }
                // 捏合缩放：直接缩放固定相机距离（>1 拉近放大，<1 推远缩小）。
                // 相机距离不随旋转角度变化 —— 保持「车原地转、镜头固定」的姿态。
                view.zoom(by: factor)
                gesture.scale = 1.0
            default:
                break
            }
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view else { return }
            let point = gesture.location(in: view)
            guard let part = view.part(at: point) else { return }
            state.toggle(part)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            state.resetView()
        }
    }
}

// MARK: - 仪表盘车模舞台（3D 为主，可一键切回 2D 图）

/// 1.28.9：把控车页滚动状态桥接成可观察对象，供车模舞台可靠地暂停 / 恢复 WebGL。
/// @Environment 注入的普通对象不会自动触发 body 重算，必须单独订阅；
/// 这里用 StateObject 持有，保证订阅只建立一次，不会随每次 body 重算重复订阅。
final class ScrollPauseModel: ObservableObject {
    @Published private(set) var paused = false
    private var cancellable: AnyCancellable?

    func bind(_ monitor: ScrollActivityMonitor?) {
        cancellable?.cancel()
        cancellable = nil
        guard let monitor else { return }
        cancellable = monitor.scrollingPublisher.sink { [weak self] value in
            self?.paused = value
        }
    }
}

struct CarVisual3DStage: View {
    let style: CarModelStyle
    /// 真实车况中的门窗状态（逐门逐窗）
    let doorsAndWindows: CarStatus.DoorsAndWindows
    /// 车辆是否已启动（点火）→ 决定大灯是否点亮
    let vehicleStarted: Bool
    /// 车轮是否应当滚动（行驶中；接口不上报车速时退化为「已启动」）
    let wheelsRolling: Bool
    /// 1.6.0：用户关闭 3D 车模时，车外显示 2D 车图，但点「座舱」仍要能进 3D 座舱。
    /// 独立车模库页不传（默认 true）。
    var car3DEnabled: Bool = true

    // MARK: CAKOCHE 专用可选参数（正式版不传，默认值保证行为零变化）
    /// 直接指定 GLB 文件名（14 款全系切换），绕过 CarModelStyle 映射
    var modelOverride: String? = nil
    /// 隐藏舞台自带的 WebTheme 胶囊控件（极简 UI 自己提供控制入口）
    var minimalChrome = false
    /// 车模视口高度（首页铺满用），nil 沿用正式版 200 / 288
    var stageHeight: CGFloat? = nil
    /// 1.27.5：全幅舞台模式 —— 铺满父容器（车况卡片上方全部空间），不再自设固定高度
    var fullBleed: Bool = false
    /// 1.27.5：旧舞台基准高度，供 JS 补偿相机距离、保持车模像素大小不变
    var stageBaseHeight: CGFloat? = nil
    /// 强制进入车内第一视角（借用 c211 完整分件座舱）
    var cockpitOverride = false

    /// 展示模式：3D 车模 / 2D 车图（1.1.4 起右上角胶囊滑块切换）
    private enum StageMode { case threeD, twoD }

    @StateObject private var model = Car3DModelState()
    /// 1.25：开屏播放/页面滚动期间暂停云端 WebGL 渲染
    @EnvironmentObject private var appState: AppState
    /// 1.19.0：车皮/轮毂/刹车钳变更后递增，作为本地车模 Representable 的 id 一部分，
    /// 触发重新解析 GLB 并把新涂装烘焙进材质（云端车模走 JS setWrap 实时切换）。
    @State private var wrapRev = 0
    /// 1.26：高清快照缓存 —— 上次渲染出的高清图先秒开显示，3D 就绪后无缝替换
    @State private var cachedSnapshot: UIImage? = nil
    /// 1.27.4：云端 3D 是否已就绪。快照显示条件唯一由它决定，
    /// 杜绝 .task 在就绪回调之后再打开快照导致「双车分身」。
    @State private var cloud3DReady: Bool = false
    /// 1.8.0：3D / 2D 档位持久化。换模型车型切「座舱 / 车辆」会重建整个舞台
    /// 实例，@State 会丢档位，导致从座舱返回时莫名跳回 3D。
    @AppStorage("carStageUse2D") private var stageUse2D = false
    /// 1.15.5：云端 3D 车模开关（three.js 长焦显大 + 不占包体）。与 SharedStore.cloudCar3D 同键。
    @AppStorage("carremote.cloudCar3D") private var cloudCar3D = true
    /// 加载失败仅本次运行回退 2D，不写持久化档位，避免一次失败长期锁在 2D。
    @State private var failedFallback2D = false
    /// 只读：档位由持久化的 stageUse2D 与本次运行失败回退共同决定。
    /// 不提供 setter —— SwiftUI 的 View 是不可变 self，自定义 mutating setter
    /// 在 Button action 里会编译报 'self' is immutable；切换档位由
    /// stageSegment 直接写这两个属性（等价于旧版给 @State 赋值）。
    private var mode: StageMode {
        (stageUse2D || failedFallback2D) ? .twoD : .threeD
    }

    /// 1.6.0：座舱态强制使用完整分件的座舱模型。
    /// c281(UNI-V)/c589(三代逸动) 的 Int_P 只有 5 个贴图面片，缺门板与侧壁；
    /// 无 3D 车模的车型（如 UNI-K）更是完全没有车内几何。
    /// 这三类统一改用白逸动 c211 的完整座舱，车外仍显示各车型自己的车模/车图。
    private var activeModelName: String? {
        #if CAKOCHE
        if cockpitOverride || cockpitInterior {
            // 除 c211 / s311 外，其余车型 Int_P 只有贴图面片，统一借白逸动完整座舱
            if modelOverride != nil { return "c211.glb" }
            return style.cockpitModelName
        }
        if let modelOverride { return modelOverride }
        #endif
        // 1.11.4：正式版车模库/全系切换用 modelOverride 直接指定 14 款中任意 GLB。
        // 每个 GLB 的 Int_P 子树自带完整内饰，车外/座舱都用它，进座舱只切相机。
        if let modelOverride { return modelOverride }
        if cockpitInterior { return style.cockpitModelName }
        return style.model3DName
    }

    /// 座舱态强制进 3D：即使当前停在 2D 档、用户关了 3D 开关、或车型没有
    /// 3D 车模，点「座舱」都会直接切到 3D 车内第一视角。
    private var show3D: Bool {
        #if !CAKOCHE
        // 1.11.3：正式版彻底去掉 2D 车图，一律显示 3D 车模。
        return true
        #else
        if minimalChrome { return true }
        return cockpitInterior || (car3DEnabled && mode == .threeD)
        #endif
    }

    /// 是否为「我的爱车」GLB 官方模（拖拽参考该 App：横+纵向均可旋转）
    private var isGLBModel: Bool { activeModelName?.hasSuffix(".glb") == true }

    /// 1.26：高清快照缓存 key（车型 + 车皮 + 轮毂 + 卡钳）——换装即自动失效重画
    private func snapshotCacheKey(modelName: String) -> String {
        let wrap = CarWrapStyle.safeWrapID(SharedStore.loadCarWrap())
        let wheel = SharedStore.loadWheelStyle()
        let caliper = SharedStore.loadCaliperColor()
        // 1.27：车牌变化也要换缓存 key，否则改完车牌仍显示旧快照
        let plate = CarPlateConfig.load()
        let plateTag = plate.on && plate.type != .none ? "\(plate.prov)\(plate.num)\(plate.type.rawValue)" : "off"
        // 1.27.3：改为透明 PNG 快照，换 _p3 让旧白底 JPEG 覆盖安装后立即失效
        // 1.27.5：全幅舞台视口变了，换 _p4 让旧尺寸快照失效重截
        // 1.28：在线车皮版本变化时让旧快照失效
        let wrapTag = CarWrapCatalogService.cacheTag(for: wrap)
        return "\(modelName)_\(wrap)\(wrapTag)_\(wheel)_\(caliper)_\(plateTag)_p4"
    }

    /// 首页「座舱转场」托管：车模相机由座舱胶囊切换到车外 / 车内（GLB 自带内饰）。
    /// 车库页等独立使用为 .standalone，不受影响。
    @Environment(\.carCockpitStage) private var cockpitStage

    /// 是否被座舱胶囊托管（此时隐藏舞台自带的「外/内」滑块，避免重复控制）
    private var cockpitManaged: Bool {
        if case .managed = cockpitStage { return true }
        return false
    }

    /// 1.13.1：控车页滚动状态（自定义 EnvironmentKey，未注入时为 nil，不会崩）
    @Environment(\.scrollMonitor) private var scrollMonitor
    /// 1.28.9：显式订阅滚动状态；@Environment 注入的普通对象不会自动触发 body 重算，
    /// 必须单独订阅，才能在去掉「每帧 geometry preference」后仍可靠暂停 WebGL。
    @StateObject private var scrollPause = ScrollPauseModel()
    /// 1.15.7：手机实时天气（DashboardView 注入），驱动云端车模天气场景
    @Environment(\.carWeather) private var carWeather

    /// 是否处于车内（座舱）视角
    private var cockpitInterior: Bool {
        if case .managed(let interior) = cockpitStage { return interior }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Group {
                    // 1.15.5：云端 3D 车模（three.js 长焦显大、流畅、不占包体）。
                    // 仅车外视角启用；座舱第一视角仍需本地 RealityKit 的车内相机控制。
                    // 车型代号从 glb 文件名取（c211.glb → C211，viewer.js 内部已做大小写/代号映射）。
                    if cloudCar3D && show3D && !cockpitInterior && !cockpitOverride,
                       let name = activeModelName, name.hasSuffix(".glb") {
                        ZStack {
                            // 1.27.4：快照只在「3D 尚未就绪」时作为占位出现；
                            // 就绪后立刻从视图层级移除，绝不与实时车模叠加成分身。
                            if let shot = cachedSnapshot, !cloud3DReady {
                                Image(uiImage: shot)
                                    .resizable()
                                    .scaledToFit()
                            }
                            CloudCar3DView(
                                modelCode: name.replacingOccurrences(of: ".glb", with: ""),
                                doorsAndWindows: doorsAndWindows,
                                lightsOn: model.lightsOn,
                                wheelsSpinning: model.wheelsSpinning,
                                weather: carWeather,
                                carWrap: CarWrapStyle.safeWrapID(SharedStore.loadCarWrap()),
                                onReady: {
                                    cloud3DReady = true
                                },
                                paused: appState.introPlaying || scrollPause.paused,
                                snapshotKey: snapshotCacheKey(modelName: name),
                                baseHeight: stageBaseHeight
                            )
                            .id("cloud3d-\(name)")
                            // 就绪前隐藏 WebView，避免空页面/底层色透出；就绪后瞬时显示
                            .opacity(cloud3DReady ? 1 : 0)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(style.displayName)云端三维车模，可拖动旋转")
                        }
                        .task(id: snapshotCacheKey(modelName: name)) {
                            // 只更新缓存图，不碰显示开关；显示与否唯一由 cloud3DReady 决定
                            let key = snapshotCacheKey(modelName: name)
                            cachedSnapshot = Car3DSnapshotCache.load(key: key)
                        }
                    }
                    // 座舱态一律启用座舱专用模型（可能是白逸动 c211），
                    // 车外态才用车型自己的 3D 资产；无资产时回退 2D 车图。
                    else if show3D && !model.loadFailed, let name = activeModelName {
                        ZStack {
                            CarModel3DRepresentable(state: model, modelName: name,
                                                    verticalPanRotates: isGLBModel && !(cockpitInterior || cockpitOverride),
                                                    cockpitLocked: cockpitInterior || cockpitOverride,
                                                    scrollMonitor: scrollMonitor)
                                // 1.8.0：父层已按「外/内」把换模型车型拆成独立
                                // 舞台实例，本实例生命周期内 name 恒定，此 id 不再
                                // 变化 → 绝不会在同一个 ARView 中途换 GLB。
                                // 同模型车型切换只动相机与手势，不闪占位图。
                                .id("car3d-\(name)-w\(wrapRev)")
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(accessibilityModelDescription)
                                .opacity(model.isLoaded ? 1 : 0)
                            if !model.isLoaded {
                                #if CAKOCHE
                                // CAKOCHE 维持 2D 车图占位
                                Image(style.sideImageName)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("正在加载\(style.displayName)三维车模")
                                #else
                                // 正式版：不再用 2D 贴图，改轻量骨架占位
                                VStack(spacing: 8) {
                                    ProgressView()
                                        .tint(WebTheme.blue)
                                    Text("正在加载\(style.displayName)三维车模")
                                        .font(.system(size: 11))
                                        .foregroundStyle(WebTheme.faint)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("正在加载\(style.displayName)三维车模")
                                #endif
                            }
                        }
                    } else {
                        #if CAKOCHE
                        // CAKOCHE 保留 2D 车图档
                        Image(style.sideImageName)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(style.displayName) 二维车辆图片")
                        #else
                        // 正式版：无 2D 贴图，无车模时显示车名文字占位
                        VStack(spacing: 6) {
                            Image(systemName: "car.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(WebTheme.faint)
                            Text(style.displayName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(WebTheme.muted)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(style.displayName)
                        #endif
                    }
                }
                // 1.15.5：用户反馈车模太小，进一步放大舞台（云端版 FOV 10 长焦 + 更高舞台）。
                // 正式版车外 216 → 280pt、座舱 292 → 320pt；CAKOCHE 200 → 260pt。
                // 1.27.1：首页「世界框」向上扩 48pt（只扩框，不改车模取景大小），
                // 底边仍对齐原位置，下方状态胶囊与车况卡高度、位置完全不变；
                // 视口上扩后页面滚动时下方卡片不再容易盖住车模。
                #if CAKOCHE
                .frame(height: stageHeight ?? (cockpitInterior || cockpitOverride ? 300 : 260))
                #else
                // 1.27.5：全幅舞台铺满父容器，不再自设固定高度，消除夜间模式下的矩形补丁
                .frame(maxWidth: fullBleed ? .infinity : nil,
                       maxHeight: fullBleed ? .infinity : nil)
                .frame(height: fullBleed ? nil :
                    ((stageHeight ?? (cockpitInterior || cockpitOverride ? 340 : 310))
                        + (stageHeight == nil ? 48 : 0)))
                .frame(height: fullBleed ? nil :
                    (stageHeight ?? (cockpitInterior || cockpitOverride ? 340 : 310)),
                       alignment: .bottom)
                #endif

                HStack(alignment: .top) {
                    // 1.11.7：正式版去掉「俯视图 / 重置视角」悬浮按钮（对齐网页版纯净车模区）；
                    // CAKOCHE 保留原样。车模仍可手势旋转/捏合/双击复位，功能不丢。
                    #if CAKOCHE
                    if show3D && !model.loadFailed && style.model3DName != nil {
                        Button {
                            model.topView()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.to.line")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("俯视图")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(WebTheme.txt)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color(.secondarySystemBackground).opacity(0.85))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("切换到车顶俯视图")
                        Button {
                            model.resetView()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("重置视角")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(WebTheme.txt)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color(.secondarySystemBackground).opacity(0.85))
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("重置车模视角")
                    }
                    #endif
                    // 1.15.9：云端 / 本地切换已移到「我的」页，车模区不再显示，画面更干净。
                    Spacer()
                    // 1.15.7：按用户要求去掉「外/内」座舱视角切换（不再提供座舱内部视角）。
                    // 3D / 2D 胶囊滑块：正式版去掉 2D 档，隐藏该滑块；CAKOCHE 保留
                    #if !CAKOCHE
                    // 正式版一律 3D，无 2D 切换
                    #else
                    if style.model3DName != nil {
                        stageModeSlider
                    }
                    #endif
                }
                .padding(.horizontal, 2)
                .padding(.top, 2)
                // 切入车内视角后隐藏舞台悬浮控件，放大的画面更干净
                .opacity(minimalChrome || fullBleed ? 0 : (cockpitInterior ? 0 : 1))
                .allowsHitTesting(!minimalChrome && !fullBleed && !cockpitInterior)

            }

            // 1.5.1 用户反馈：3D 车模下方保持与 2D 车图一样纯净，
            // 车况摘要文字 / 手势提示一并移除（车况徽标仍在舞台外展示）。
        }
        .compatOnChange(of: model.loadFailed) { failed in
            // 3D 加载失败：本次运行回退 2D 车图（不写持久化档位）；
            // 「重置视角/3D」滑块仍可手动重试加载
            if failed { failedFallback2D = true }
        }
        .compatOnChange(of: doorsAndWindows) { _ in syncStatus() }
        .compatOnChange(of: vehicleStarted) { _ in syncVehicleState() }
        .compatOnChange(of: wheelsRolling) { _ in syncVehicleState() }
        // 首页「座舱」胶囊切换：让 3D 相机进入 / 退出 GLB 自带内饰座舱。
        // Car3DModelState 会记住 viewMode，车模异步加载完成后 attach 时重放，
        // 因此即使切换发生在车模尚未加载完成也不会丢失视角。
        .compatOnChange(of: cockpitInterior) { interior in
            guard cockpitManaged else { return }
            model.setViewMode(interior ? .interior : .exterior)
        }
        .compatOnChange(of: cockpitOverride) { interior in
            guard minimalChrome else { return }
            model.setViewMode(interior ? .interior : .exterior)
        }
        .onAppear {
            syncStatus()
            syncVehicleState()
            // 1.28.9：建立滚动状态订阅（只订阅一次，滚动开始/结束时各更新一次）
            scrollPause.bind(scrollMonitor)
            // 视图重建（如切换标签返回）时若仍处于座舱态，重放一次车内视角
            if cockpitManaged && cockpitInterior {
                model.setViewMode(.interior)
            }
            if minimalChrome && cockpitOverride {
                model.setViewMode(.interior)
            }
        }
        // 1.28.9：显式订阅滚动状态（只在开始/结束各触发一次，不随每帧 pan 事件重算）
        // 订阅在 onAppear 里建立一次，避免每次 body 重算重复订阅 publisher。
        // 1.19.0：车皮/轮毂/刹车钳变更 → 递增计数，强制本地车模重新解析 GLB
        //（云端车模由 CloudCar3DView 的 updateUIView 检测 carWrap 变化走 setWrap 实时切换）。
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeCarWrap)) { _ in
            wrapRev &+= 1
            // 1.21：换皮 → 用隐藏 window 离屏渲染当前车皮图（本地/云端模式都生效）
            WidgetCarRenderer.shared.requestRender()
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didRequestWidgetCarCapture)) { _ in
            // 回前台：若首页本地车模正挂在 window 上，切固定角度截图供小组件读取
            model.captureWidgetCar()
        }
    }

    private func syncStatus() {
        model.syncStatus(doorsAndWindows)
    }

    private func syncVehicleState() {
        model.syncVehicleState(started: vehicleStarted, driving: wheelsRolling)
    }

    // MARK: 3D / 2D 胶囊滑块

    private var stageModeSlider: some View {
        HStack(spacing: 0) {
            stageSegment(.threeD, title: "3D")
            stageSegment(.twoD, title: "2D")
        }
        .padding(3)
        .background(Color(.secondarySystemBackground).opacity(0.9))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("车模展示模式")
        .accessibilityHint("可在三维车模与二维车图之间切换")
    }

    // MARK: 外 / 内 视角切换（车内视觉）

    private var viewModeSlider: some View {
        HStack(spacing: 0) {
            viewModeSegment(.exterior, title: "外")
            viewModeSegment(.interior, title: "内")
        }
        .padding(3)
        .background(Color(.secondarySystemBackground).opacity(0.9))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(WebTheme.border, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("车模视角")
        .accessibilityHint("可在车外展示与车内座舱视角之间切换")
    }

    private func viewModeSegment(_ segment: Car3DView.ViewMode, title: String) -> some View {
        let selected = model.viewMode == segment
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { model.setViewMode(segment) }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color.white : WebTheme.muted)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(selected ? WebTheme.blue : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title == "外" ? "车外视角" : "车内视角")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func stageSegment(_ segment: StageMode, title: String) -> some View {
        let selected = mode == segment
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                failedFallback2D = false
                stageUse2D = (segment == .twoD)
            }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color.white : WebTheme.muted)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(selected ? WebTheme.blue : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title == "3D" ? "三维车模" : "二维车图")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: 车况联动说明

    /// 1.5.1：3D 舞台下方说明区已整体移除（保持与 2D 车图一致纯净），
    /// 仅保留无障碍描述中的车况摘要朗读。

    /// 车模的无障碍描述（含手势提示与车况摘要）。
    private var accessibilityModelDescription: String {
        var parts: [String] = [
            "\(style.displayName) 三维车模",
            "左右滑动可旋转，双指捏合缩放，双击复位视角",
            "长按车门、尾门或天窗可开合",
            "右上角可在车外展示与车内座舱视角之间切换"
        ]
        parts.append(statusSummaryText)
        return parts.joined(separator: "。")
    }

    /// 车况联动摘要（逐门逐窗 + 灯/车轮状态），供无障碍朗读使用。
    private var statusSummaryText: String {
        let s = doorsAndWindows
        var unlocked: [String] = []
        if s.leftFrontDoorUnlocked { unlocked.append("左前门") }
        if s.rightFrontDoorUnlocked { unlocked.append("右前门") }
        if s.leftRearDoorUnlocked { unlocked.append("左后门") }
        if s.rightRearDoorUnlocked { unlocked.append("右后门") }
        if s.trunkUnlocked { unlocked.append("后备箱") }
        if s.hoodUnlocked { unlocked.append("机盖") }
        var openWindows: [String] = []
        if s.leftFrontWindowOpen { openWindows.append("左前窗") }
        if s.rightFrontWindowOpen { openWindows.append("右前窗") }
        if s.leftRearWindowOpen { openWindows.append("左后窗") }
        if s.rightRearWindowOpen { openWindows.append("右后窗") }
        if s.sunroofOpen { openWindows.append("天窗") }

        let text: String
        if unlocked.isEmpty && openWindows.isEmpty {
            text = "车模与实车一致：车门已锁、车窗已关"
        } else {
            var parts: [String] = []
            if !unlocked.isEmpty { parts.append("未锁：" + unlocked.joined(separator: "、")) }
            if !openWindows.isEmpty { parts.append("未关：" + openWindows.joined(separator: "、")) }
            text = parts.joined(separator: "　")
        }
        // 追加「灯 / 车轮」状态，让用户明确知道车模的动态是由车况驱动的
        let dyn = wheelsRolling ? "行驶中，车轮转动"
            : (vehicleStarted ? "已启动，车灯点亮" : "未启动，车灯熄灭、车轮静止")
        return text + "　·　" + dyn
    }
}
