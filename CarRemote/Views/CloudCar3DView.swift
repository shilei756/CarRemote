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

    // 云端车模页地址（WorkBuddy 托管，sharecode 为访问凭据，必须原样保留）
    private static let baseURL = "https://a7b99f27f9c8c3661.app.workbuddy.host/"
    private static let shareCode = "65NAQRQKFS"
    /// 缓存破坏参数：改动云端 viewer.js 后递增，强制 WKWebView 重新拉取最新取景算法，
    /// 避免用户设备缓存旧版（旧版用包围球算距离，车模只有画布 30% 大小）。
    private static let assetVer = "20261205a"

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var lastState: [String: Any] = [:]

        /// 把 App 车况同步到云端车模（车门/车窗/灯光/车轮）
        func sync(_ state: [String: Any]) {
            guard let webView else { return }
            // 等页面 ready 后再注入；未 ready 时存起来，ready 时补发
            lastState = state
            guard let json = try? JSONSerialization.data(withJSONObject: state, options: []),
                  let js = String(data: json, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.Car3D && window.Car3D.sync(\(js))", completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            self.webView = webView
            // 页面加载完成后补发一次车况
            guard let json = try? JSONSerialization.data(withJSONObject: lastState, options: []),
                  let js = String(data: json, encoding: .utf8), !lastState.isEmpty else { return }
            webView.evaluateJavaScript("window.Car3D && window.Car3D.sync(\(js))", completionHandler: nil)
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // 允许 file/https 混合；云端页本身是 https
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false   // 车模区不吃滚动，纵向滑动透传给页面
        webView.scrollView.bounces = false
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
    }

    private var urlString: String {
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
