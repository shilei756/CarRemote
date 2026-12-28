import SwiftUI
import UIKit
import Combine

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
    @Published private(set) var isScrolling = false
    /// 1.28.9：供车模舞台订阅一次即可（避免 body 每次重算重复订阅）
    /// 计算属性：不在 init 中访问 $isScrolling，规避 Swift 存储属性初始化顺序报错
    var scrollingPublisher: AnyPublisher<Bool, Never> { $isScrolling.eraseToAnyPublisher() }

    /// 1.28.9：pan.changed 在 120Hz 设备上每秒触发 120 次，@Published 即使同值也会
    /// 发送 objectWillChange，导致订阅者反复被唤醒。只在状态真正翻转时发一次。
    func setScrolling(_ value: Bool) {
        guard isScrolling != value else { return }
        isScrolling = value
    }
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
                // 120Hz 下 pan.changed 每秒 120 次；已进入滚动态就直接返回，避免重复入栈
                if monitor?.isScrolling == true { return }
                monitor?.setScrolling(true)
            case .ended, .cancelled, .failed:
                // 手指抬起后仍有惯性滚动；持续检查直到 scrollView 真正停下再恢复，
                // 避免惯性阶段提前恢复渲染掉帧，也避免旧版只查一次导致永久暂停。
                monitor?.setScrolling(true)
                waitForScrollEnd(attempt: 0)
            default:
                break
            }
        }

        private func waitForScrollEnd(attempt: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, let s = self.scroll else { return }
                if s.isDragging || s.isDecelerating {
                    if attempt < 120 { self.waitForScrollEnd(attempt: attempt + 1) }
                } else {
                    self.monitor?.setScrolling(false)
                }
            }
        }

        deinit {
            if let pan { pan.removeTarget(self, action: #selector(panChanged(_:))) }
        }
    }
}
