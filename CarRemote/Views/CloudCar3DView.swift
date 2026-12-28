import SwiftUI
import WebKit
import CarCore

// =============================================================
//  云端 3D 车模（1.15.5）
//  WKWebView 加载 three.js 云端车模页（FOV 10 长焦 + HDR + 我们自己的 14 款 glb）。
//  相比本地 RealityKit：
//   · 车模更大更饱满（长焦相机，参考「岁岁长安」）
//   · 渲染更流畅、不占 App 包体（glb 按需从云端下载并缓存）
//   · 默认停止自动旋转，可拖动/捏合，角度与「岁岁长安」一致
//  保留车况联动：把车门/车窗/灯光/车轮状态通过 JS 注入 window.Car3D.sync()。
// =============================================================

/// 1.27.1：WKWebView 子类，挂进窗口时立即通知 Coordinator 安装「滑动框」。
/// SwiftUI 常在 makeUIView 之后才把视图挂进外层 ScrollView，仅靠 makeUIView 的
/// 异步重试仍会漏装，导致滑车模带动整页滚动。
private final class Car3DGuardWebView: WKWebView {
    var onWindowAttached: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onWindowAttached?() }
    }
}

struct CloudCar3DView: UIViewRepresentable {
    /// 车型代号（c211 / s311 / c589 ...，与 Gallery glb 文件名一致）
    let modelCode: String
    let doorsAndWindows: CarStatus.DoorsAndWindows?
    let lightsOn: Bool
    let wheelsSpinning: Bool
    /// 1.15.7：手机实时天气 code（clear/cloudy/overcast/rain/snow），驱动车模天气场景
    let weather: String
    /// 1.19.0：整车主题涂装 ID（factory / purple_cartoon / ...），为空则原厂
    let carWrap: String
    /// 1.23：车模真正就绪回调（GLB 加载 + 首帧完成）。开屏据此决定何时淡出，
    /// 取代过去的固定计时——解决「云端还没加载好就放人进控车页」。
    var onReady: (() -> Void)? = nil
    /// 1.24：全屏开屏落位参数。传入主页车模舞台在屏幕坐标中的 rect 后，
    /// viewer.js 会按舞台宽高比与屏幕位置精确对齐相机，使车停稳后与主页车模区像素级重合。
    /// nil = 普通主页舞台模式。
    var introStageRect: CGRect? = nil
    /// 1.25：开屏播放期间 / 主页滚动期间暂停 WebGL 渲染，避免两个 3D 实例争 GPU 掉帧
    var paused: Bool = false
    /// 1.26：高清快照缓存 key（车型+车皮+轮毂+卡钳）。非空时：车模就绪后把当前画面
    /// 存到 App 本地缓存，下次进控车页先用缓存图秒开，不必每次重新渲染。
    var snapshotKey: String? = nil
    /// 1.26：开屏（intro）模式下不写缓存 —— 开屏是深色影棚，缓存图与主页白底不一致
    var isIntroStage: Bool = false
    /// 1.27.5：旧舞台基准高度。舞台铺满车况卡上方全部空间后，JS 按实际视口高度 /
    /// 基准高度补偿相机距离，做到「框变大、车模像素大小不变」。
    var baseHeight: CGFloat? = nil

    // 1.25：云端同款 three.js 引擎与全部 GLB/贴图已内置 App，走 carlocal:// 本地协议，
    // 冷启动零网络等待，动画衔接不再受远端下载速度影响。
    private static let localBaseURL = "carlocal://\(CarLocal3DAssetHandler.host)/?model="

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, UIGestureRecognizerDelegate, WKScriptMessageHandler {
        /// viewer.js 就绪时通过 window.webkit.messageHandlers.car3dReady 回调到这里
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "car3dReady" {
                fireReady()
                return
            }
            // 1.26：车已停稳 → 截一张高清图存本地缓存
            if message.name == "car3dSteady" {
                captureSnapshot(after: 0.25)
            }
        }

        weak var webView: WKWebView?
        var lastState: [String: Any] = [:]
        var lastWeather: String = "clear"
        var lastWrap: String = "factory"
        /// 1.27：车牌内容与逐车型微调
        var lastPlate: CarPlateConfig = CarPlateConfig.load()
        var lastPlateTuneJSON: String = "{}"
        var wantPaused: Bool = false
        /// 1.26：高清快照缓存 key / 是否开屏场景
        var snapshotKey: String? = nil
        var isIntroStage: Bool = false
        /// 1.23：车模就绪回调，只触发一次
        var onReady: (() -> Void)?
        private var didFireReady = false
        private func fireReady() {
            guard !didFireReady else { return }
            didFireReady = true
            DispatchQueue.main.async { self.onReady?() }
        }

        /// 1.26：车模就绪后截一张高清画面存到本地缓存（下次冷启动秒开）
        func captureSnapshot(after delay: TimeInterval) {
            guard let webView, let key = snapshotKey, !isIntroStage else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak webView] in
                guard let self, let webView else { return }
                webView.evaluateJavaScript(
                    "window.Car3D && window.Car3D.snapshot ? window.Car3D.snapshot(0.92) : null",
                    completionHandler: { result, _ in
                        guard let s = result as? String,
                              s.hasPrefix("data:image/png;base64,"),
                              let comma = s.firstIndex(of: ",") else { return }
                        let b64 = String(s[s.index(after: comma)...])
                        guard let data = Data(base64Encoded: b64), data.count > 2000 else { return }
                        Car3DSnapshotCache.save(pngData: data, key: key)
                    })
            }
        }

        /// 1.15.9：车模区拖动拦截手势的空回调。手势本体只用于「占用」拖动，
        /// cancelsTouchesInView=false 让触摸继续传给 JS 的 OrbitControls 旋转车模。
        @objc func carPanBlocked(_ gesture: UIPanGestureRecognizer) {}

        /// 1.27.1：车模拖动与外层页面滚动严格互斥，只允许与捏合缩放共存；
        /// 否则 blocker 与 ScrollView.pan 同时识别，滑车模时页面仍会被带着滚。
        weak var blocker: UIPanGestureRecognizer?
        private var guardedScrolls: [ObjectIdentifier] = []

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === blocker, other is UIPanGestureRecognizer {
                if other.view is UIScrollView { return false }
            }
            return true
        }

        /// 1.18.3「滑动框」+ 1.27.1 加固：给所有祖先 UIScrollView 的 pan 加 toFail 依赖，
        /// 且由 Car3DGuardWebView.didMoveToWindow / updateUIView 多次触发直到挂进层级。
        func installScrollGuard(on webView: WKWebView, blocker: UIPanGestureRecognizer, attempt: Int) {
            self.blocker = blocker
            var foundAny = false
            var node: UIView? = webView.superview
            while let cur = node {
                if let scroll = cur as? UIScrollView, scroll !== webView.scrollView {
                    foundAny = true
                    let key = ObjectIdentifier(scroll)
                    if !guardedScrolls.contains(key) {
                        scroll.panGestureRecognizer.require(toFail: blocker)
                        guardedScrolls.append(key)
                    }
                }
                node = cur.superview
            }
            if foundAny { return }
            if attempt < 25 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.installScrollGuard(on: webView, blocker: blocker, attempt: attempt + 1)
                }
            }
        }

        private func stateJSON() -> String {
            (try? JSONSerialization.data(withJSONObject: lastState, options: []))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        }

        /// 把 App 车况同步到云端车模（车门/车窗/灯光/车轮）。
        /// 先写入页面全局变量 window.__pendingState（不依赖 window.Car3D，脚本未加载也能存）；
        /// 若车模已就绪则立即注入，否则由 onCar3DReady 钩子在真正就绪时补发。
        func sync(_ state: [String: Any]) {
            lastState = state
            guard let webView else { return }
            let js = "window.__pendingState=\(stateJSON());"
                + "if(window.Car3D&&window.Car3D.ready)window.Car3D.sync(window.__pendingState);"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        /// 1.15.7：切换天气场景（不重载页面，直接调 JS）。同样先存全局，再视 ready 立即注入。
        func setWeather(_ code: String) {
            lastWeather = code
            guard let webView else { return }
            let js = "window.__pendingWeather='\(code)';"
                + "if(window.Car3D&&window.Car3D.ready)window.Car3D.setWeather(window.__pendingWeather);"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        /// 1.19.0：切换整车主题涂装（不重载车模页面，直接调 JS setWrap）。
        func setWrap(_ wrapId: String) {
            lastWrap = wrapId
            guard let webView else { return }
            let js = "window.__pendingWrap='\(wrapId)';"
                + "if(window.Car3D&&window.Car3D.ready)window.Car3D.setWrap(window.__pendingWrap);"
            webView.evaluateJavaScript(js, completionHandler: nil)
            // 1.28：在线车皮贴图可能还没下载到缓存，就绪后补一次 setWrap 刷新 3D 贴图
            guard let wrap = CarWrapStyle.wrap(for: wrapId), wrap.isOnline,
                  CarWrapCatalogService.cachedTextureURL(for: wrap.id) == nil else { return }
            Task { [weak self, weak webView] in
                let ok = await CarWrapCatalogService.ensureTexture(for: wrap)
                guard ok, let self, let webView else { return }
                await MainActor.run {
                    guard self.lastWrap == wrapId else { return }
                    webView.evaluateJavaScript(
                        "if(window.Car3D&&window.Car3D.ready)window.Car3D.setWrap('\(wrapId)');",
                        completionHandler: nil)
                }
            }
        }

        /// 1.27：把车牌内容注入页面（页面未就绪时先存全局，onCar3DReady 补发）
        func setPlate(_ cfg: CarPlateConfig) {
            lastPlate = cfg
            guard let webView else { return }
            let obj = cfg.jsObject
            let json = (try? JSONSerialization.data(withJSONObject: obj, options: []))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            let js = "window.__pendingPlate=\(json);"
                + "if(window.Car3D&&window.Car3D.ready)window.Car3D.setPlate(window.__pendingPlate);"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        /// 1.27：把当前车型的后/前牌微调注入页面
        func setPlateTune(_ json: String) {
            lastPlateTuneJSON = json
            guard let webView else { return }
            let js = "window.__pendingPlateTune=\(json);"
                + "if(window.Car3D&&window.Car3D.setPlateTune)window.Car3D.setPlateTune(window.__pendingPlateTune);"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        /// 1.27：车牌配置或微调变更时即时刷新（无需重载 WebView）
        @objc func onPlateChanged(_ note: Notification) {
            if let cfg = note.object as? CarPlateConfig {
                setPlate(cfg)
            } else {
                setPlate(CarPlateConfig.load())
            }
        }

        @objc func onPlateTuneChanged(_ note: Notification) {
            if let tune = note.object as? CarPlateConfig.Tune {
                setPlateTune(CarPlateConfig.jsTune(tune))
            } else {
                setPlateTune(CarPlateConfig.jsTune(CarPlateConfig.loadTune(modelCode: currentModelCode)))
            }
        }

        var currentModelCode: String = ""
        var observingPlate = false

        /// 1.25：页面级渲染暂停（滚动/开屏期间不提交 WebGL 帧）
        func setPaused(_ paused: Bool) {
            guard let webView else { return }
            let flag = paused ? "true" : "false"
            webView.evaluateJavaScript("if(window.Car3D&&window.Car3D.setPaused)window.Car3D.setPaused(\(flag));",
                                       completionHandler: nil)
        }

        /// viewer.js 的车模 load 完成后会调用 window.onCar3DReady(code)。
        /// 1.25：本地 carlocal:// 加载极快，钩子必须在 makeUIView 里用
        /// WKUserScript(atDocumentStart:) 提前注入，不能等 didFinish 再装，否则会错过 ready。
        static func readyHookSource() -> String {
            return "window.onCar3DReady=function(){if(window.Car3D){"
                + "if(window.__pendingState)window.Car3D.sync(window.__pendingState);"
                + "if(window.__pendingWeather)window.Car3D.setWeather(window.__pendingWeather);"
                + "if(window.__pendingWrap)window.Car3D.setWrap(window.__pendingWrap);"
                + "if(window.__pendingPlate)window.Car3D.setPlate(window.__pendingPlate);"
                + "if(window.__pendingPlateTune)window.Car3D.setPlateTune(window.__pendingPlateTune);}"
                + "try{window.webkit.messageHandlers.car3dReady.postMessage('ready');}catch(e){}"
                + "};"
                // 1.26：车完全停稳（入场动画结束）时通知 App —— 此时截图才是最终画面，
                // 用于本地高清快照缓存，避免把「行驶中」的帧存进缓存。
                + "window.onCar3DSteady=function(){"
                + "try{window.webkit.messageHandlers.car3dSteady.postMessage('steady');}catch(e){}"
                + "};"
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            self.webView = webView
            // 兜底：注入缓存状态与暂停标记（钩子已在 documentStart 装好）
            sync(lastState)
            setWeather(lastWeather)
            setWrap(lastWrap)
            setPlate(lastPlate)
            setPlateTune(lastPlateTuneJSON)
            setPaused(wantPaused)
            // 缓存秒开兜底：页面可能在本方法执行前就 ready 了（onCar3DReady 已错过），
            // 这里主动查一次，避免开屏永远等不到信号。
            webView.evaluateJavaScript(
                "!!(window.Car3D&&window.Car3D.ready)",
                completionHandler: { [weak self] result, _ in
                    if let ready = result as? Bool, ready { self?.fireReady() }
                })
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // 1.25：本地资源协议 + 提前注入就绪钩子
        config.setURLSchemeHandler(CarLocal3DAssetHandler(), forURLScheme: CarLocal3DAssetHandler.scheme)
        config.userContentController.addUserScript(
            WKUserScript(source: Coordinator.readyHookSource(),
                         injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // 1.23：注册就绪回调通道，viewer.js 的 onCar3DReady 会 postMessage 过来
        config.userContentController.add(context.coordinator, name: "car3dReady")
        // 1.26：车停稳通知（用于高清快照缓存时机）
        config.userContentController.add(context.coordinator, name: "car3dSteady")
        context.coordinator.onReady = onReady
        context.coordinator.snapshotKey = snapshotKey
        context.coordinator.isIntroStage = isIntroStage
        // 允许 file/https 混合；云端页本身是 https
        let webView = Car3DGuardWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.onWindowAttached = { [weak coordinator = context.coordinator, weak webView] in
            guard let coordinator, let webView, let blocker = coordinator.blocker else { return }
            coordinator.installScrollGuard(on: webView, blocker: blocker, attempt: 0)
        }
        context.coordinator.webView = webView
        context.coordinator.lastWeather = weather
        context.coordinator.lastWrap = carWrap.isEmpty ? "factory" : carWrap
        context.coordinator.currentModelCode = modelCode
        context.coordinator.lastPlate = CarPlateConfig.load()
        context.coordinator.lastPlateTuneJSON = CarPlateConfig.jsTune(
            CarPlateConfig.loadTune(modelCode: modelCode))
        if !context.coordinator.observingPlate {
            context.coordinator.observingPlate = true
            NotificationCenter.default.addObserver(
                context.coordinator,
                selector: #selector(Coordinator.onPlateChanged(_:)),
                name: CarPlateConfig.didChange, object: nil)
            NotificationCenter.default.addObserver(
                context.coordinator,
                selector: #selector(Coordinator.onPlateTuneChanged(_:)),
                name: CarPlateConfig.didChangeTune, object: nil)
        }
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isOpaque = false          // 1.26：彻底透明，杜绝白色矩形底
        webView.layer.backgroundColor = UIColor.clear.cgColor
        // 1.27.3：WKWebView 底层默认白色（underPageBackgroundColor），透明页面会透出白框
        if #available(iOS 15.0, *) { webView.underPageBackgroundColor = .clear }
        webView.scrollView.isScrollEnabled = false   // WebView 自身不滚动
        webView.scrollView.bounces = false

        // 1.15.9：拦截车模区的拖动，不让外层 SwiftUI ScrollView 跟着滚。
        // 关键：cancelsTouchesInView=false，触摸仍传给 JS 的 OrbitControls 旋转车模；
        // 手势本身只「占位」，阻止它向下/向上传递到外层滚动视图。
        let blocker = UIPanGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.carPanBlocked(_:)))
        blocker.cancelsTouchesInView = false
        blocker.delegate = context.coordinator
        webView.addGestureRecognizer(blocker)

        // 1.18.3「滑动框」：找到外层 UIScrollView，让它的 pan 必须等 blocker 失败后
        // 才识别——用户在车模上拖动 → blocker 先识别 → 外层 pan 被压制 → 页面不动。
        // 关键：SwiftUI 在 makeUIView 阶段还没把 webView 挂进 ScrollView 层级，
        // 单个 dispatch async 常找不到父 scroll（这正是之前「云端也带动页面」的根因）。
        // 这里带重试，直到挂进层级为止。
        context.coordinator.installScrollGuard(on: webView, blocker: blocker, attempt: 0)

        load(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.snapshotKey = snapshotKey
        context.coordinator.isIntroStage = isIntroStage
        // 1.27.1：视图层级被 SwiftUI 重建/迁移时兜底重装「滑动框」
        if let blocker = context.coordinator.blocker {
            context.coordinator.installScrollGuard(on: webView, blocker: blocker, attempt: 0)
        }
        if context.coordinator.wantPaused != paused {
            context.coordinator.wantPaused = paused
            context.coordinator.setPaused(paused)
        }
        let desired = urlString
        if webView.url?.absoluteString != desired {
            load(webView)
        }
        // 车况真正变化时才注入：避免 updateUIView 每次被调用都做跨进程 evaluateJavaScript
        let state = carState
        if !state.isEmpty,
           !(state as NSDictionary).isEqual(to: context.coordinator.lastState as NSDictionary) {
            context.coordinator.sync(state)
        }
        // 1.15.7：天气变化时实时切换场景（不重载车模页面）
        if context.coordinator.lastWeather != weather {
            context.coordinator.setWeather(weather)
        }
        // 1.19.0：车皮变化时实时切换涂装（不重载车模页面）
        let desiredWrap = carWrap.isEmpty ? "factory" : carWrap
        if context.coordinator.lastWrap != desiredWrap {
            context.coordinator.setWrap(desiredWrap)
        }
        // 1.27：车牌 / 微调变化实时同步（不重载车模页面）
        context.coordinator.currentModelCode = modelCode
        let desiredPlate = CarPlateConfig.load()
        if context.coordinator.lastPlate != desiredPlate {
            context.coordinator.setPlate(desiredPlate)
        }
        let desiredTune = CarPlateConfig.jsTune(CarPlateConfig.loadTune(modelCode: modelCode))
        if context.coordinator.lastPlateTuneJSON != desiredTune {
            context.coordinator.setPlateTune(desiredTune)
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        if coordinator.observingPlate {
            coordinator.observingPlate = false
            NotificationCenter.default.removeObserver(coordinator, name: CarPlateConfig.didChange, object: nil)
            NotificationCenter.default.removeObserver(coordinator, name: CarPlateConfig.didChangeTune, object: nil)
        }
    }

    private var urlString: String {
        // 1.25：走内置 carlocal://，不再有网络往返；weather 仍走 JS 实时切换避免重载
        var url = Self.localBaseURL + modelCode
        if let r = introStageRect, r.width > 0, r.height > 0 {
            let screen = UIScreen.main.bounds
            url += "&intro=1"
                + "&stageTop=\(Int(max(0, r.origin.y)))"
                + "&stageHeight=\(Int(r.height))"
                + "&stageWidth=\(Int(r.width))"
                + "&screenHeight=\(Int(screen.height))"
        }
        if introStageRect == nil, let baseHeight, baseHeight > 0 {
            url += "&baseH=\(Int(baseHeight.rounded()))"
        }
        return url
    }

    private func load(_ webView: WKWebView) {
        guard let url = URL(string: urlString) else { return }
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10))
    }

    /// 组装车况字典（键名与 viewer.js 的 sync 对应；只传车门，动画名不存在时 JS 端会忽略）
    private var carState: [String: Any] {
        var s: [String: Any] = [:]
        if let d = doorsAndWindows {
            s["doorFL"] = d.leftFrontDoorUnlocked
            s["doorFR"] = d.rightFrontDoorUnlocked
            s["doorRL"] = d.leftRearDoorUnlocked
            s["doorRR"] = d.rightRearDoorUnlocked
            s["trunk"] = d.trunkUnlocked
            s["hood"] = d.hoodUnlocked
            s["sunroof"] = d.sunroofOpen
        }
        return s
    }
}
