import SwiftUI
import UIKit
import AVFoundation
import CarCore

// MARK: - 1.30.0 动态视频壁纸（全屏铺满，贯穿五个 Tab）

/// 全局唯一视频壁纸播放器控制器：切 Tab / 切页面不重建 player，
/// 夜间模式、退后台、切回内置壁纸时统一 pause 并释放 AVPlayerItem。
final class VideoWallpaperController {
    static let shared = VideoWallpaperController()

    private var player: AVPlayer?
    private var layer: AVPlayerLayer?
    private var inForeground = true
    private var nightMode = false
    private var mode: String = SharedStore.loadWallpaperMode()

    private init() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(itemDidEnd(_:)),
            name: .AVPlayerItemDidPlayToEndTime, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(didEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(willEnterForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(wallpaperDidChange(_:)),
            name: SharedStore.didChangeWallpaperMode, object: nil
        )
    }

    func attach(_ container: UIView) {
        let layer = AVPlayerLayer()
        // 唯一正确做法：等比放大居中裁剪铺满，不做任何 transform 缩放
        layer.videoGravity = .resizeAspectFill
        layer.frame = container.bounds
        layer.backgroundColor = UIColor.clear.cgColor
        container.layer.insertSublayer(layer, at: 0)
        self.layer = layer
        sync()
    }

    func detach(_ container: UIView) {
        layer?.removeFromSuperlayer()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        layer = nil
    }

    func layout(_ container: UIView) {
        layer?.frame = container.bounds
    }

    func setNightMode(_ night: Bool) {
        guard nightMode != night else { return }
        nightMode = night
        sync()
    }

    @objc private func itemDidEnd(_ note: Notification) {
        guard let item = player?.currentItem, note.object as? AVPlayerItem === item else { return }
        item.seek(to: .zero) { [weak self] _ in
            guard let self, self.shouldPlay else { return }
            self.player?.play()
        }
    }

    @objc private func didEnterBackground() {
        inForeground = false
        sync()
    }

    @objc private func willEnterForeground() {
        inForeground = true
        sync()
    }

    @objc private func wallpaperDidChange(_ note: Notification) {
        mode = note.object as? String ?? SharedStore.loadWallpaperMode()
        sync()
    }

    private var shouldPlay: Bool {
        mode == "video" && !nightMode && inForeground && SharedStore.videoWallpaperURL != nil
    }

    private func sync() {
        let url = SharedStore.videoWallpaperURL
        let available = url.flatMap { FileManager.default.fileExists(atPath: $0.path) } ?? false
        guard mode == "video", available, !nightMode, let url else {
            // 夜间模式或无壁纸：隐藏视频层并 pause、移除 item，回到纯色底
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            layer?.isHidden = true
            return
        }
        if player == nil {
            let p = AVPlayer(url: url)
            p.isMuted = true          // iOS 静音键不影响 AVPlayer，必须显式静音
            p.actionAtItemEnd = .none
            player = p
            layer?.player = p
        }
        layer?.isHidden = false
        // frame 为 .zero 时起播会得到黑帧，等首帧布局完成后再 play
        guard let layer, layer.frame.width > 1, layer.frame.height > 1 else { return }
        if shouldPlay {
            if player?.rate == 0 { player?.play() }
        } else {
            player?.pause()
        }
    }
}

/// 全屏视频壁纸宿主：挂在根视图最底层，覆盖五个 Tab 与状态栏。
struct VideoWallpaperHostView: UIViewRepresentable {
    @EnvironmentObject private var themeManager: ThemeManager

    func makeCoordinator() -> Coordinator { Coordinator() }
    struct Coordinator {}

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: UIScreen.main.bounds)
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        VideoWallpaperController.shared.attach(v)
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        VideoWallpaperController.shared.setNightMode(themeManager.theme == .dark)
        VideoWallpaperController.shared.layout(uiView)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        VideoWallpaperController.shared.detach(uiView)
    }

    func makeCoordinator() -> () { () }
}

// MARK: - 底部 Tab 栏跟随视频壁纸

/// 视频壁纸下 Tab 栏上透明 → 下 0x66FFFFFF 渐变，任意画面上图标/文字清晰可读；
/// 夜间模式或无壁纸时立即复原，不残留灰影。
struct TabBarWallpaperConfigurator: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ vc: Controller, context: Context) { vc.apply() }

    final class Controller: UIViewController {
        private let gradientTag = 91830

        /// 从 keyWindow 递归定位当前 UITabBarController 的 tabBar（SwiftUI TabView 的
        /// background 表示视图不一定是 tabBarController 的 child，直接用 tabBarController 可能为 nil）
        private static func findTabBar() -> UITabBar? {
            let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow })
            guard let root = window?.rootViewController else { return nil }
            func dig(_ vc: UIViewController) -> UITabBar? {
                if let tab = vc as? UITabBarController { return tab.tabBar }
                for child in vc.children {
                    if let found = dig(child) { return found }
                }
                return vc.presentedViewController.flatMap(dig)
            }
            return dig(root)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        func apply() {
            guard let bar = Self.findTabBar() else { return }
            bar.subviews.first(where: { $0.tag == gradientTag })?.removeFromSuperview()
            if WebTheme.videoWallpaperActive {
                bar.backgroundImage = UIImage()
                bar.shadowImage = UIImage()
                bar.isTranslucent = true
                bar.barTintColor = .clear
                let grad = UIView(frame: bar.bounds)
                grad.tag = gradientTag
                grad.isUserInteractionEnabled = false
                grad.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                let layer = CAGradientLayer()
                layer.frame = grad.bounds
                layer.colors = [UIColor.clear.cgColor, UIColor(white: 1, alpha: 0.4).cgColor]
                layer.locations = [0, 1]
                grad.layer.addSublayer(layer)
                bar.insertSubview(grad, at: 0)
            } else {
                bar.backgroundImage = nil
                bar.shadowImage = nil
                bar.barTintColor = nil
            }
        }
    }
}
