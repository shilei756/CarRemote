import SwiftUI
import UIKit

// =============================================================
// 控车页滑动掉帧根治（1.13.1）
//
// 根因：控车页内嵌的 RealityKit ARView 会以屏幕刷新率（60fps）持续做
// PBR + clearcoat + IBL 渲染。当用户在 ScrollView 上下滑动时，Metal 渲染
// 与 UI 合成争抢 GPU / 主线程，表现为「只有控车页滑起来卡卡的、掉帧」，
// 而其他没有 3D 车模的页面（车况/油耗/维保/我的）完全流畅。
//
// 做法：在 ScrollView 内容里放一个零尺寸的探针 UIView，它找到父级
// UIScrollView，监听其 panGestureRecognizer 的状态：
//   - 用户开始拖动/惯性滚动 → isScrolling = true
//   - 滚动结束 → isScrolling = false
// 车模舞台读这个状态，在滚动期间暂停 ARView 渲染 session 与逐帧订阅，
// 滚动停下立即恢复。画面内容不变、画质不降，只是「滑动时不去渲染它」。
// =============================================================

/// 全局滚动状态（控车页一份即可，随视图树注入）
final class ScrollActivityMonitor: ObservableObject {
    @Published var isScrolling = false
}

/// 可选环境注入：未注入时为 nil，避免其他页面（车库/CAKOCHE）因缺对象崩溃
private struct ScrollMonitorKey: EnvironmentKey {
    static let defaultValue: ScrollActivityMonitor? = nil
}

extension EnvironmentValues {
    var scrollMonitor: ScrollActivityMonitor? {
        get { self[ScrollMonitorKey.self] }
        set { self[ScrollMonitorKey.self] = newValue }
    }
}

extension View {
    /// 注入控车页滚动状态，供子树中的 3D 车模暂停渲染
    func scrollMonitor(_ monitor: ScrollActivityMonitor) -> some View {
        environment(\.scrollMonitor, monitor)
    }
}

/// 塞进 ScrollView 内容里的探针：监听父 UIScrollView 的拖拽状态。
/// 不修改 ScrollView 的 delegate，不影响 .refreshable / 滚动手势本身。
struct ScrollActivityProbe: UIViewRepresentable {
    @ObservedObject var monitor: ScrollActivityMonitor

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        context.coordinator.monitor = monitor
        v.onAttach = { [weak coordinator = context.coordinator] scrollView in
            coordinator?.attach(to: scrollView)
        }
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        context.coordinator.monitor = monitor
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // MARK: 探针 UIView

    final class ProbeView: UIView {
        var onAttach: ((UIScrollView) -> Void)?
        private var didAttach = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !didAttach else { return }
            // 延迟到下一轮 runloop：此时视图已完整挂进 UIScrollView 层级
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var candidate: UIView? = self.superview
                while let current = candidate {
                    if let scroll = current as? UIScrollView {
                        self.didAttach = true
                        self.onAttach?(scroll)
                        return
                    }
                    candidate = current.superview
                }
            }
        }
    }

    // MARK: 协调器：观察 pan 状态

    final class Coordinator: NSObject {
        weak var monitor: ScrollActivityMonitor?
        private weak var pan: UIPanGestureRecognizer?
        private weak var scroll: UIScrollView?

        func attach(to scrollView: UIScrollView) {
            scroll = scrollView
            let p = scrollView.panGestureRecognizer
            pan = p
            p.addTarget(self, action: #selector(panChanged(_:)))
        }

        @objc private func panChanged(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began, .changed:
                monitor?.isScrolling = true
            case .ended, .cancelled, .failed:
                // 手指抬起后仍有惯性滚动；延迟到 scrollView 真正停下再恢复，
                // 避免惯性阶段提前恢复渲染又掉帧。
                monitor?.isScrolling = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    guard let self, let s = self.scroll, !s.isDragging, !s.isDecelerating else { return }
                    self.monitor?.isScrolling = false
                }
            default:
                break
            }
        }

        deinit {
            if let pan { pan.removeTarget(self, action: #selector(panChanged(_:))) }
        }
    }
}
