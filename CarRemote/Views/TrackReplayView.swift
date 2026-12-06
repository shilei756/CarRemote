import SwiftUI
import WebKit
import CoreLocation
import MapKit
import UIKit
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
    @EnvironmentObject private var appState: AppState

    @State private var progress: Double = 0
    @State private var isPlaying = false
    @State private var speed: Double = 1.0
    /// 1.17.2：优先用官方行车轨迹接口（drivingHistoryId → 真实 points）拉到的轨迹
    @State private var effectiveRecord: TripRecord?
    @State private var isResolving = true
    @State private var trackSource = "正在获取行车轨迹…"
    @State private var showDiagnostics = false
    @State private var diagnosticText = "准备诊断…"
    @State private var isDiagnosing = false
    private let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    private var hasTrack: Bool { (effectiveRecord?.points.filter { $0.isValid }.count ?? 0) >= 2 }

    var body: some View {
        NavStack {
            ZStack {
                WebConsoleBackground()
                if isResolving {
                    VStack(spacing: 12) {
                        ProgressView().tint(WebTheme.blue)
                        Text(trackSource).font(.system(size: 13)).foregroundStyle(WebTheme.muted)
                    }
                } else if let resolved = effectiveRecord, resolved.points.filter({ $0.isValid }).count >= 2 {
                    VStack(spacing: 0) {
                        AmapTrackMapView(record: resolved, progress: progress)
                            .frame(maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(.horizontal, 14)
                            .padding(.top, 10)

                        replayControls
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                    }
                } else {
                    EmptyStateView(systemImage: "map", title: "暂无可定位坐标",
                                   message: "这段行程车联网未上报经纬度，起终点地址也无法定位")
                }
            }
            .inlineTitle("轨迹回放 · 高德")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showDiagnostics = true
                            runDiagnostics()
                        } label: {
                            Image(systemName: "wrench.and.screwdriver")
                                .foregroundStyle(WebTheme.muted)
                        }
                        .accessibilityLabel("诊断轨迹接口")
                        Button("完成") { dismiss() }.foregroundStyle(WebTheme.blue)
                    }
                }
            }
            .sheet(isPresented: $showDiagnostics) {
                diagnosticsSheet
            }
            .onReceive(timer) { _ in
                guard isPlaying, hasTrack else { return }
                progress += 0.1 / 12.0 * speed
                if progress >= 1 {
                    progress = 1
                    isPlaying = false
                }
            }
            .onAppear {
                progress = 0
                isPlaying = true
                prepare()
            }
            .onDisappear { isPlaying = false }
        }
    }

    /// 1.17.2：优先调官方行车轨迹接口（drivingHistoryId → 真实 points），
    /// 失败再用 record 自带点；仍无则起终点坐标连线；最后用 CLGeocoder 按地址定位。
    private func prepare() {
        isResolving = true
        trackSource = "正在获取行车轨迹…"
        Task {
            // 1) 官方行车轨迹详情接口（绕过官方 App 屏蔽的入口）
            var official: [TrackPoint] = []
            if let credentials = appState.credentials,
               !record.drivingHistoryId.isEmpty,
               !record.drivingHistoryId.hasPrefix("gps-") {
                let carId = SharedStore.loadCachedCarId(for: credentials.phone) ?? ""
                if !carId.isEmpty {
                    var token = credentials.accessToken ?? ""
                    if let refreshed = try? await AuthService.validAccessToken(for: credentials) {
                        token = refreshed.token
                    }
                    if !token.isEmpty {
                        let s = String(record.startTime.prefix(10))
                        let e = String(record.endTime.prefix(10))
                        official = (try? await HistoryService.fetchOfficialTrackPoints(
                            drivingHistoryId: record.drivingHistoryId,
                            accessToken: token, carId: carId,
                            startDate: s.isEmpty ? nil : s, endDate: e.isEmpty ? nil : e
                        )) ?? []
                    }
                }
            }

            // 2) 合并来源优先级：
            //    ① 官方接口点（若车型支持）
            //    ② 1.18.0 手机后台 GPS 按行程点火/熄火时间窗口裁剪出的真实轨迹
            //       —— 绕过服务端 code:7「此车型不支持行车轨迹」，逛商场静止点已过滤
            //    ③ record 自带点
            var pts = official.filter { $0.isValid }
            var usingLocal = false
            if pts.count < 2 {
                let local = SharedStore.gpsTrackPoints(startTime: record.startTime,
                                                       endTime: record.endTime)
                pts = local.filter { $0.isValid }
                if pts.count >= 2 { trackSource = "手机记录轨迹"; usingLocal = true }
            }
            if pts.count < 2 {
                pts = record.points.filter { $0.isValid }
            }

            // 3) 起终点坐标：
            //    · 本地 GPS 轨迹 → 直接用首尾点（同数据源/同 GCJ-02 坐标系，必与轨迹线重合）
            //    · 官方/车机轨迹 → 用车机给的坐标，缺失再用轨迹首尾
            var start = record.startCoordinate
            var end = record.endCoordinate
            if usingLocal {
                start = pts.first
                end = pts.last
            }

            if pts.count >= 2 {
                await MainActor.run {
                    self.isResolving = false
                    self.effectiveRecord = Self.makeRecord(record, points: pts,
                                                            start: start ?? pts.first, end: end ?? pts.last)
                    self.progress = 0
                    self.isPlaying = true
                }
                return
            }

            // 4) 起终点坐标缺失 → 地理编码补（系统级，无需 Key）
            trackSource = "正在定位起终点…"
            if start == nil { start = await Self.geocode(record.startAddress) }
            if end == nil { end = await Self.geocode(record.endAddress) }
            let resolvedS = start
            let resolvedE = end
            var finalPts = pts
            if let p = resolvedS { finalPts.append(p) }
            if let p = resolvedE, p != resolvedS { finalPts.append(p) }
            let result = finalPts
            await MainActor.run {
                self.isResolving = false
                if result.count >= 2 {
                    self.effectiveRecord = Self.makeRecord(record, points: result, start: resolvedS, end: resolvedE)
                    self.progress = 0
                    self.isPlaying = true
                } else {
                    self.isPlaying = false
                }
            }
        }
    }

    // MARK: - 诊断：把官方接口真实返回显示出来，便于一次定位

    private var diagnosticsSheet: some View {
        NavStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("轨迹接口诊断")
                        .font(.system(size: 17, weight: .bold))
                    Text("下面是对官方行车轨迹接口的真实请求结果。请截图发给我，我据此确定该用哪个 token 和参数。")
                        .font(.system(size: 12)).foregroundStyle(WebTheme.muted)
                    if isDiagnosing {
                        HStack(spacing: 8) {
                            ProgressView().tint(WebTheme.blue)
                            Text("正在逐个请求官方接口…").font(.system(size: 12)).foregroundStyle(WebTheme.muted)
                        }
                    }
                    Text(diagnosticText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(WebTheme.txt)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(WebTheme.card2, in: RoundedRectangle(cornerRadius: 10))

                    Button {
                        UIPasteboard.general.string = diagnosticText
                    } label: {
                        Label("复制诊断内容", systemImage: "doc.on.doc")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent).tint(WebTheme.blue)
                }
                .padding(16)
            }
            .inlineTitle("轨迹接口诊断")
            .toolbar {
                ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                    Button("关闭") { showDiagnostics = false }.foregroundStyle(WebTheme.blue)
                }
            }
        }
    }

    private func runDiagnostics() {
        guard !isDiagnosing else { return }
        isDiagnosing = true
        diagnosticText = "正在诊断，请稍候…"
        Task {
            guard let credentials = appState.credentials else {
                let text = "诊断失败：未获取到登录凭证"
                await MainActor.run { self.diagnosticText = text; self.isDiagnosing = false }
                return
            }
            let carId = SharedStore.loadCachedCarId(for: credentials.phone) ?? ""
            var token = credentials.accessToken ?? ""
            if let refreshed = try? await AuthService.validAccessToken(for: credentials) {
                token = refreshed.token
            }
            let s = String(record.startTime.prefix(10))
            let e = String(record.endTime.prefix(10))
            let result = await HistoryService.diagnoseTrackAPI(
                drivingHistoryId: record.drivingHistoryId,
                accessToken: token, carId: carId,
                startDate: s.isEmpty ? nil : s, endDate: e.isEmpty ? nil : e)
            var report = result.report

            // 追加：地址解析诊断——看起终点地址被解析到了哪个坐标
            report += "\n=== 地址解析诊断 ===\n"
            report += "起点原文: \(record.startAddress)\n"
            report += "终点原文: \(record.endAddress)\n"
            let gs = await Self.geocode(record.startAddress)
            let ge = await Self.geocode(record.endAddress)
            report += "起点坐标: \(gs.map { "\(String(format: "%.5f", $0.latitude)),\(String(format: "%.5f", $0.longitude))" } ?? "解析失败")\n"
            report += "终点坐标: \(ge.map { "\(String(format: "%.5f", $0.latitude)),\(String(format: "%.5f", $0.longitude))" } ?? "解析失败")\n"
            report += "行程自带起点: \(record.startCoordinate.map { "\(String(format: "%.5f", $0.latitude)),\(String(format: "%.5f", $0.longitude))" } ?? "无")\n"
            report += "行程自带终点: \(record.endCoordinate.map { "\(String(format: "%.5f", $0.latitude)),\(String(format: "%.5f", $0.longitude))" } ?? "无")\n"
            let localPts = SharedStore.gpsTrackPoints(startTime: record.startTime, endTime: record.endTime)
            report += "本地GPS采样点: \(localPts.count) 个"
            if let p = localPts.first {
                report += " 首点 \(String(format: "%.5f", p.latitude)),\(String(format: "%.5f", p.longitude))"
            }
            report += "\n"

            // 1.18.1：dump「我的行程」列表接口原始返回，确认车机上传的坐标字段与坐标系
            if !carId.isEmpty {
                report += "\n=== 行程列表接口原始返回（找车机坐标字段）===\n"
                let s = String(record.startTime.prefix(10))
                let e = String(record.endTime.prefix(10))
                let raw = await HistoryService.diagnoseTripRaw(carId: carId, accessToken: token,
                                                                startDate: s, endDate: e)
                report += raw
            }

            await MainActor.run {
                self.diagnosticText = report
                self.isDiagnosing = false
            }
        }
    }

    private static func makeRecord(_ base: TripRecord, points: [TrackPoint],
                                   start: TrackPoint?, end: TrackPoint?) -> TripRecord {
        TripRecord(
            drivingHistoryId: base.drivingHistoryId,
            startTime: base.startTime, endTime: base.endTime,
            startAddress: base.startAddress, endAddress: base.endAddress,
            mileage: base.mileage, spendTime: base.spendTime, avgSpeed: base.avgSpeed, oil: base.oil,
            points: points, startCoordinate: start, endCoordinate: end
        )
    }

    /// 用 MKLocalSearch 做 POI 搜索定位地址（对"XX公司/小区/厂区"命中率远高于 CLGeocoder）。
    /// 1.17.4 修复：①保留完整地址（括号里的城市是关键地域限定，删掉会解析到外省同名地点）；
    /// ②不再做 WGS→GCJ 转换——MapKit 在国内返回的就是 GCJ-02，与高德同源，再转会二次偏移。
    private static func geocode(_ address: String) async -> TrackPoint? {
        let full = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !full.isEmpty, full != "--" else { return nil }

        // 1) 优先 POI 搜索：用完整地址做自然语言查询
        if let p = await localSearch(full) { return p }

        // 2) POI 未命中，尝试去掉公司后缀/括号补充说明再搜（仍保留城市信息）
        var alt = full
        for suffix in ["有限公司", "有限责任公司", "股份有限公司", "公司"] {
            if let r = alt.range(of: suffix) { alt = String(alt[..<r.lowerBound]); break }
        }
        alt = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !alt.isEmpty, alt != full, let p = await localSearch(alt) { return p }

        // 3) 最后用 CLGeocoder 系统地理编码兜底（保留完整地址，不删括号）
        return await withCheckedContinuation { cont in
            CLGeocoder().geocodeAddressString(full) { marks, _ in
                if let coord = marks?.first?.location?.coordinate,
                   coord.latitude.isFinite, coord.longitude.isFinite,
                   abs(coord.latitude) > 0.0001 || abs(coord.longitude) > 0.0001 {
                    cont.resume(returning: TrackPoint(latitude: coord.latitude, longitude: coord.longitude))
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    /// MKLocalSearch 自然语言 POI 搜索，返回 GCJ-02 坐标（国内 MapKit 与高德同源）。
    private static func localSearch(_ query: String) async -> TrackPoint? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let search = MKLocalSearch(request: request)
        guard let response = try? await search.start() else { return nil }
        for item in response.mapItems {
            let c = item.placemark.coordinate
            if c.latitude.isFinite, c.longitude.isFinite,
               abs(c.latitude) > 0.0001 || abs(c.longitude) > 0.0001 {
                return TrackPoint(latitude: c.latitude, longitude: c.longitude)
            }
        }
        return nil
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

                // 1.17.2：只在「用户手动拖动」时暂停；timer 自动推进 progress 不再误触暂停
                Slider(value: $progress, in: 0...1, onEditingChanged: { editing in
                    if editing { isPlaying = false }
                })
                .tint(WebTheme.blue)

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
