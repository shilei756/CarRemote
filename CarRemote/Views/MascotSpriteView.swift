import SwiftUI
import UIKit
import CarCore

// MARK: - 1.30.0 车旁小羊精灵（与安卓 v3.2.2 逐参数对齐）

/// 气泡文案池：只取真实车况 / 天气数据，避开最近 3 条（与安卓 MascotTipProvider.kt 逐字一致）
enum MascotTipProvider {
    private struct Tip {
        let key: String
        let text: String
    }

    static func nextTip(status: CarStatus?, weather: WeatherService.Kind) -> String {
        let tips = buildTips(status: status, weather: weather)
        if tips.isEmpty { return "咩～今天也要平安出行哦" }

        var recent = SharedStore.loadMascotRecentTipKeys()
        let lastKey = recent.last
        let pool = tips.filter { !recent.contains($0.key) }
        let candidates: [Tip]
        if !pool.isEmpty {
            candidates = pool
        } else if tips.count > 1, let lastKey {
            candidates = tips.filter { $0.key != lastKey }
        } else {
            candidates = tips
        }
        guard let picked = candidates.randomElement() else { return "咩～今天也要平安出行哦" }
        recent.append(picked.key)
        SharedStore.saveMascotRecentTipKeys(recent)
        return picked.text
    }

    /// 0.## 保留最多两位小数，去尾部多余的 0
    private static func fmt(_ v: Double) -> String {
        let s = String(format: "%.2f", v)
        if s.hasSuffix(".00") { return String(s.dropLast(3)) }
        if s.hasSuffix("0") { return String(s.dropLast(1)) }
        return s
    }

    private static func buildTips(status s: CarStatus?, weather: WeatherService.Kind) -> [Tip] {
        var out: [Tip] = []
        let temp = s?.vehicleTempC.map(fmt)

        // 1. 今日天气 + 真实车外温度
        let weatherDesc: String
        let weatherSuffix: String
        switch weather {
        case .clear:    weatherDesc = "晴天"; weatherSuffix = "天气不错，适合兜风咩～"
        case .cloudy:   weatherDesc = "多云"; weatherSuffix = "云朵软软的，出发吧～"
        case .overcast: weatherDesc = "阴天"; weatherSuffix = "天色阴凉，注意添衣咩～"
        case .fog:      weatherDesc = "有雾"; weatherSuffix = "雾气重，开车多留神咩～"
        case .rain:     weatherDesc = "下雨"; weatherSuffix = "出门记得带伞咩～"
        case .snow:     weatherDesc = "下雪"; weatherSuffix = "路面滑，慢一点开哦～"
        }
        if let temp {
            out.append(Tip(key: "weather", text: "今天\(weatherDesc)，\(temp)℃，\(weatherSuffix)"))
        } else {
            out.append(Tip(key: "weather", text: "今天\(weatherDesc)，\(weatherSuffix)"))
        }

        // 2. 油量 + 车型油箱容积百分比
        if let fuel = s?.fuelLeftLiters {
            let pct = fuel / SharedStore.loadSettings().tankCapacityL * 100
            let pctText = Int(min(max(pct, 0), 100))
            let amount = "\(fmt(fuel))L"
            let pctStr = "（\(pctText)%）"
            if pct < 20 {
                out.append(Tip(key: "fuel", text: "油箱还剩 \(amount)\(pctStr)，该带我加餐啦咩～"))
            } else {
                out.append(Tip(key: "fuel", text: "油箱还有 \(amount)\(pctStr)，能量满满～"))
            }
        }

        // 3. 续航
        if let range = s?.remainingRangeKm {
            let km = fmt(range)
            if range < 80 {
                out.append(Tip(key: "range", text: "续航只剩 \(km) km，记得早点加油哦～"))
            } else {
                out.append(Tip(key: "range", text: "续航还有 \(km) km，想去哪都妥妥的咩～"))
            }
        }

        // 4. 电瓶电压
        if let v = s?.batteryVoltage {
            out.append(Tip(key: "voltage", text: "电瓶 \(fmt(v))V，我精神着呢咩～"))
        }
        // 5. 空调温度
        if let t = s?.acTempC {
            out.append(Tip(key: "ac", text: "车内空调 \(fmt(t))℃，舒舒服服～"))
        }
        // 6. 总里程
        if let odo = s?.totalOdometerKm {
            out.append(Tip(key: "odometer", text: "总里程 \(fmt(odo)) km，陪你走了好远好远咩～"))
        }
        // 7. 上次行程 + 油耗
        if let trip = s?.lastTripKm, let oil = s?.lastTripOilLiters {
            out.append(Tip(key: "trip", text: "上次跑了 \(fmt(trip)) km、油耗 \(fmt(oil)) L，真棒～"))
        }
        // 8. 全关且未启动
        if let s, !hasAlert(s) {
            out.append(Tip(key: "allok", text: "车门车窗都关好啦，一切正常咩～"))
        }
        // 9. 时段问候
        let hour = Calendar.current.component(.hour, from: Date())
        let greet: String
        switch hour {
        case 0..<6:   greet = "夜深啦，早点休息哦咩～"
        case 6..<11:  greet = "早上好呀，今天也要顺顺利利～"
        case 11..<14: greet = "中午好咩，记得按时吃饭～"
        case 14..<18: greet = "下午好呀，路上慢慢开～"
        default:      greet = "晚上好咩，今天辛苦啦～"
        }
        out.append(Tip(key: "greet", text: greet))
        return out
    }

    /// 与首页「一切正常」判定同源：任何一项开启/异常都算有动态
    private static func hasAlert(_ s: CarStatus) -> Bool {
        let dw = s.doorsAndWindows
        return !s.stateFlags.flags.isEmpty
            || s.isVehicleStarted
            || dw.leftFrontDoorUnlocked || dw.rightFrontDoorUnlocked
            || dw.leftRearDoorUnlocked || dw.rightRearDoorUnlocked
            || dw.leftFrontWindowOpen || dw.rightFrontWindowOpen
            || dw.leftRearWindowOpen || dw.rightRearWindowOpen
            || dw.sunroofOpen || dw.trunkUnlocked || dw.hoodUnlocked
    }

    // MARK: - v3.3.1 主控反馈气泡（逐字对齐安卓 MascotTipProvider.actionTip）

    static func actionTip(_ message: String) -> String {
        if message.hasPrefix("正在执行「") { return "好嘞～\(message)" }
        if message.contains("执行成功") { return "咩～\(message)，交给我准没错～" }
        if message.contains("失败") { return "哎呀～\(message)，我帮你记下了，要不再试一次咩～" }
        if message.contains("正在执行上一条指令") { return "稍等一下咩～\(message)" }
        return "咩～\(message)"
    }

    // MARK: - v3.3.1 首次汇报（真实数据：胎压整体结论 / 油量 / 上次行程，不报天气）

    struct OpeningReport {
        let text: String
        let textFollow: String?
        let voice: [MascotVoicePlayer.Segment]
    }

    static func openingReport(status s: CarStatus?, lastTrip: TripRecord?, tankCapacityL: Double) -> OpeningReport {
        var headParts: [String] = []
        var tripParts: [String] = []
        var textExtra: [String] = []
        var tailRaw: String? = nil

        // 1. 胎压：只报整体结论，不逐条报四个数值
        let pressures = s?.tirePressures ?? []
        if !pressures.isEmpty {
            let abnormal = pressures.contains { p in
                guard let v = p.valueKPa, v > 0 else { return false }
                return v < 220 || v > 300
            }
            if abnormal {
                headParts.append("四条胎压有点不对劲")
                textExtra.append("快去检查一下哦")
                tailRaw = "lamb_voice_tyre_bad"
            } else {
                headParts.append("四条胎压都正常")
            }
        }

        // 2. 油量剩余升数（与车况卡同口径）
        if let fuel = s?.fuelLeftLiters {
            let pct = fuel / max(tankCapacityL, 1) * 100
            headParts.append("油箱还剩 \(fmt(fuel)) 升")
            if pct < 20, tailRaw == nil {
                textExtra.append("该带我加餐啦")
                tailRaw = "lamb_voice_fuel_low"
            }
        }

        // 3. 上次行驶里程与均速
        if let trip = lastTrip {
            if let mileage = trip.mileage { tripParts.append("上次跑了 \(fmt(mileage)) 公里") }
            if let speed = trip.avgSpeed {
                tripParts.append("均速 \(fmt(speed)) 码")
                if speed > 100 {
                    textExtra.append("哎呀，市区开那么快，你是要起飞啊？今天可一定要慢一点哦～")
                    tailRaw = "lamb_voice_fast"
                } else if tailRaw == nil {
                    tailRaw = "lamb_voice_steady"
                }
            }
            if (trip.mileage ?? 0) >= 150 {
                tripParts.append("长途漫漫，辛苦你啦，记得歇一歇哦")
            }
        }

        if headParts.isEmpty && tripParts.isEmpty {
            headParts.append("车况都挺好，今天也要平安出行哦")
        }
        let text = headParts.isEmpty ? "咩～主人，先听听今天的情况哈～"
                                     : "咩～" + headParts.joined(separator: "，") + "～"
        let followList = tripParts + textExtra
        let textFollow = followList.isEmpty ? nil : (followList.joined(separator: "，") + "～")

        var voice: [MascotVoicePlayer.Segment] = [.raw("lamb_voice_intro")]
        // 数值段同样用同音色神经语音短语库拼装，不再使用死板的系统 TTS
        let numbers = (headParts + tripParts).joined(separator: "，") + "咩～"
        voice.append(contentsOf: VoiceAnnouncementCenter.plan(numbers))
        voice.append(.raw(tailRaw ?? "lamb_voice_mood"))
        return OpeningReport(text: text, textFollow: textFollow, voice: voice)
    }
}

// MARK: - 精灵画布（CoreGraphics 逐项对齐安卓 MascotSpriteView.kt）

struct MascotSpriteView: UIViewRepresentable {
    let status: CarStatus?
    let weather: WeatherService.Kind
    /// 页面不可见 / 滚动时暂停动画，不占 120Hz 帧预算
    var paused: Bool = false
    var onTap: (() -> Void)? = nil

    func makeUIView(context: Context) -> MascotCanvas {
        let v = MascotCanvas()
        v.status = status
        v.weather = weather
        v.setTip(MascotTipProvider.nextTip(status: status, weather: weather))
        v.onTap = { [weak v] in
            MascotVoicePlayer.stop()
            v?.cancelFollow()
            v?.showNextTip()
            onTap?()
        }
        v.start()
        return v
    }

    func updateUIView(_ v: MascotCanvas, context: Context) {
        v.status = status
        v.weather = weather
        v.setPaused(paused)
        v.refreshThemeColors()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    struct Coordinator {}

    static func dismantleUIView(_ v: MascotCanvas, coordinator: Coordinator) {
        v.stop()
    }

    final class MascotCanvas: UIView {
        private let lamb: UIImage? = UIImage(named: "mascot_lamb")
        private let lambW: CGFloat = 56
        private var lambH: CGFloat = 65

        // 绘制样式
        private var textColor = UIColor(red: 30/255, green: 41/255, blue: 59/255, alpha: 1)
        private var bubbleColor = UIColor.white
        private var bubbleStroke = UIColor(red: 228/255, green: 233/255, blue: 240/255, alpha: 1)

        private enum Side { case left, right }
        private var side: Side = .left
        private var anchorX: CGFloat = 0
        private var anchorY: CGFloat = 0
        private var driftX: CGFloat = 10
        private var bobY: CGFloat = 4
        private var phase: Double = 0
        private var pendingRandomize = true
        private var startMediaTime = CACurrentMediaTime()
        private var displayLink: CADisplayLink?

        private var tipText = ""
        private var tipAttributed: NSAttributedString?
        private var bubbleW: CGFloat = 0
        private var bubbleH: CGFloat = 0
        private var bubbleShownAt = CACurrentMediaTime()
        private var bubbleAlpha: CGFloat = 1
        private let bubbleDuration: CFTimeInterval = 9.0
        private let bubbleFade: CFTimeInterval = 0.7
        private var followWork: DispatchWorkItem?

        private var curX: CGFloat = 0
        private var curY: CGFloat = 0
        var status: CarStatus?
        var weather: WeatherService.Kind = .clear
        var onTap: (() -> Void)?

        func showNextTip() {
            setTip(MascotTipProvider.nextTip(status: status, weather: weather))
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = true
            isOpaque = false
            backgroundColor = .clear
            if let lamb { lambH = lambW * lamb.size.height / lamb.size.width }
            NotificationCenter.default.addObserver(
                self, selector: #selector(appDidEnterBackground),
                name: UIApplication.didEnterBackgroundNotification, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(appWillEnterForeground),
                name: UIApplication.willEnterForegroundNotification, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(onActionTip(_:)),
                name: .mascotActionTip, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(onOpeningReport(_:)),
                name: .mascotOpeningReport, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(onCancelReport),
                name: .mascotCancelReport, object: nil
            )
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        deinit {
            NotificationCenter.default.removeObserver(self)
            followWork?.cancel()
            MascotVoicePlayer.stop()
        }

        @objc private func appDidEnterBackground() {
            displayLink?.isPaused = true
            cancelFollow()
            MascotVoicePlayer.stop()
        }
        @objc private func appWillEnterForeground() { displayLink?.isPaused = false }

        @objc private func onActionTip(_ note: Notification) {
            guard let text = note.userInfo?["text"] as? String, !text.isEmpty else { return }
            cancelFollow()
            setTip(text)
        }

        @objc private func onOpeningReport(_ note: Notification) {
            guard let report = note.userInfo?["report"] as? MascotTipProvider.OpeningReport else { return }
            cancelFollow()
            setTip(report.text)
            if let follow = report.textFollow, !follow.isEmpty {
                let work = DispatchWorkItem { [weak self] in
                    self?.setTip(follow)
                }
                followWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
            }
            MascotVoicePlayer.enqueue(report.voice)
        }

        @objc private func onCancelReport() {
            cancelFollow()
            MascotVoicePlayer.stop()
        }

        func cancelFollow() {
            followWork?.cancel()
            followWork = nil
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.width > 1, bounds.height > 1, pendingRandomize {
                randomizePosition()
            }
        }

        func start() {
            guard displayLink == nil else { return }
            startMediaTime = CACurrentMediaTime()
            if bubbleShownAt == 0 { bubbleShownAt = startMediaTime }
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            if #available(iOS 15.0, *) { link.preferredFramesPerSecond = 60 }
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            cancelFollow()
            MascotVoicePlayer.stop()
        }

        func setPaused(_ paused: Bool) {
            displayLink?.isPaused = paused
        }

        /// 每次打开 App 随机分配左侧或右侧安全区与飘动相位
        func randomizePosition() {
            guard bounds.width > 1, bounds.height > 1 else {
                pendingRandomize = true
                return
            }
            pendingRandomize = false
            let W = bounds.width, H = bounds.height
            side = Bool.random() ? .left : .right
            let half = lambW / 2 + 4
            let leftMin = half + 4
            let leftMax = max(0.28 * W, leftMin + 1)
            let rightMin = min(0.72 * W, W - half - 4 - 1)
            let rightMax = max(W - half - 4, rightMin + 1)

            switch side {
            case .left:
                anchorX = CGFloat.random(in: leftMin...max(leftMax, leftMin))
                anchorY = H * CGFloat.random(in: 0.10...0.40)
                driftX = CGFloat.random(in: 8...15)
            case .right:
                anchorX = CGFloat.random(in: rightMin...max(rightMax, rightMin))
                anchorY = H * CGFloat.random(in: 0.36...0.60) // 下移避开右上按钮
                driftX = CGFloat.random(in: 6...12)
            }
            bobY = CGFloat.random(in: 3...6)
            phase = Double.random(in: 0..<6.28)
            curX = anchorX
            curY = anchorY
            rebuildBubble()
            setNeedsDisplay()
        }

        func setTip(_ text: String) {
            tipText = text
            rebuildBubble()
            bubbleShownAt = CACurrentMediaTime()
            bubbleAlpha = 1
            setNeedsDisplay()
        }

        func refreshThemeColors() {
            textColor = UIColor(WebTheme.txt)
            // 气泡底用不透明基准卡色，避免视频壁纸 semi/transparent 档下看不清文字
            bubbleColor = WebTheme.nightActive
                ? UIColor(red: 24/255, green: 28/255, blue: 35/255, alpha: 0.96)
                : UIColor.white.withAlphaComponent(0.96)
            bubbleStroke = UIColor(WebTheme.border)
            rebuildBubble()
            setNeedsDisplay()
        }

        private func rebuildBubble() {
            guard !tipText.isEmpty, bounds.width > 1 else {
                tipAttributed = nil
                return
            }
            let maxBubbleW = min(172, bounds.width - 16)
            let maxTextW = max(maxBubbleW - 20, 60)
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.minimumLineHeight = 11.5 * 1.18
            para.maximumLineHeight = 11.5 * 1.18
            let attr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11.5),
                .paragraphStyle: para,
                .foregroundColor: textColor
            ]
            let text = NSAttributedString(string: tipText, attributes: attr)
            let size = text.boundingRect(
                with: CGSize(width: maxTextW, height: 1000),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            tipAttributed = text
            bubbleW = min(maxBubbleW, ceil(size.width) + 20)
            bubbleH = ceil(size.height) + 14
        }

        @objc private func tick(_ link: CADisplayLink) {
            setNeedsDisplay()
        }

        // 手势穿透：仅小羊本体矩形内消费点击，其余透传给车模拖拽/缩放
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let inside = abs(point.x - curX) <= lambW * 0.62
                && abs(point.y - curY) <= lambH * 0.58
            return inside ? self : nil
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let point = touches.first?.location(in: self),
                  abs(point.x - curX) <= lambW * 0.62,
                  abs(point.y - curY) <= lambH * 0.58 else { return }
            onTap?()
        }

        override func draw(_ rect: CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext(),
                  bounds.width > 1, bounds.height > 1, let lamb else { return }

            let t = CACurrentMediaTime() - startMediaTime
            curX = anchorX + CGFloat(sin(t * 0.46 + phase)) * driftX
            curY = anchorY + CGFloat(sin(t * 1.15 + phase * 1.7)) * bobY
            let tilt = sin(t * 0.46 + phase) * 5.5
            let breath = 1 + 0.022 * sin(t * 2.3 + phase)
            let flap = 12 + 22 * sin(t * 7.4 + phase)

            // 1. 淡青圆形柔光（半径 0.85 × 56 = 47.6pt）
            let haloR = lambW * 0.85
            let haloColors = [
                UIColor(red: 0x8F/255, green: 0xD8/255, blue: 0xE8/255, alpha: 0x1F/255).cgColor,
                UIColor(red: 0x8F/255, green: 0xD8/255, blue: 0xE8/255, alpha: 0x0A/255).cgColor,
                UIColor(red: 0x8F/255, green: 0xD8/255, blue: 0xE8/255, alpha: 0).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: haloColors as CFArray, locations: [0, 0.55, 1]) {
                ctx.saveGState()
                ctx.addArc(center: CGPoint(x: curX, y: curY), radius: haloR,
                           startAngle: 0, endAngle: .pi * 2, clockwise: false)
                ctx.clip()
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: curX - haloR, y: curY - haloR),
                    end: CGPoint(x: curX + haloR, y: curY + haloR),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
                ctx.restoreGState()
            }

            // 2. 双翼（代码绘制，左右对称扇动）
            drawWing(ctx, pivotX: curX - lambW * 0.20, pivotY: curY - lambH * 0.06, dir: -1, flapDeg: flap)
            drawWing(ctx, pivotX: curX + lambW * 0.20, pivotY: curY - lambH * 0.06, dir: 1, flapDeg: flap)

            // 3. 小羊主体（呼吸缩放 + 轻微摇摆）
            ctx.saveGState()
            ctx.translateBy(x: curX, y: curY)
            ctx.rotate(by: CGFloat(tilt * .pi / 180))
            ctx.scaleBy(x: CGFloat(breath), y: CGFloat(breath))
            lamb.draw(in: CGRect(x: -lambW / 2, y: -lambH / 2, width: lambW, height: lambH))
            ctx.restoreGState()

            // 4. 气泡（9 秒后淡出，淡出 700ms）
            let age = CACurrentMediaTime() - bubbleShownAt
            if age < bubbleDuration { bubbleAlpha = 1 }
            else if age < bubbleDuration + bubbleFade {
                bubbleAlpha = 1 - CGFloat((age - bubbleDuration) / bubbleFade)
            } else { bubbleAlpha = 0 }
            if bubbleAlpha > 0.01, let tipAttributed {
                drawBubble(ctx, alpha: bubbleAlpha, text: tipAttributed)
            }
        }

        /// 圆润羽片（24×16pt，渐变 #FFFFFF → #E9F9FB → #C8EDF2，1.1pt 淡青描边 + 两道羽纹）
        private func drawWing(_ ctx: CGContext, pivotX: CGFloat, pivotY: CGFloat, dir: CGFloat, flapDeg: Double) {
            ctx.saveGState()
            ctx.translateBy(x: pivotX, y: pivotY)
            ctx.rotate(by: CGFloat((dir < 0 ? -flapDeg : flapDeg) * .pi / 180))
            let wingLen: CGFloat = 24, wingH: CGFloat = 16
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addQuadCurve(to: CGPoint(x: dir * wingLen, y: -wingH * 0.72),
                              control: CGPoint(x: dir * wingLen * 0.35, y: -wingH * 0.95))
            path.addQuadCurve(to: CGPoint(x: dir * wingLen * 0.62, y: wingH * 0.28),
                              control: CGPoint(x: dir * wingLen * 0.90, y: -wingH * 0.12))
            path.addQuadCurve(to: CGPoint(x: dir * wingLen * 0.14, y: wingH * 0.30),
                              control: CGPoint(x: dir * wingLen * 0.38, y: wingH * 0.55))
            path.addQuadCurve(to: .zero,
                              control: CGPoint(x: dir * wingLen * 0.04, y: wingH * 0.14))
            path.closeSubpath()

            let wingColors = [
                UIColor(red: 1, green: 1, blue: 1, alpha: 1).cgColor,
                UIColor(red: 0xE9/255, green: 0xF9/255, blue: 0xFB/255, alpha: 1).cgColor,
                UIColor(red: 0xC8/255, green: 0xED/255, blue: 0xF2/255, alpha: 1).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: wingColors as CFArray, locations: [0, 0.6, 1]) {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0, y: -wingH),
                    end: CGPoint(x: dir * wingLen, y: wingH * 0.4),
                    options: []
                )
                ctx.restoreGState()
            }
            ctx.setStrokeColor(UIColor(red: 0x9E/255, green: 0xD8/255, blue: 0xDE/255, alpha: 1).cgColor)
            ctx.setLineWidth(1.1)
            ctx.setLineCap(.round)
            ctx.addPath(path)
            ctx.strokePath()
            // 两道羽纹
            ctx.move(to: CGPoint(x: dir * wingLen * 0.15, y: -wingH * 0.12))
            ctx.addLine(to: CGPoint(x: dir * wingLen * 0.72, y: -wingH * 0.45))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: dir * wingLen * 0.20, y: wingH * 0.10))
            ctx.addLine(to: CGPoint(x: dir * wingLen * 0.60, y: -wingH * 0.02))
            ctx.strokePath()
            ctx.restoreGState()
        }

        private func drawBubble(_ ctx: CGContext, alpha: CGFloat, text: NSAttributedString) {
            let W = bounds.width, H = bounds.height
            let bx: CGFloat
            if side == .left {
                bx = min(curX + lambW * 0.42 + 6, W - bubbleW - 6)
            } else {
                bx = max(curX - lambW * 0.42 - 6 - bubbleW, 6)
            }
            let by = min(max(curY - bubbleH - 8, 4), max(H - bubbleH - 4, 4))
            let r = CGRect(x: bx, y: by, width: bubbleW, height: bubbleH)
            let rad: CGFloat = 10

            ctx.saveGState()
            ctx.setAlpha(alpha)
            ctx.setFillColor(bubbleColor.cgColor)
            ctx.setStrokeColor(bubbleStroke.cgColor)
            ctx.setLineWidth(1)
            let rounded = CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
            ctx.addPath(rounded)
            ctx.drawPath(using: .fillStroke)

            // 指向小羊的小尖角
            let tipX = side == .left ? bx : bx + bubbleW
            let tipDir: CGFloat = side == .left ? -1 : 1
            let tri = CGMutablePath()
            tri.move(to: CGPoint(x: tipX, y: by + bubbleH * 0.45))
            tri.addLine(to: CGPoint(x: tipX + tipDir * 7, y: by + bubbleH * 0.62))
            tri.addLine(to: CGPoint(x: tipX, y: by + bubbleH * 0.76))
            tri.closeSubpath()
            ctx.addPath(tri)
            ctx.fillPath()

            text.draw(with: CGRect(x: bx + 10, y: by + 7, width: bubbleW - 20, height: bubbleH - 14),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            ctx.restoreGState()
        }
    }
}
