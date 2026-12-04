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

struct CloudCar3DView: UIViewRepresentable {
    /// 车型代号（c211 / s311 / c589 ...，与 Gallery glb 文件名一致）
    let modelCode: String
    let doorsAndWindows: CarStatus.DoorsAndWindows?
    let lightsOn: Bool
    let wheelsSpinning: Bool
    /// 1.15.7：手机实时天气 code（clear/cloudy/overcast/rain/snow），驱动车模天气场景
    let weather: String

    // 云端车模页地址（WorkBuddy 托管，sharecode 为访问凭据，必须原样保留）
    private static let baseURL = "https://a7b99f27f9c8c3661.app.workbuddy.host/"
    private static let shareCode = "65NAQRQKFS"
    /// 缓存破坏参数：改动云端 viewer.js 后递增，强制 WKWebView 重新拉取最新取景算法，
    /// 避免用户设备缓存旧版（旧版用包围球算距离，车模只有画布 30% 大小）。
    private static let assetVer = "20261205d"

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, UIGestureRecognizerDelegate {
        weak var webView: WKWebView?
        var lastState: [String: Any] = [:]
        var lastWeather: String = "clear"

        /// 1.15.9：车模区拖动拦截手势的空回调。手势本体只用于「占用」拖动，
        /// cancelsTouchesInView=false 让触摸继续传给 JS 的 OrbitControls 旋转车模。
        @objc func carPanBlocked(_ gesture: UIPanGestureRecognizer) {}

        /// 与 WKWebView 内部手势共存，保证 JS 仍能收到 touch 做车模旋转。
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            return true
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

        /// viewer.js 的车模 load 完成后会调用 window.onCar3DReady(code)。
        /// 页面脚本是串行异步注入的，didFinish 时 window.Car3D 还没定义，
        /// 所以必须挂这个钩子，在车模真正就绪时把缓存的车况+天气补发进去，
        /// 否则「天气比 glb 先返回」时注入丢失、天气永远停在默认晴天。
        private func installReadyHook(on webView: WKWebView) {
            let js = "window.onCar3DReady=function(){if(window.Car3D){"
                + "if(window.__pendingState)window.Car3D.sync(window.__pendingState);"
                + "if(window.__pendingWeather)window.Car3D.setWeather(window.__pendingWeather);}};"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            self.webView = webView
            // 先装就绪钩子，再推当前缓存：此刻脚本多半还没加载，赋值会成功、注入被短路，
            // 等 onCar3DReady 触发时由钩子完成真正的注入。
            installReadyHook(on: webView)
            sync(lastState)
            setWeather(lastWeather)
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // 允许 file/https 混合；云端页本身是 https
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.lastWeather = weather
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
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

        // 下一个 runloop 找到外层 UIScrollView，让它的 pan 与本拦截手势互斥：
        // 用户在车模上拖动 → blocker 先识别 → 外层 pan 被系统压制 → 页面不动。
        DispatchQueue.main.async {
            var view: UIView? = webView.superview
            while let v = view {
                if let scroll = v as? UIScrollView {
                    // panGestureRecognizer 非 Optional，直接 require(toFail:)（Swift 5.9+ 新名）
                    scroll.panGestureRecognizer.require(toFail: blocker)
                    break
                }
                view = v.superview
            }
        }

        load(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let desired = urlString
        if webView.url?.absoluteString != desired {
            load(webView)
        }
        // 车况变化时注入
        let state = carState
        if !state.isEmpty {
            context.coordinator.sync(state)
        }
        // 1.15.7：天气变化时实时切换场景（不重载车模页面）
        if context.coordinator.lastWeather != weather {
            context.coordinator.setWeather(weather)
        }
    }

    private var urlString: String {
        // weather 不放 URL：天气变化走 JS setWeather 实时切换，避免重载页面重新下载 glb。
        // 首屏天气由 Coordinator.didFinish 里补发 setWeather(lastWeather) 保证。
        Self.baseURL + "?sharecode=\(Self.shareCode)&model=\(modelCode)&v=\(Self.assetVer)"
    }

    private func load(_ webView: WKWebView) {
        guard let url = URL(string: urlString) else { return }
        // 用 init 后首次加载忽略本地缓存，确保拿到最新 viewer.js 取景算法；
        // 之后正常缓存，避免每次进页面都重新下载 3MB+ 的 glb。
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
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
