import SwiftUI
import WebKit
import CarCore

// =============================================================
//  行车轨迹回放（高德网页版，免 Key）
//  · 底图：高德网页瓦片（GCJ-02，免 Key），Leaflet 内联在 HTML 里
//  · 轨迹：车联网 points（GCJ-02）真实连线，与高德同坐标系无需转换
//  · 灰底完整轨迹 + 蓝色已走轨迹 + 小车图标沿线移动 + 起终点标注
//  · 播放/暂停/1x/2x/4x 倍速，进度条可拖动
// =============================================================

// MARK: - 高德地图 WebView（UIViewRepresentable）

private struct AmapTrackMapView: UIViewRepresentable {
    let record: TripRecord
    let progress: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: conf)
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.isOpaque = false
        web.backgroundColor = UIColor(white: 0.043, alpha: 1) // #0b0f14
        context.coordinator.webView = web
        context.coordinator.record = record
        web.navigationDelegate = context.coordinator   // 必须在 load 之前设置

        // 把 leaflet.js / leaflet.css 内联进 HTML，做成完全自包含页，零路径依赖
        let html = Self.buildHTML()
        web.loadHTMLString(html, baseURL: URL(string: "https://uri.amap.com/"))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let coord = context.coordinator
        coord.record = record
        coord.currentProgress = progress
        // 轨迹数据仅在首次或行程变化时注入
        let sig = "\(record.id)-\(record.points.count)"
        if coord.lastSig != sig {
            coord.lastSig = sig
            if coord.ready { coord.injectTrack(record) }
        }
        // 进度变化同步小车位置（加载完成后再调，避免 JS 未就绪）
        if coord.ready { coord.setProgress(progress) }
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.ready = false
    }

    /// 从 bundle 读资源：兼容 XcodeGen 把 Resources 内容打进 "TrackMap/" 子目录或直接放根目录
    private static func bundleText(_ name: String, _ ext: String) -> String {
        let candidates = [
            Bundle.main.path(forResource: name, ofType: ext, inDirectory: "TrackMap"),
            Bundle.main.path(forResource: name, ofType: ext),
            Bundle.main.path(forResource: "TrackMap/\(name)", ofType: ext)
        ]
        for path in candidates.compactMap({ $0 }) {
            if let s = try? String(contentsOfFile: path, encoding: .utf8) { return s }
        }
        return ""
    }

    private static func buildHTML() -> String {
        var html = bundleText("track_map", "html")
        if html.isEmpty { return fallbackHTML }
        let js = bundleText("leaflet", "js")
        let css = bundleText("leaflet", "css")
        html = html.replacingOccurrences(of: "/*__LEAFLET_JS__*/", with: js)
        html = html.replacingOccurrences(of: "/*__LEAFLET_CSS__*/", with: css)
        return html
    }

    /// 极端情况下资源缺失时的最小可用页（仍用高德瓦片，但无 Leaflet 则提示）
    private static let fallbackHTML = """
    <!DOCTYPE html><html><head><meta charset="utf-8"><style>
    body{margin:0;background:#0b0f14;color:#889;font:14px -apple-system,sans-serif;display:flex;align-items:center;justify-content:center;height:100vh}
    </style></head><body>地图资源加载失败</body></html>
    """

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var webView: WKWebView?
        var ready = false
        var lastSig: String?
        var record: TripRecord?
        var currentProgress: Double = 0

        override init() { super.init() }

        /// 把轨迹点序列化成 {points,start,end} JSON，供网页 setTrack 使用
        private func trackJSON(_ record: TripRecord) -> String {
            let pts = record.points.filter { $0.isValid }.map { [$0.latitude, $0.longitude] }
            let start: [Double]? = {
                guard let p = record.startCoordinate, p.isValid else { return nil }
                return [p.latitude, p.longitude]
            }()
            let end: [Double]? = {
                guard let p = record.endCoordinate, p.isValid else { return nil }
                return [p.latitude, p.longitude]
            }()
            let obj: [String: Any] = ["points": pts, "start": start as Any, "end": end as Any]
            return (try? JSONSerialization.data(withJSONObject: obj, options: [])).flatMap {
                String(data: $0, encoding: .utf8)
            } ?? "{\"points\":[]}"
        }

        func injectTrack(_ record: TripRecord) {
            let json = trackJSON(record)
            run("window.TrackAPI&&window.TrackAPI.setTrack(\(json));")
        }

        func setProgress(_ p: Double) {
            run("window.TrackAPI&&window.TrackAPI.setProgress(\(p));")
        }

        private func run(_ js: String) {
            guard let web = webView, ready else { return }
            web.evaluateJavaScript(js, completionHandler: nil)
        }

        // 页面加载完成（JS 已就绪）后，补发当前轨迹与进度
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            if let rec = record {
                webView.evaluateJavaScript("window.TrackAPI&&window.TrackAPI.setTrack(\(trackJSON(rec)));", completionHandler: nil)
            }
            webView.evaluateJavaScript("window.TrackAPI&&window.TrackAPI.setProgress(\(currentProgress));", completionHandler: nil)
        }
    }
}

// MARK: - 回放页

struct TrackReplayView: View {
    let record: TripRecord
    @Environment(\.dismiss) private var dismiss

    @State private var progress: Double = 0
    @State private var isPlaying = false
    @State private var speed: Double = 1.0
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var hasTrack: Bool { record.points.filter { $0.isValid }.count >= 2 }

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                if !hasTrack {
                    EmptyStateView(systemImage: "map", title: "暂无轨迹点",
                                   message: "这段行程车联网未上报经纬度，无法绘制路径")
                } else {
                    VStack(spacing: 0) {
                        AmapTrackMapView(record: record, progress: progress)
                            .frame(maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 14)
                            .padding(.top, 10)

                        replayControls
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                    }
                }
            }
            .inlineTitle("轨迹回放 · 高德")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(WebTheme.blue)
                }
            }
            .onReceive(timer) { _ in
                guard isPlaying, hasTrack else { return }
                progress += 0.1 / 12.0 * speed
                if progress >= 1 {
                    progress = 1
                    isPlaying = false
                }
            }
            .onAppear { progress = 0; isPlaying = true }
            .onDisappear { isPlaying = false }
        }
    }

    private var replayControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                replayStat(title: "里程", value: record.mileage.map { CarStatus.format($0) + " km" } ?? "--")
                replayStat(title: "耗时", value: record.spendTime.map { CarStatus.format($0) + " 分" } ?? "--")
                replayStat(title: "均速", value: record.avgSpeed.map { CarStatus.format($0) + " km/h" } ?? "--")
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 18) {
                Button {
                    if progress >= 1 { progress = 0 }
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(WebTheme.blue)
                }
                .accessibilityLabel(isPlaying ? "暂停回放" : "播放回放")

                Slider(value: $progress, in: 0...1)
                    .tint(WebTheme.blue)
                    .onChange(of: progress) { _ in isPlaying = false }

                Button {
                    speed = speed == 1 ? 2 : (speed == 2 ? 4 : 1)
                } label: {
                    Text("\(Int(speed))x")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(WebTheme.blue)
                        .frame(width: 38, height: 30)
                        .background(WebTheme.blue.opacity(0.12), in: Capsule())
                }
                .accessibilityLabel("切换回放倍速")
            }

            Text("起点：\(record.startAddress)　→　终点：\(record.endAddress)")
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.muted)
                .lineLimit(1)
        }
    }

    private func replayStat(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 10)).foregroundStyle(WebTheme.faint)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(WebTheme.txt)
        }
        .frame(maxWidth: .infinity)
    }
}
