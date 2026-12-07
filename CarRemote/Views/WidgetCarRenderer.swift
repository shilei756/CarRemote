import Foundation
import UIKit
import CarCore

/// 1.20 小组件/车况卡用车模渲染器。
/// 用独立 Car3DView（nonAR 离屏）加载当前车型 GLB（GLBCarModelLoader 内部已读当前车皮/
/// 轮毂/卡钳），固定到与旧 2D 图一致的斜俯视侧视角度，snapshot 成 PNG 写入 App Group。
/// Widget 扩展读不到实时 3D，只能读这张静态图，因此换车皮后回一次 App 即刷新。
final class WidgetCarRenderer {

    static let shared = WidgetCarRenderer()
    private init() {}

    private var offscreen: Car3DView?
    private var isRendering = false
    /// 防止频繁触发（换皮连点）合并为一次
    private var pendingWorkItem: DispatchWorkItem?

    /// 目标尺寸：与旧 2D 小组件图同一宽高比（1200:515 ≈ 2.33:1）
    private let targetSize = CGSize(width: 1200, height: 515)

    /// 固定角度：斜俯视侧视（车头偏左、可见车顶与前侧），对齐旧 car_yidong.png 视角。
    /// azimuth 用本地车模约定（弧度）；elevation 取上限附近看车顶。
    private let fixedAzimuth: Float = 2.35
    private let fixedElevation: Float = 0.52

    /// 请求渲染当前车皮图。debounce 0.4s，失败静默（Widget 回退原图）。
    func requestRender() {
        pendingWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.renderNow() }
        pendingWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func renderNow() {
        guard !isRendering else { return }
        guard let glb = currentGLBName() else { return }
        isRendering = true

        let view = Car3DView(frame: CGRect(origin: .zero, size: targetSize))
        view.backgroundColor = .clear
        offscreen = view

        // 构建车模（后台），GLBCarModelLoader.load 内部已读 SharedStore 车皮/轮毂/卡钳
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let model = Car3DView.buildCarModel(named: glb)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let model = model else { self?.finish(); return }
                guard view.attach(model) else { self.finish(); return }
                view.enableShowcase(initialAzimuth: self.fixedAzimuth)
                view.setOrbit(azimuth: self.fixedAzimuth, elevation: self.fixedElevation)
                view.layoutIfNeeded()
                // 等两帧确保 Metal 渲染完成再截图
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    view.snapshotForWidget { [weak self] img in
                        if let img, let png = img.pngData() {
                            let settings = SharedStore.loadSettings()
                            SharedStore.saveWidgetCarImage(
                                png,
                                carStyle: settings.carModelStyle.rawValue,
                                wrap: SharedStore.loadCarWrap(),
                                wheel: SharedStore.loadWheelStyle(),
                                caliper: SharedStore.loadCaliperColor()
                            )
                        }
                        self?.finish()
                    }
                }
            }
        }
    }

    private func finish() {
        offscreen?.prepareForRemoval()
        offscreen = nil
        isRendering = false
    }

    /// 当前车型对应的 GLB 资源名（不带 .glb），与首页本地车模一致。
    private func currentGLBName() -> String? {
        guard let s = SharedStore.loadSettings().carModelStyle.model3DName else { return nil }
        return String(s.dropLast(4)) // 去掉 .glb
    }
}
