import Foundation
import UIKit
import CarCore

/// 1.21 小组件/车况卡用车模渲染器（可靠版）。
/// 关键点：RealityKit 的 ARView 必须挂到 window 上才有渲染帧，纯离屏 snapshot 必失败。
/// 因此这里创建一个「隐藏的 UIWindow」，把 Car3DView 挂上去渲染，截图后再销毁。
/// GLBCarModelLoader.load 内部已读当前车皮/轮毂/卡钳，构建即带当前涂装。
final class WidgetCarRenderer {

    static let shared = WidgetCarRenderer()
    private init() {}

    private var hostWindow: UIWindow?
    private var previousKeyWindow: UIWindow?
    private var carView: Car3DView?
    private var isRendering = false
    private var pendingWorkItem: DispatchWorkItem?

    /// 目标尺寸：与旧 2D 小组件图同宽高比（1200:515 ≈ 2.33:1）
    private let targetSize = CGSize(width: 1200, height: 515)
    /// 固定角度：斜俯视侧视，对齐旧 car_yidong.png 视角
    private let fixedAzimuth: Float = 2.35
    private let fixedElevation: Float = 0.52

    /// 请求渲染当前车皮图。debounce 0.5s，失败静默（Widget 回退原图）。
    func requestRender() {
        pendingWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.renderNow() }
        pendingWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func renderNow() {
        guard !isRendering else { return }
        guard let glb = currentGLBName() else { return }
        isRendering = true
        // 记录原 keyWindow，截图后恢复，避免抢走用户焦点
        previousKeyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }

        // 隐藏 window：屏幕外但属于 window 层级，ARView 才会逐帧渲染
        let win = UIWindow(frame: CGRect(origin: CGPoint(x: -4000, y: -4000), size: targetSize))
        win.windowLevel = .normal
        win.backgroundColor = .clear
        hostWindow = win

        let view = Car3DView(frame: CGRect(origin: .zero, size: targetSize))
        view.backgroundColor = .clear
        view.suppressAutoPresentation = true   // 截图要固定角度，不播驶入动画
        carView = view
        win.addSubview(view)
        // makeKeyAndVisible 让 window 进入渲染层级（ARView 才会出帧）。
        // frame 在屏幕外 + 极低 alpha，不会遮挡用户；截图后立即释放。
        win.makeKeyAndVisible()
        win.alpha = 0.01

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let model = Car3DView.buildCarModel(named: glb)
            DispatchQueue.main.async {
                guard let self = self, let model = model else { self?.finish(); return }
                guard view.attach(model) else { self.finish(); return }
                view.setOrbit(azimuth: self.fixedAzimuth, elevation: self.fixedElevation, radius: 4.6)
                view.layoutIfNeeded()
                // 等渲染稳定（隐藏 window 仍需几帧初始化 Metal）
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    view.snapshotForWidget { [weak self] img in
                        guard let self = self else { return }
                        if let img, let png = img.pngData() {
                            let s = SharedStore.loadSettings()
                            SharedStore.saveWidgetCarImage(
                                png,
                                carStyle: s.carModelStyle.rawValue,
                                wrap: SharedStore.loadCarWrap(),
                                wheel: SharedStore.loadWheelStyle(),
                                caliper: SharedStore.loadCaliperColor()
                            )
                        }
                        self.finish()
                    }
                }
            }
        }
    }

    private func finish() {
        carView?.prepareForRemoval()
        carView?.removeFromSuperview()
        carView = nil
        hostWindow?.isHidden = true
        hostWindow = nil
        // 恢复真正的 keyWindow，避免离屏 window 抢走输入焦点
        previousKeyWindow?.makeKeyAndVisible()
        previousKeyWindow = nil
        isRendering = false
    }

    /// 当前车型对应的 GLB 资源名（不带 .glb），与首页本地车模一致。
    private func currentGLBName() -> String? {
        guard let s = SharedStore.loadSettings().carModelStyle.model3DName else { return nil }
        return String(s.dropLast(4))
    }
}
