import UIKit
import CarCore

// MARK: - 触控震动反馈（「我的」可开关并调节强度）

/// 三档震动力度，映射系统 Taptic Engine 的轻/中/重反馈。
enum HapticsIntensity: Int, CaseIterable, Identifiable {
    case light = 0
    case medium = 1
    case strong = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .light: return "轻"
        case .medium: return "标准"
        case .strong: return "强"
        }
    }

    var style: UIImpactFeedbackGenerator.FeedbackStyle {
        switch self {
        case .light: return .light
        case .medium: return .medium
        case .strong: return .heavy
        }
    }

    var intensity: CGFloat {
        switch self {
        case .light: return 0.35
        case .medium: return 0.70
        case .strong: return 1.0
        }
    }

    static func from(raw: Double) -> HapticsIntensity {
        if raw >= 0.85 { return .strong }
        if raw >= 0.5 { return .medium }
        return .light
    }
}

/// 全局触控震动管理：
/// 1. 通过交换 `UIApplication.sendEvent(_:)` 拦截全 App 的真实点按（SwiftUI Button / Toggle / 列表行 / TabBar 全覆盖），
///    用「按下→抬起位移 < 12pt 且时长 < 0.6s」区分点按与滑动，滑动页面不会连震。
/// 2. 控车结果 Toast 追加成功/失败通知震动；设置页调强度时给一次即时预览。
final class HapticsManager {
    static let shared = HapticsManager()

    private var installed = false
    private var lastFireAt: TimeInterval = 0
    fileprivate var touchStart: CGPoint?
    fileprivate var touchStartedAt: TimeInterval = 0
    private var generators: [Int: UIImpactFeedbackGenerator] = [:]
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private init() {}

    /// 在 App 启动时调用一次（不请求任何权限，震动无需授权）。
    static func install() { shared.installOnce() }

    private func installOnce() {
        guard !installed else { return }
        installed = true
        let cls = UIApplication.self
        guard let original = class_getInstanceMethod(cls, #selector(UIApplication.sendEvent(_:))),
              let swapped = class_getInstanceMethod(cls, #selector(UIApplication.haptic_sendEvent(_:))) else { return }
        method_exchangeImplementations(original, swapped)
    }

    /// 当前开关与强度（每次读取最新 SharedStore，改完设置立即生效）。
    private static var currentLevel: HapticsIntensity? {
        let s = SharedStore.loadSettings()
        return s.hapticsEnabled ? HapticsIntensity.from(raw: s.hapticsIntensity) : nil
    }

    /// 普通点按震动（120ms 节流，避免与结果通知震动叠加）。
    static func tap() {
        guard let level = currentLevel else { return }
        shared.fire(level: level, minimumGap: 0.12)
    }

    /// 设置页选择强度后的即时预览（即使总开关关闭，也只按开关状态决定是否预览）。
    static func preview(_ level: HapticsIntensity) {
        guard currentLevel != nil else { return }
        shared.fire(level: level, minimumGap: 0)
    }

    /// 控车执行结果的成功 / 失败震动。
    static func notify(isError: Bool) {
        guard let level = currentLevel else { return }
        let now = Date.timeIntervalSinceReferenceDate
        guard now - shared.lastFireAt >= 0.12 else { return }
        shared.lastFireAt = now
        if isError {
            shared.notificationGenerator.notificationOccurred(.error)
        } else if level == .light {
            shared.fireGenerator(for: .light, intensity: HapticsIntensity.light.intensity)
        } else {
            shared.notificationGenerator.notificationOccurred(.success)
        }
    }

    private func fire(level: HapticsIntensity, minimumGap: TimeInterval) {
        let now = Date.timeIntervalSinceReferenceDate
        guard now - lastFireAt >= minimumGap else { return }
        lastFireAt = now
        fireGenerator(for: level.style, intensity: level.intensity)
    }

    private func fireGenerator(for style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat) {
        let gen: UIImpactFeedbackGenerator
        if let cached = generators[style.rawValue] {
            gen = cached
        } else {
            let g = UIImpactFeedbackGenerator(style: style)
            g.prepare()
            generators[style.rawValue] = g
            gen = g
        }
        gen.impactOccurred(intensity: intensity)
        // 复位准备状态，下一次点按零延迟
        gen.prepare()
    }

    fileprivate func recordTouchBegan(_ touch: UITouch) {
        touchStart = touch.location(in: nil)
        touchStartedAt = Date.timeIntervalSinceReferenceDate
    }

    fileprivate func handleTouchEnded(_ touch: UITouch) {
        guard let start = touchStart else { return }
        let end = touch.location(in: nil)
        let moved = hypot(end.x - start.x, end.y - start.y)
        let elapsed = Date.timeIntervalSinceReferenceDate - touchStartedAt
        touchStart = nil
        // 滑动 / 长按 / 拖动不震动，只给真实点按触感
        guard moved < 12, elapsed < 0.6 else { return }
        Self.tap()
    }
}

extension UIApplication {
    @objc dynamic func haptic_sendEvent(_ event: UIEvent) {
        // 交换后这里调用的是系统原始 sendEvent:
        haptic_sendEvent(event)
        guard event.type == .touches, let touch = event.allTouches?.first else { return }
        switch touch.phase {
        case .began:
            HapticsManager.shared.recordTouchBegan(touch)
        case .ended:
            HapticsManager.shared.handleTouchEnded(touch)
        case .cancelled:
            HapticsManager.shared.touchStart = nil
        default:
            break
        }
    }
}
