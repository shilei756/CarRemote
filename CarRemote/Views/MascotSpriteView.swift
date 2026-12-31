import SwiftUI
import UIKit
import CoreMotion
import CarCore

// MARK: - 1.35.0 小羊动作库

/// 动作分三类：天气环境、体感/传感器、互动反馈；每个动作都有独立时长与趣味气泡。
enum MascotAction: String, CaseIterable {
    case idle
    case greeting        // 开屏挥手欢迎
    case shiverCold      // 天冷：哈气 + 搓手 + 发抖
    case snowballFight   // 下雪：左右打雪仗
    case snowmanCos      // 下雪：cos 雪人
    case umbrella        // 下雨：打伞躲雨
    case sunnyStretch    // 晴天：伸懒腰晒太阳
    case foggyScarf      // 阴/雾：缩脖子戴围巾
    case dizzyStars      // 晃动手机：眼冒金星
    case tummyHold       // 戳它：捂肚子笑
    case giggle          // 戳它：害羞捂脸
    case jumpJoy         // 戳它：开心蹦跳
    case spin            // 戳它：转圈圈
    case sleepyYawn      // 戳它：打哈欠犯困
    case heart           // 戳它：比心
    case cheer           // 控车成功：欢呼
    case facepalm        // 控车失败：捂脸
    case headTilt        // 无聊：歪头卖萌
    case lookAround      // 无聊：左顾右盼
    case flutter         // 无聊：扑棱翅膀
    case hop             // 无聊：原地小跳
    case bubble          // 无聊：吹泡泡
    case firecrackerPop  // 春节：放鞭炮捂耳朵
    case coupletWave     // 春节：举对联拜年

    var duration: CFTimeInterval {
        switch self {
        case .idle:           return 0
        case .greeting:       return 2.4
        case .shiverCold:     return 6.5
        case .snowballFight:  return 6.0
        case .snowmanCos:     return 6.5
        case .umbrella:       return 7.0
        case .sunnyStretch:   return 5.5
        case .foggyScarf:     return 5.5
        case .dizzyStars:     return 3.0
        case .tummyHold:      return 2.8
        case .giggle:         return 2.6
        case .jumpJoy:        return 2.4
        case .spin:           return 2.4
        case .sleepyYawn:     return 3.0
        case .heart:          return 2.8
        case .cheer:          return 1.9
        case .facepalm:       return 1.9
        case .headTilt:       return 2.6
        case .lookAround:     return 2.8
        case .flutter:        return 2.4
        case .hop:            return 2.4
        case .bubble:         return 3.0
        case .firecrackerPop: return 3.2
        case .coupletWave:    return 3.0
        }
    }

    /// 无聊 / 间隙时的原地自娱动作池（不弹气泡、不发声，纯可爱小动作）
    static let boredomPool: [MascotAction] = [
        .spin, .headTilt, .lookAround, .flutter, .hop, .bubble, .sleepyYawn,
        .firecrackerPop, .coupletWave
    ]

    /// 戳它 / 晃动时附带的气泡文案（天气动作保持原有车况气泡，不频繁打扰）
    var tipText: String? {
        switch self {
        case .dizzyStars:    return "哎哟～晃得我眼冒金星啦咩～"
        case .tummyHold:     return "哎呀～别戳我肚子，痒痒的咩～"
        case .giggle:        return "嘿嘿，被你戳到啦，害羞～"
        case .jumpJoy:       return "咩～好开心呀，再陪我玩会儿～"
        case .spin:          return "看我转个圈圈给你看咩～"
        case .sleepyYawn:    return "呼啊～有点困了呢，陪我歇歇～"
        case .heart:         return "给你比个大大的心咩～"
        default:             return nil
        }
    }

    /// 当前天气 + 车外温度对应的环境动作池（冷天优先哈气搓手，雪天雪仗/雪人轮播）
    static func ambientPool(weather: WeatherService.Kind, outsideTempC: Double?) -> [MascotAction] {
        let isCold = (outsideTempC.map { $0 <= 12 } ?? false) || weather == .snow
        switch weather {
        case .snow:
            return isCold ? [.snowballFight, .snowmanCos, .shiverCold] : [.snowballFight, .snowmanCos]
        case .rain:
            return isCold ? [.umbrella, .shiverCold] : [.umbrella]
        case .clear:
            return isCold ? [.shiverCold, .sunnyStretch] : [.sunnyStretch, .heart]
        case .cloudy:
            return isCold ? [.shiverCold, .foggyScarf] : [.foggyScarf, .sunnyStretch]
        case .overcast, .fog:
            return isCold ? [.shiverCold, .foggyScarf] : [.foggyScarf]
        }
    }
}

// MARK: - 1.30.0 车旁小羊精灵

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
        /// 1.35.0 春节彩蛋祝福（除夕~初七，命中本地同音色语音库）
        let holiday: SpringFestivalEasterEgg.DayInfo?
    }

    static func openingReport(status s: CarStatus?, lastTrip: TripRecord?, tankCapacityL: Double,
                              holiday: SpringFestivalEasterEgg.DayInfo? = SpringFestivalEasterEgg.current()) -> OpeningReport {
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
        if let holiday {
            // 春节祝福置顶：整段命中本地同音色 MP3，零延迟且与原有小羊音色完全一致
            voice.append(.raw(holiday.voiceName))
        }
        // 数值段同样用同音色神经语音短语库拼装，不再使用死板的系统 TTS
        let numbers = (headParts + tripParts).joined(separator: "，") + "咩～"
        voice.append(contentsOf: VoiceAnnouncementCenter.plan(numbers))
        voice.append(.raw(tailRaw ?? "lamb_voice_mood"))
        return OpeningReport(text: text, textFollow: textFollow, voice: voice, holiday: holiday)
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
            v?.pokeInteraction()
            onTap?()
        }
        v.applyAmbient(immediate: true)
        v.start()
        return v
    }

    func updateUIView(_ v: MascotCanvas, context: Context) {
        let weatherChanged = v.weather != weather
        let tempChanged = v.status?.vehicleTempC != status?.vehicleTempC
        v.status = status
        v.weather = weather
        v.setPaused(paused)
        v.refreshThemeColors()
        if weatherChanged || tempChanged {
            v.applyAmbient(immediate: true)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    struct Coordinator {}

    static func dismantleUIView(_ v: MascotCanvas, coordinator: Coordinator) {
        v.stop()
    }

    final class MascotCanvas: UIView {
        private let lamb: UIImage? = UIImage(named: "mascot_lamb")
        /// 1.35.1 无五官底图：动作表情全部重绘，避免旧眼睛/腮红透出来「两张脸叠加」
        private let lambBlank: UIImage? = UIImage(named: "mascot_lamb_blank")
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

        // 1.35.0 动作系统状态
        private var activeAction: MascotAction = .idle
        private var actionStartedAt: CFTimeInterval = 0
        private var nextAmbientAt: CFTimeInterval = 0
        private var ambientIndex = 0
        private var lastPokeAction: MascotAction?
        private var springFestival = SpringFestivalEasterEgg.current() != nil
            || (SpringFestivalEasterEgg.isPreviewOwner && SharedStore.loadSettings().springPreviewEnabled)
        private var lastHolidayTag: String? = SpringFestivalEasterEgg.current()?.tag
        private var lastHolidayCheckAt: CFTimeInterval = 0
        private let motionManager = CMMotionManager()
        private var lastShakeAt: CFTimeInterval = 0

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
            NotificationCenter.default.addObserver(
                self, selector: #selector(onResultReaction(_:)),
                name: .mascotResultReaction, object: nil
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(onSpringPreviewChanged),
                name: .springPreviewDidChange, object: nil
            )
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        deinit {
            NotificationCenter.default.removeObserver(self)
            motionManager.stopAccelerometerUpdates()
            followWork?.cancel()
            MascotVoicePlayer.stop()
        }

        @objc private func appDidEnterBackground() {
            displayLink?.isPaused = true
            motionManager.stopAccelerometerUpdates()
            cancelFollow()
            MascotVoicePlayer.stop()
        }
        @objc private func appWillEnterForeground() {
            displayLink?.isPaused = false
            applySpringState(announce: false)
            startShakeDetection()
        }

        @objc private func onSpringPreviewChanged() {
            applySpringState(announce: true)
        }

        /// 自动换装严格按农历除夕~初七；「春节装扮预览」开关仅用于节前真机查看与试听。
        private func applySpringState(announce: Bool) {
            let nowHoliday = SpringFestivalEasterEgg.current()
            let preview = SpringFestivalEasterEgg.isPreviewOwner
                && SharedStore.loadSettings().springPreviewEnabled
            let was = springFestival
            springFestival = nowHoliday != nil || preview
            if announce && springFestival {
                let day = nowHoliday ?? SpringFestivalEasterEgg.previewDay
                setTip(day.greeting)
                trigger(.coupletWave)
                VoiceAnnouncementCenter.shared.speak(day.greeting, category: .opening)
                return
            }
            if let nowHoliday, nowHoliday.tag != lastHolidayTag {
                lastHolidayTag = nowHoliday.tag
                setTip(nowHoliday.greeting)
                trigger(.firecrackerPop)
                VoiceAnnouncementCenter.shared.speak(nowHoliday.greeting, category: .opening)
            } else if !springFestival && was {
                if activeAction == .coupletWave || activeAction == .firecrackerPop {
                    activeAction = .idle
                    actionStartedAt = CACurrentMediaTime()
                }
                lastHolidayTag = nil
                if announce { showNextTip() }
            }
        }

        @objc private func onActionTip(_ note: Notification) {
            guard let text = note.userInfo?["text"] as? String, !text.isEmpty else { return }
            cancelFollow()
            setTip(text)
        }

        @objc private func onOpeningReport(_ note: Notification) {
            guard let report = note.userInfo?["report"] as? MascotTipProvider.OpeningReport else { return }
            cancelFollow()
            let holidayDelay: CFTimeInterval = report.holiday == nil ? 0 : 4.2
            if let holiday = report.holiday {
                lastHolidayTag = holiday.tag
                setTip(holiday.greeting)
                trigger(.coupletWave)
            } else {
                setTip(report.text)
                trigger(.greeting)
            }
            if holidayDelay > 0 {
                let work = DispatchWorkItem { [weak self] in
                    self?.setTip(report.text)
                }
                followWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + holidayDelay, execute: work)
            }
            if let follow = report.textFollow, !follow.isEmpty {
                let work = DispatchWorkItem { [weak self] in
                    self?.setTip(follow)
                }
                followWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + holidayDelay + 4.5, execute: work)
            }
            MascotVoicePlayer.enqueue(report.voice, category: .opening)
        }

        @objc private func onResultReaction(_ note: Notification) {
            let isError = note.userInfo?["isError"] as? Bool ?? false
            trigger(isError ? .facepalm : .cheer)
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
            if nextAmbientAt == 0 { nextAmbientAt = startMediaTime + 1.2 }
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            if #available(iOS 15.0, *) { link.preferredFramesPerSecond = 60 }
            link.add(to: .main, forMode: .common)
            displayLink = link
            startShakeDetection()
        }

        func stop() {
            displayLink?.invalidate()
            displayLink = nil
            motionManager.stopAccelerometerUpdates()
            cancelFollow()
            MascotVoicePlayer.stop()
        }

        func setPaused(_ paused: Bool) {
            displayLink?.isPaused = paused
            if paused { motionManager.stopAccelerometerUpdates() }
            else { startShakeDetection() }
        }

        // MARK: - 1.35.0 动作调度（天气环境 / 晃动 / 戳戳 / 控车反馈）

        private var ambientPool: [MascotAction] {
            var pool = MascotAction.ambientPool(weather: weather, outsideTempC: status?.vehicleTempC)
            if springFestival {
                pool = [.coupletWave, .firecrackerPop] + pool
            }
            return pool
        }

        /// 天气或车外温度变化后立即切换天气标志动作；
        /// 之后轮播时穿插「无聊原地小动作」，让小羊一直活泼不呆板。
        func applyAmbient(immediate: Bool) {
            let pool = ambientPool
            guard !pool.isEmpty else { return }
            let now = CACurrentMediaTime()
            if immediate {
                ambientIndex = 0
                let first = pool[0]
                activeAction = first
                actionStartedAt = now
                nextAmbientAt = now + first.duration + 1.0
                setNeedsDisplay()
                return
            }
            var boredPool = MascotAction.boredomPool
            if !springFestival {
                boredPool.removeAll { $0 == .firecrackerPop || $0 == .coupletWave }
            }
            if Bool.random(), let bored = boredPool.randomElement() {
                activeAction = bored
                actionStartedAt = now
                nextAmbientAt = now + bored.duration + 0.8
            } else {
                ambientIndex = (ambientIndex + 1) % pool.count
                let next = pool[ambientIndex]
                activeAction = next
                actionStartedAt = now
                nextAmbientAt = now + next.duration + 1.0
            }
            setNeedsDisplay()
        }

        /// 触发一次性动作，结束后自动回到天气环境动作
        func trigger(_ action: MascotAction, showTip: Bool = false) {
            let now = CACurrentMediaTime()
            activeAction = action
            actionStartedAt = now
            nextAmbientAt = now + action.duration + 1.8
            if showTip, let tip = action.tipText {
                cancelFollow()
                setTip(tip)
                VoiceAnnouncementCenter.shared.speak(tip, category: .interaction)
            }
            setNeedsDisplay()
        }

        /// 戳小羊：随机互动动作，不连续重复同一个
        func pokeInteraction() {
            MascotVoicePlayer.stop()
            cancelFollow()
            let pool: [MascotAction] = [.tummyHold, .giggle, .jumpJoy, .spin, .sleepyYawn, .heart]
            let candidates = pool.filter { $0 != lastPokeAction }
            let picked = (candidates.isEmpty ? pool : candidates).randomElement() ?? .tummyHold
            lastPokeAction = picked
            trigger(picked, showTip: true)
        }

        /// 手机晃动 → 眼冒金星（加速度计无需授权，3 秒节流防连发）
        private func startShakeDetection() {
            guard motionManager.isAccelerometerAvailable, !motionManager.isAccelerometerActive else { return }
            motionManager.accelerometerUpdateInterval = 0.08
            motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, let a = data?.acceleration else { return }
                let magnitude = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
                let now = CACurrentMediaTime()
                guard magnitude > 1.75, now - self.lastShakeAt > 3.0 else { return }
                self.lastShakeAt = now
                self.trigger(.dizzyStars, showTip: true)
            }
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
            let now = CACurrentMediaTime()
            if now - lastHolidayCheckAt >= 60 {
                lastHolidayCheckAt = now
                applySpringState(announce: false)
            }
            if now >= nextAmbientAt { applyAmbient(immediate: false) }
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
            let elapsed = CACurrentMediaTime() - actionStartedAt
            let act = activeAction

            var posX = anchorX + CGFloat(sin(t * 0.46 + phase)) * driftX
            var posY = anchorY + CGFloat(sin(t * 1.15 + phase * 1.7)) * bobY
            var tilt = sin(t * 0.46 + phase) * 5.5
            var breath = 1 + 0.022 * sin(t * 2.3 + phase)
            var scaleX: CGFloat = 1
            var scaleY: CGFloat = 1
            var wingFlap = 12 + 22 * sin(t * 7.4 + phase)

            // 1.35.0 动作姿态驱动
            switch act {
            case .shiverCold:
                posX += CGFloat(sin(elapsed * 28) * 1.8)
                tilt += sin(elapsed * 24) * 2.6
                breath *= 0.95
                wingFlap = 4 + 6 * sin(elapsed * 18)
            case .snowballFight:
                posX += CGFloat(sin(elapsed * 5.5) * 9)
                tilt += sin(elapsed * 5.5) * 9
                wingFlap = 18 + 28 * sin(elapsed * 10)
            case .snowmanCos:
                breath *= 1.03
                wingFlap = 8 + 10 * sin(elapsed * 4)
            case .umbrella:
                posY += 5
                breath *= 0.92
                wingFlap = 3 + 4 * sin(elapsed * 3)
            case .sunnyStretch:
                let stretch = min(1.0, elapsed / 0.9) * max(0.0, 1 - max(0, elapsed - 3.4) / 1.6)
                scaleY = CGFloat(1 + 0.13 * stretch)
                scaleX = CGFloat(1 - 0.04 * stretch)
                tilt = sin(elapsed * 1.8) * 5
                wingFlap = -24 + 8 * sin(elapsed * 4)
            case .foggyScarf:
                posY += 3
                breath *= 0.96
                wingFlap = 6 + 6 * sin(elapsed * 3)
            case .dizzyStars:
                tilt = sin(elapsed * 9) * 15
                posX += CGFloat(sin(elapsed * 6) * 4)
                wingFlap = 25 + 30 * sin(elapsed * 9)
            case .tummyHold:
                breath = 1 + 0.05 * sin(elapsed * 6)
                tilt = sin(elapsed * 4) * 4
                wingFlap = -10
            case .giggle:
                tilt = sin(elapsed * 8) * 8
                breath *= 0.97
                wingFlap = -18 + 10 * sin(elapsed * 8)
            case .jumpJoy:
                let j = abs(sin(elapsed * 6.5))
                posY -= CGFloat(j * 24)
                scaleY = CGFloat(1 + 0.08 * j)
                wingFlap = -20 + 26 * sin(elapsed * 12)
            case .spin:
                let c = cos(elapsed * 9)
                scaleX = c >= 0 ? max(0.16, c) : -max(0.16, -c)
                wingFlap = 14 + 20 * sin(elapsed * 9)
            case .sleepyYawn:
                breath = 1 + 0.06 * sin(elapsed * 1.8)
                tilt = sin(elapsed * 1.2) * 3
                wingFlap = 4
            case .heart:
                posY -= CGFloat(abs(sin(elapsed * 3.2)) * 6)
                wingFlap = -16 + 10 * sin(elapsed * 5)
            case .cheer:
                let j = abs(sin(elapsed * 8))
                posY -= CGFloat(j * 12)
                tilt = sin(elapsed * 8) * 6
                wingFlap = -30 + 20 * sin(elapsed * 12)
            case .facepalm:
                tilt = -10 + sin(elapsed * 3) * 2
                posY += 3
                wingFlap = -10
            case .idle, .greeting:
                if act == .greeting { wingFlap = -22 + 26 * sin(elapsed * 8) }
            case .headTilt:
                tilt = 17 * sin(elapsed * 1.8)
                wingFlap = 8 + 8 * sin(elapsed * 3)
            case .lookAround:
                posX += CGFloat(sin(elapsed * 2.2) * 7)
                tilt = sin(elapsed * 2.2) * 10
                wingFlap = 10 + 10 * sin(elapsed * 4)
            case .flutter:
                wingFlap = 12 + 46 * sin(elapsed * 14)
                posY -= CGFloat(abs(sin(elapsed * 7)) * 5)
                tilt = sin(elapsed * 7) * 4
            case .hop:
                let h = abs(sin(elapsed * 4.5))
                posY -= CGFloat(h * 14)
                scaleY = CGFloat(1 - (1 - h) * 0.06)
                scaleX = CGFloat(1 + (1 - h) * 0.05)
            case .bubble:
                breath = 1 + 0.03 * sin(elapsed * 3)
                wingFlap = 8 + 6 * sin(elapsed * 3)
            case .firecrackerPop:
                let pop = sin(elapsed * 12)
                tilt = pop * 7
                posY -= CGFloat(abs(sin(elapsed * 6)) * 5)
                breath = 1 + 0.025 * pop
                wingFlap = -14 + 12 * pop
            case .coupletWave:
                tilt = sin(elapsed * 3.5) * 9
                posY -= CGFloat(abs(sin(elapsed * 3.5)) * 4)
                wingFlap = -28 + 14 * sin(elapsed * 6)
            }
            curX = posX
            curY = posY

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
            drawWing(ctx, pivotX: curX - lambW * 0.20, pivotY: curY - lambH * 0.06, dir: -1, flapDeg: wingFlap)
            drawWing(ctx, pivotX: curX + lambW * 0.20, pivotY: curY - lambH * 0.06, dir: 1, flapDeg: wingFlap)

            // 3. 小羊主体（呼吸缩放 + 动作姿态 + 装扮/表情）
            ctx.saveGState()
            ctx.translateBy(x: curX, y: curY)
            ctx.rotate(by: CGFloat(tilt * .pi / 180))
            ctx.scaleBy(x: CGFloat(breath) * scaleX, y: CGFloat(breath) * scaleY)
            let bodyImage: UIImage = (act == .idle || lambBlank == nil) ? lamb : lambBlank!
            bodyImage.draw(in: CGRect(x: -lambW / 2, y: -lambH / 2, width: lambW, height: lambH))
            drawActionOnBody(ctx, action: act, elapsed: elapsed)
            if springFestival && act != .snowmanCos {
                drawSpringCostume(ctx, action: act, elapsed: elapsed)
            }
            ctx.restoreGState()

            // 3.5 动作道具与粒子（伞、哈气、雪球、金星、爱心、Zzz 等）
            drawActionEffects(ctx, action: act, elapsed: elapsed, t: t)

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

        // MARK: - 1.35.1 动作：贴合小羊身体的装扮与表情（局部坐标，中心 0,0）
        // 底图 mascot_lamb 自带五官，直接叠画会变成「两张脸」；
        // 所有动作统一改用无五官底图 mascot_lamb_blank，再由本组函数重绘一套表情。

        /// 底图脸部略偏左，所有五官以该基准对齐
        private let faceCX: CGFloat = -1.3
        private let eyeDX: CGFloat = 8.2
        private let eyeY: CGFloat = -5.2

        private func drawActionOnBody(_ ctx: CGContext, action: MascotAction, elapsed: CFTimeInterval) {
            let ink = UIColor(red: 0.17, green: 0.17, blue: 0.19, alpha: 1)
            let blush = UIColor(red: 1, green: 0.62, blue: 0.70, alpha: 0.55)

            switch action {
            case .shiverCold, .foggyScarf, .umbrella:
                drawScarf(ctx, color: UIColor(red: 0.45, green: 0.78, blue: 0.92, alpha: 1))
                if action == .shiverCold {
                    let rub = CGFloat(sin(elapsed * 16) * 2.5)
                    drawPaw(ctx, x: -6 + rub, y: 14 + rub * 0.4, angle: -12)
                    drawPaw(ctx, x: 6 - rub, y: 14 - rub * 0.4, angle: 12)
                }
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: action == .shiverCold)

            case .snowmanCos:
                // 雪人圆滚滚下半身 + 三颗纽扣
                fillEllipse(ctx, cx: 0, cy: 18, rx: 21, ry: 19,
                            color: UIColor(red: 0.98, green: 0.99, blue: 1, alpha: 1))
                ctx.saveGState()
                ctx.setStrokeColor(UIColor(red: 0.78, green: 0.88, blue: 0.95, alpha: 1).cgColor)
                ctx.setLineWidth(1.2)
                ctx.addEllipse(in: CGRect(x: -21, y: -1, width: 42, height: 38))
                ctx.strokePath()
                ctx.restoreGState()
                for y in [CGFloat(10), CGFloat(18), CGFloat(26)] {
                    fillEllipse(ctx, cx: 0, cy: y, rx: 2.3, ry: 2.3, color: ink)
                }
                // 红围巾
                drawScarf(ctx, color: UIColor(red: 0.92, green: 0.30, blue: 0.34, alpha: 1))
                // 蓝色毛线帽 + 白绒球
                ctx.saveGState()
                let hat = CGMutablePath()
                hat.move(to: CGPoint(x: -14, y: -20))
                hat.addQuadCurve(to: CGPoint(x: 14, y: -20), control: CGPoint(x: 0, y: -38))
                hat.closeSubpath()
                ctx.setFillColor(UIColor(red: 0.35, green: 0.66, blue: 0.90, alpha: 1).cgColor)
                ctx.addPath(hat)
                ctx.fillPath()
                ctx.fillEllipse(in: CGRect(x: -13, y: -23, width: 26, height: 5))
                ctx.restoreGState()
                fillEllipse(ctx, cx: 0, cy: -37, rx: 4.5, ry: 4.5,
                            color: UIColor(red: 1, green: 1, blue: 1, alpha: 1))
                // 树枝小手臂
                ctx.saveGState()
                ctx.setStrokeColor(UIColor(red: 0.55, green: 0.38, blue: 0.24, alpha: 1).cgColor)
                ctx.setLineWidth(1.6)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: -18, y: 12)); ctx.addLine(to: CGPoint(x: -29, y: 2))
                ctx.move(to: CGPoint(x: 18, y: 12)); ctx.addLine(to: CGPoint(x: 29, y: 2))
                ctx.strokePath()
                ctx.restoreGState()
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                // 胡萝卜鼻子（雪人没有嘴，画在嘴的位置）
                ctx.saveGState()
                ctx.setFillColor(UIColor(red: 1, green: 0.55, blue: 0.18, alpha: 1).cgColor)
                let nose = CGMutablePath()
                nose.move(to: CGPoint(x: faceCX - 1.5, y: 0.4))
                nose.addLine(to: CGPoint(x: faceCX + 8.5, y: 1.6))
                nose.addLine(to: CGPoint(x: faceCX - 1.5, y: 3.2))
                nose.closeSubpath()
                ctx.addPath(nose)
                ctx.fillPath()
                ctx.restoreGState()

            case .tummyHold:
                let rub = CGFloat(sin(elapsed * 7) * 2.2)
                drawPaw(ctx, x: -9 + rub, y: 15, angle: -22)
                drawPaw(ctx, x: 9 - rub, y: 15, angle: 22)
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: true)

            case .giggle:
                // 害羞捂脸：小手贴在两颊
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: true)
                drawPaw(ctx, x: faceCX - 11.5, y: 1.0, angle: -24)
                drawPaw(ctx, x: faceCX + 11.5, y: 1.0, angle: 24)

            case .heart:
                // 比心：两手在胸前合拢
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: false)
                drawPaw(ctx, x: -5, y: 13, angle: 26)
                drawPaw(ctx, x: 5, y: 13, angle: -26)

            case .dizzyStars:
                ctx.saveGState()
                ctx.setStrokeColor(ink.cgColor)
                ctx.setLineWidth(1.5)
                ctx.setLineCap(.round)
                for dx in [-eyeDX, eyeDX] {
                    let cx = faceCX + dx
                    ctx.move(to: CGPoint(x: cx - 3, y: eyeY - 3))
                    ctx.addLine(to: CGPoint(x: cx + 3, y: eyeY + 3))
                    ctx.move(to: CGPoint(x: cx + 3, y: eyeY - 3))
                    ctx.addLine(to: CGPoint(x: cx - 3, y: eyeY + 3))
                }
                ctx.strokePath()
                ctx.restoreGState()
                drawBlush(ctx, color: blush)
                fillEllipse(ctx, cx: faceCX, cy: 2.8, rx: 2.6, ry: 3.2, color: ink)

            case .sleepyYawn:
                // 闭眼（下垂弧）+ 张嘴打哈欠
                ctx.saveGState()
                ctx.setStrokeColor(ink.cgColor)
                ctx.setLineWidth(1.4)
                ctx.setLineCap(.round)
                for dx in [-eyeDX, eyeDX] {
                    ctx.addArc(center: CGPoint(x: faceCX + dx, y: eyeY),
                               radius: 3.2,
                               startAngle: 0.15 * .pi, endAngle: 0.85 * .pi, clockwise: false)
                }
                ctx.strokePath()
                ctx.restoreGState()
                drawBlush(ctx, color: UIColor(red: 1, green: 0.62, blue: 0.70, alpha: 0.40))
                fillEllipse(ctx, cx: faceCX, cy: 3.0, rx: 2.9, ry: 3.4, color: ink)
                fillEllipse(ctx, cx: faceCX, cy: 4.0, rx: 1.6, ry: 1.3,
                            color: UIColor(red: 0.94, green: 0.48, blue: 0.55, alpha: 1))

            case .facepalm:
                // 捂脸：手盖住右眼，左眼无奈地睁着
                drawBlush(ctx, color: blush)
                ctx.saveGState()
                ctx.setStrokeColor(ink.cgColor)
                ctx.setLineWidth(1.3)
                ctx.addArc(center: CGPoint(x: faceCX - eyeDX, y: eyeY), radius: 2.2,
                           startAngle: 0, endAngle: .pi * 2, clockwise: false)
                ctx.strokePath()
                ctx.restoreGState()
                drawSmileMouth(ctx, color: ink, open: false)
                drawPaw(ctx, x: faceCX + eyeDX, y: eyeY - 0.4, angle: -28)

            case .firecrackerPop:
                // 鞭炮响时捂住小耳朵
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: true)
                drawPaw(ctx, x: faceCX - 16.5, y: -8.5, angle: -32)
                drawPaw(ctx, x: faceCX + 16.5, y: -8.5, angle: 32)

            case .snowballFight:
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                drawSmileMouth(ctx, color: ink, open: true)
                let throwDir = sin(elapsed * 5.5) >= 0 ? CGFloat(1) : CGFloat(-1)
                drawPaw(ctx, x: 14 * throwDir, y: 8, angle: 25 * throwDir)
                drawPaw(ctx, x: -14 * throwDir, y: 13, angle: -20 * throwDir)

            case .headTilt, .lookAround:
                // 好奇：圆眼睛，左顾右盼时视线跟着转
                drawBlush(ctx, color: blush)
                let look: CGFloat = action == .lookAround ? CGFloat(sin(elapsed * 2.2) * 1.1) : 0
                drawRoundEyes(ctx, color: ink, lookX: look)
                drawSmileMouth(ctx, color: ink, open: false)

            case .cheer, .jumpJoy, .greeting, .sunnyStretch, .spin,
                 .flutter, .hop, .bubble, .coupletWave:
                drawBlush(ctx, color: blush)
                drawSmileEyes(ctx, color: ink)
                let openMouth: Bool
                switch action {
                case .cheer, .jumpJoy, .greeting, .bubble: openMouth = true
                default: openMouth = false
                }
                drawSmileMouth(ctx, color: ink, open: openMouth)

            case .idle:
                break
            }
        }

        // MARK: - 1.35.0 春节彩蛋装扮：精致红棉袄 + 瓜皮帽 + 左手对联 + 右手竹竿鞭炮

        private func drawSpringCostume(_ ctx: CGContext, action: MascotAction,
                                       elapsed: CFTimeInterval) {
            let red = UIColor(red: 0.86, green: 0.13, blue: 0.16, alpha: 1)
            let brightRed = UIColor(red: 0.96, green: 0.24, blue: 0.22, alpha: 1)
            let deepRed = UIColor(red: 0.62, green: 0.06, blue: 0.10, alpha: 1)
            let gold = UIColor(red: 0.99, green: 0.82, blue: 0.32, alpha: 1)
            let goldDark = UIColor(red: 0.88, green: 0.62, blue: 0.16, alpha: 1)
            let cream = UIColor(red: 1, green: 0.98, blue: 0.94, alpha: 1)
            let furEdge = UIColor(red: 0.82, green: 0.88, blue: 0.92, alpha: 1)
            let bamboo = UIColor(red: 0.36, green: 0.62, blue: 0.28, alpha: 1)
            let bambooDark = UIColor(red: 0.22, green: 0.44, blue: 0.18, alpha: 1)
            let wave = action == .coupletWave ? CGFloat(sin(elapsed * 4) * 4) : 0

            // 1. 红棉袄：亮红→深红渐变、金滚边、斜襟盘扣、下摆流苏
            ctx.saveGState()
            let coat = CGMutablePath()
            coat.move(to: CGPoint(x: -14, y: 3))
            coat.addQuadCurve(to: CGPoint(x: -19, y: 24), control: CGPoint(x: -22, y: 12))
            coat.addQuadCurve(to: CGPoint(x: 19, y: 24), control: CGPoint(x: 0, y: 31))
            coat.addQuadCurve(to: CGPoint(x: 14, y: 3), control: CGPoint(x: 22, y: 12))
            coat.addQuadCurve(to: CGPoint(x: -14, y: 3), control: CGPoint(x: 0, y: 0))
            coat.closeSubpath()
            ctx.saveGState()
            ctx.addPath(coat)
            ctx.clip()
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [brightRed.cgColor, red.cgColor, deepRed.cgColor] as CFArray,
                                  locations: [0, 0.55, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: -18, y: 2), end: CGPoint(x: 18, y: 28), options: [])
            }
            ctx.restoreGState()
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(1.3)
            ctx.addPath(coat)
            ctx.strokePath()
            // 中式斜襟 + 三组盘扣
            ctx.setStrokeColor(goldDark.cgColor)
            ctx.setLineWidth(0.9)
            ctx.move(to: CGPoint(x: 0, y: 5))
            ctx.addQuadCurve(to: CGPoint(x: 9, y: 18), control: CGPoint(x: 5, y: 11))
            ctx.strokePath()
            for (px, py) in [(CGFloat(2.5), CGFloat(9)), (CGFloat(5.5), CGFloat(13.5)), (CGFloat(8), CGFloat(18))] {
                fillEllipse(ctx, cx: px, cy: py, rx: 1.5, ry: 1.5, color: gold)
                ctx.setStrokeColor(gold.cgColor)
                ctx.setLineWidth(0.9)
                ctx.move(to: CGPoint(x: px + 1.5, y: py))
                ctx.addLine(to: CGPoint(x: px + 4.2, y: py))
                ctx.strokePath()
            }
            // 下摆金边 + 流苏
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(1.2)
            ctx.move(to: CGPoint(x: -18, y: 23))
            ctx.addQuadCurve(to: CGPoint(x: 18, y: 23), control: CGPoint(x: 0, y: 29))
            ctx.strokePath()
            for fx in [CGFloat(-11), CGFloat(0), CGFloat(11)] {
                ctx.setStrokeColor(gold.cgColor)
                ctx.setLineWidth(0.8)
                ctx.move(to: CGPoint(x: fx, y: 27))
                ctx.addLine(to: CGPoint(x: fx, y: 31))
                ctx.strokePath()
                fillEllipse(ctx, cx: fx, cy: 31.5, rx: 1, ry: 1.2, color: gold)
            }
            // 胸前金色菱形「福」字斗方
            ctx.saveGState()
            ctx.translateBy(x: -5.5, y: 14)
            ctx.rotate(by: CGFloat.pi / 4)
            let badge = CGPath(roundedRect: CGRect(x: -5, y: -5, width: 10, height: 10),
                               cornerWidth: 1, cornerHeight: 1, transform: nil)
            ctx.setFillColor(deepRed.cgColor)
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(1)
            ctx.addPath(badge)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
            NSString(string: "福").draw(in: CGRect(x: -11, y: 9.5, width: 11, height: 10),
                                        withAttributes: [.font: UIFont.boldSystemFont(ofSize: 8),
                                                         .foregroundColor: gold])
            // 白毛袖口
            for (sx, sy) in [(CGFloat(-16), CGFloat(10)), (CGFloat(16), CGFloat(10))] {
                fillEllipse(ctx, cx: sx, cy: sy, rx: 5.2, ry: 5.6, color: red)
                for (ox, oy) in [(CGFloat(-2), CGFloat(-3)), (CGFloat(0), CGFloat(-4)), (CGFloat(2), CGFloat(-3))] {
                    fillEllipse(ctx, cx: sx + ox, cy: sy + oy, rx: 2.4, ry: 2.2, color: cream)
                }
            }
            // 蓬松白毛领（7 颗毛球沿领口弧线）
            for k in -3...3 {
                let fx = CGFloat(k) * 4.6
                let fy = 1.5 - abs(CGFloat(k)) * 0.35
                fillEllipse(ctx, cx: fx, cy: fy, rx: 3.4, ry: 3.0, color: cream)
                ctx.setStrokeColor(furEdge.cgColor)
                ctx.setLineWidth(0.5)
                ctx.addEllipse(in: CGRect(x: fx - 3.4, y: fy - 3.0, width: 6.8, height: 6.0))
                ctx.strokePath()
            }
            // 小红靴（白毛边 + 金线）
            for bx in [CGFloat(-8), CGFloat(8)] {
                fillEllipse(ctx, cx: bx, cy: 28.5, rx: 5.2, ry: 3.0, color: deepRed)
                fillEllipse(ctx, cx: bx, cy: 26.2, rx: 4.6, ry: 1.8, color: cream)
                ctx.setStrokeColor(gold.cgColor)
                ctx.setLineWidth(0.7)
                ctx.move(to: CGPoint(x: bx - 4, y: 29.5))
                ctx.addLine(to: CGPoint(x: bx + 4, y: 29.5))
                ctx.strokePath()
            }
            ctx.restoreGState()

            // 2. 精致瓜皮帽（六瓣金线 + 深红帽檐 + 帽正 + 金绒球光芒）
            ctx.saveGState()
            let hat = CGMutablePath()
            hat.move(to: CGPoint(x: -13, y: -23))
            hat.addQuadCurve(to: CGPoint(x: 13, y: -23), control: CGPoint(x: 0, y: -39))
            hat.closeSubpath()
            ctx.saveGState()
            ctx.addPath(hat)
            ctx.clip()
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [brightRed.cgColor, deepRed.cgColor] as CFArray,
                                  locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: -13, y: -39), end: CGPoint(x: 13, y: -23), options: [])
            }
            ctx.setStrokeColor(goldDark.cgColor)
            ctx.setLineWidth(0.6)
            for cx in [CGFloat(-7), CGFloat(0), CGFloat(7)] {
                ctx.move(to: CGPoint(x: 0, y: -38))
                ctx.addQuadCurve(to: CGPoint(x: cx, y: -23), control: CGPoint(x: cx * 0.55, y: -31))
            }
            ctx.strokePath()
            ctx.restoreGState()
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(0.9)
            ctx.addPath(hat)
            ctx.strokePath()
            let brim = CGPath(roundedRect: CGRect(x: -15, y: -25.5, width: 30, height: 4.5),
                              cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.setFillColor(deepRed.cgColor)
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(0.9)
            ctx.addPath(brim)
            ctx.drawPath(using: .fillStroke)
            fillEllipse(ctx, cx: 0, cy: -30, rx: 2.2, ry: 2.2, color: gold)
            fillEllipse(ctx, cx: 0, cy: -30, rx: 1.0, ry: 1.0, color: red)
            for a in 0..<6 {
                let ang = Double(a) * .pi / 3
                ctx.setStrokeColor(gold.cgColor)
                ctx.setLineWidth(0.8)
                ctx.move(to: CGPoint(x: CGFloat(cos(ang) * 3.8), y: -39.5 + CGFloat(sin(ang) * 3.8)))
                ctx.addLine(to: CGPoint(x: CGFloat(cos(ang) * 5.5), y: -39.5 + CGFloat(sin(ang) * 5.5)))
                ctx.strokePath()
            }
            fillEllipse(ctx, cx: 0, cy: -39.5, rx: 3.0, ry: 3.0, color: gold)
            fillEllipse(ctx, cx: -0.8, cy: -40.3, rx: 0.9, ry: 0.9, color: cream)
            ctx.restoreGState()

            // 3. 左手：红纸金字春联卷轴（金轴头 + 流苏 + 竖排「新春平安」）
            ctx.saveGState()
            ctx.translateBy(x: -31 + wave, y: 4)
            ctx.rotate(by: (-8 + wave * 1.5) * .pi / 180)
            let strip = CGPath(roundedRect: CGRect(x: -5.5, y: -24, width: 11, height: 44),
                               cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.setFillColor(red.cgColor)
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(1.1)
            ctx.addPath(strip)
            ctx.drawPath(using: .fillStroke)
            for ay in [CGFloat(-25), CGFloat(20.5)] {
                let ax = CGPath(roundedRect: CGRect(x: -7, y: ay, width: 14, height: 3),
                                cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
                ctx.setFillColor(gold.cgColor)
                ctx.addPath(ax)
                ctx.fillPath()
            }
            ctx.setStrokeColor(red.cgColor)
            ctx.setLineWidth(1.0)
            for ox in [CGFloat(-2), CGFloat(0), CGFloat(2)] {
                ctx.move(to: CGPoint(x: ox, y: 23.5))
                ctx.addLine(to: CGPoint(x: ox, y: 28))
            }
            ctx.strokePath()
            for (i, g) in ["新", "春", "平", "安"].enumerated() {
                NSString(string: g).draw(in: CGRect(x: -4.5, y: -21 + CGFloat(i) * 10, width: 9, height: 9),
                                         withAttributes: [.font: UIFont.boldSystemFont(ofSize: 7),
                                                          .foregroundColor: gold])
            }
            drawPaw(ctx, x: 5, y: 6, angle: -20)
            ctx.restoreGState()

            // 4. 右手：竹节竹竿 + 竹叶 + 三串饱满红鞭炮 + 引线火花
            ctx.saveGState()
            ctx.translateBy(x: 30 - wave, y: 4)
            ctx.rotate(by: (12 - wave * 1.5) * .pi / 180)
            ctx.setStrokeColor(bamboo.cgColor)
            ctx.setLineWidth(2.8)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 0, y: 24))
            ctx.addLine(to: CGPoint(x: 4, y: -27))
            ctx.strokePath()
            ctx.setStrokeColor(bambooDark.cgColor)
            ctx.setLineWidth(1.0)
            for by in [CGFloat(-16), CGFloat(-4), CGFloat(8), CGFloat(19)] {
                let bx = 4 * (24 - by) / 51
                ctx.move(to: CGPoint(x: bx - 2, y: by))
                ctx.addLine(to: CGPoint(x: bx + 2, y: by))
            }
            ctx.strokePath()
            for (lx, ly, dir) in [(CGFloat(2.5), CGFloat(-6), CGFloat(-1)), (CGFloat(3), CGFloat(3), CGFloat(1))] {
                ctx.saveGState()
                ctx.translateBy(x: lx, y: ly)
                ctx.rotate(by: dir * 0.6)
                let leaf = CGMutablePath()
                leaf.move(to: .zero)
                leaf.addQuadCurve(to: CGPoint(x: dir * 10, y: -3), control: CGPoint(x: dir * 5, y: -8))
                leaf.addQuadCurve(to: .zero, control: CGPoint(x: dir * 6, y: 1))
                ctx.setFillColor(UIColor(red: 0.42, green: 0.72, blue: 0.34, alpha: 1).cgColor)
                ctx.addPath(leaf)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.setStrokeColor(bambooDark.cgColor)
            ctx.setLineWidth(1.3)
            ctx.move(to: CGPoint(x: 4, y: -27))
            ctx.addLine(to: CGPoint(x: 18, y: -29))
            ctx.strokePath()
            for s in 0..<3 {
                let sx = CGFloat(7 + s * 5)
                let sy = CGFloat(-26) - CGFloat(s) * 0.5
                ctx.setStrokeColor(gold.cgColor)
                ctx.setLineWidth(0.7)
                ctx.move(to: CGPoint(x: sx, y: sy))
                ctx.addLine(to: CGPoint(x: sx, y: sy + 3))
                ctx.strokePath()
                for i in 0..<3 {
                    let by = sy + 3 + CGFloat(i) * 6.5
                    let r = CGPath(roundedRect: CGRect(x: sx - 2.4, y: by - 3, width: 4.8, height: 6.5),
                                   cornerWidth: 1.0, cornerHeight: 1.0, transform: nil)
                    ctx.setFillColor(red.cgColor)
                    ctx.setStrokeColor(gold.cgColor)
                    ctx.setLineWidth(0.6)
                    ctx.addPath(r)
                    ctx.drawPath(using: .fillStroke)
                    ctx.setFillColor(gold.cgColor)
                    ctx.addRect(CGRect(x: sx - 2.4, y: by - 0.5, width: 4.8, height: 1))
                    ctx.fillPath()
                }
            }
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(1)
            ctx.move(to: CGPoint(x: 18, y: -29))
            ctx.addLine(to: CGPoint(x: 21, y: -31))
            ctx.strokePath()
            drawStar(ctx, cx: 22, cy: -32,
                     radius: CGFloat(3.4 + abs(sin(elapsed * 10)) * 1.6), color: gold)
            drawPaw(ctx, x: -4, y: 8, angle: 20)
            ctx.restoreGState()
        }

        // MARK: - 1.35.0 动作：道具与粒子特效（画布坐标）

        private func drawActionEffects(_ ctx: CGContext, action: MascotAction,
                                       elapsed: CFTimeInterval, t: CFTimeInterval) {
            switch action {
            case .shiverCold:
                // 嘴前哈气：三团白雾交替飘出并放大淡出
                for k in 0..<3 {
                    let period: CFTimeInterval = 1.8
                    let p = ((elapsed + Double(k) * 0.6).truncatingRemainder(dividingBy: period)) / period
                    let alpha = CGFloat((1 - p) * 0.62)
                    let r: CGFloat = CGFloat(3 + p * 8)
                    let ox = curX + CGFloat(12 + p * 24)
                    let oy = curY - CGFloat(3 + p * 13) + CGFloat(sin(p * 6 + Double(k)) * 2)
                    ctx.saveGState()
                    ctx.setFillColor(UIColor.white.withAlphaComponent(alpha).cgColor)
                    ctx.addArc(center: CGPoint(x: ox, y: oy), radius: r,
                               startAngle: 0, endAngle: .pi * 2, clockwise: false)
                    ctx.fillPath()
                    ctx.restoreGState()
                }

            case .snowballFight:
                // 左右交替抛出雪球（抛物线）+ 命中雪花飞溅
                let side: CGFloat = sin(elapsed * 5.5) >= 0 ? 1 : -1
                let p = (elapsed.truncatingRemainder(dividingBy: 0.9)) / 0.9
                let sx = curX + side * CGFloat(16 + p * 62)
                let sy = curY - CGFloat(4 + sin(p * .pi) * 28)
                let r: CGFloat = CGFloat(4.5 - p * 1.2)
                ctx.saveGState()
                ctx.setFillColor(UIColor.white.withAlphaComponent(0.95 - p * 0.3).cgColor)
                ctx.setStrokeColor(UIColor(red: 0.72, green: 0.85, blue: 0.96, alpha: 0.9).cgColor)
                ctx.setLineWidth(1)
                ctx.addArc(center: CGPoint(x: sx, y: sy), radius: r,
                           startAngle: 0, endAngle: .pi * 2, clockwise: false)
                ctx.drawPath(using: .fillStroke)
                // 对面飞来的雪球
                let q = ((elapsed + 0.45).truncatingRemainder(dividingBy: 0.9)) / 0.9
                let ex = curX - side * CGFloat(70 - q * 56)
                let ey = curY - CGFloat(8 + sin(q * .pi) * 22)
                ctx.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
                ctx.addArc(center: CGPoint(x: ex, y: ey), radius: 3.8,
                           startAngle: 0, endAngle: .pi * 2, clockwise: false)
                ctx.fillPath()
                ctx.restoreGState()
                if p > 0.75 {
                    for k in 0..<4 {
                        let ang = Double(k) * .pi / 2 + elapsed
                        let dist = CGFloat((p - 0.75) * 60)
                        fillEllipse(ctx,
                                    cx: curX + side * 58 + CGFloat(cos(ang)) * dist,
                                    cy: curY - 8 + CGFloat(sin(ang)) * dist,
                                    rx: 1.6, ry: 1.6,
                                    color: UIColor.white.withAlphaComponent(0.8))
                    }
                }

            case .umbrella:
                // 小伞：半圆伞面（四色分瓣）+ 伞骨 + 弯钩伞柄 + 伞面弹开的雨滴
                let ux = curX, uy = curY - lambH * 0.62 - 2
                let R: CGFloat = 36
                ctx.saveGState()
                // 伞柄
                ctx.setStrokeColor(UIColor(red: 0.50, green: 0.40, blue: 0.34, alpha: 1).cgColor)
                ctx.setLineWidth(2)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: ux, y: uy))
                ctx.addLine(to: CGPoint(x: ux, y: uy + 34))
                ctx.addArc(center: CGPoint(x: ux - 4, y: uy + 34), radius: 4,
                           startAngle: 0, endAngle: .pi, clockwise: false)
                ctx.strokePath()
                // 四瓣伞面
                let petals: [UIColor] = [
                    UIColor(red: 0.98, green: 0.45, blue: 0.52, alpha: 1),
                    UIColor(red: 1, green: 1, blue: 1, alpha: 1),
                    UIColor(red: 0.45, green: 0.78, blue: 0.94, alpha: 1),
                    UIColor(red: 1, green: 1, blue: 1, alpha: 1)
                ]
                for i in 0..<4 {
                    let a0 = .pi + CGFloat(i) * .pi / 4
                    let a1 = a0 + .pi / 4
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: ux, y: uy))
                    path.addArc(center: CGPoint(x: ux, y: uy), radius: R,
                                startAngle: a0, endAngle: a1, clockwise: false)
                    path.closeSubpath()
                    ctx.setFillColor(petals[i].cgColor)
                    ctx.addPath(path)
                    ctx.fillPath()
                }
                ctx.setStrokeColor(UIColor(red: 0.35, green: 0.48, blue: 0.60, alpha: 0.8).cgColor)
                ctx.setLineWidth(1)
                ctx.addArc(center: CGPoint(x: ux, y: uy), radius: R,
                           startAngle: .pi, endAngle: 0, clockwise: false)
                ctx.strokePath()
                // 伞尖
                ctx.setFillColor(UIColor(red: 0.35, green: 0.48, blue: 0.60, alpha: 1).cgColor)
                ctx.addEllipse(in: CGRect(x: ux - 2, y: uy - 5, width: 4, height: 4))
                ctx.fillPath()
                // 雨滴打在伞面弹开
                ctx.setStrokeColor(UIColor(red: 0.60, green: 0.80, blue: 0.98, alpha: 0.85).cgColor)
                ctx.setLineWidth(1.2)
                for k in 0..<5 {
                    let p = ((elapsed * 1.6 + Double(k) * 0.37).truncatingRemainder(dividingBy: 1))
                    let ax = ux + CGFloat(-28 + k * 14)
                    let ay = uy - CGFloat(sqrt(max(0, R * R - (ax - ux) * (ax - ux)))) + 2
                    let bounce = CGFloat(p * 9)
                    ctx.move(to: CGPoint(x: ax, y: ay - 7 + bounce))
                    ctx.addLine(to: CGPoint(x: ax + (k % 2 == 0 ? 3 : -3), y: ay - 3 + bounce))
                }
                ctx.strokePath()
                ctx.restoreGState()

            case .dizzyStars:
                // 头顶三颗旋转金星
                for k in 0..<3 {
                    let ang = elapsed * 4.2 + Double(k) * (2 * .pi / 3)
                    let sx = curX + CGFloat(cos(ang) * 22)
                    let sy = curY - lambH * 0.55 - 6 + CGFloat(sin(ang) * 6)
                    drawStar(ctx, cx: sx, cy: sy, radius: 5.5,
                             color: UIColor(red: 1, green: 0.80, blue: 0.22, alpha: 0.95))
                }

            case .heart:
                for k in 0..<2 {
                    let p = ((elapsed + Double(k) * 1.1).truncatingRemainder(dividingBy: 2.2)) / 2.2
                    let hx = curX + CGFloat(sin(p * 5 + Double(k)) * 12 + (k == 0 ? -16 : 16))
                    let hy = curY - lambH * 0.45 - CGFloat(p * 34)
                    drawHeart(ctx, cx: hx, cy: hy, size: CGFloat(6 + p * 3),
                              color: UIColor(red: 1, green: 0.42, blue: 0.56, alpha: 0.9),
                              alpha: CGFloat(1 - p))
                }

            case .sleepyYawn:
                for k in 0..<3 {
                    let p = ((elapsed + Double(k) * 0.8).truncatingRemainder(dividingBy: 2.4)) / 2.4
                    let zx = curX + CGFloat(16 + p * 16)
                    let zy = curY - lambH * 0.42 - CGFloat(p * 30)
                    let font = UIFont.systemFont(ofSize: CGFloat(9 + k * 3), weight: .bold)
                    NSString(string: "Z").draw(
                        at: CGPoint(x: zx, y: zy),
                        withAttributes: [.font: font,
                                         .foregroundColor: UIColor(red: 0.45, green: 0.62, blue: 0.86, alpha: CGFloat(1 - p))])
                }

            case .jumpJoy, .cheer, .sunnyStretch, .greeting:
                let count = action == .sunnyStretch ? 6 : 4
                for k in 0..<count {
                    let ang = Double(k) * (2 * .pi / Double(count)) + elapsed * 1.6
                    let sx = curX + CGFloat(cos(ang) * 38)
                    let sy = curY + CGFloat(sin(ang) * 36)
                    drawStar(ctx, cx: sx, cy: sy,
                             radius: action == .sunnyStretch ? 4.2 : 3.2,
                             color: UIColor(red: 1, green: 0.84, blue: 0.30,
                                            alpha: CGFloat(0.45 + 0.45 * abs(sin(elapsed * 3 + Double(k))))))
                }

            case .facepalm:
                fillEllipse(ctx, cx: curX + 15, cy: curY - 12 + CGFloat(sin(elapsed * 3) * 2),
                            rx: 2, ry: 3.2,
                            color: UIColor(red: 0.45, green: 0.78, blue: 0.98, alpha: 0.9))

            case .bubble:
                // 吹泡泡：半透明彩虹泡泡从嘴边飘出
                let colors: [UIColor] = [
                    UIColor(red: 0.65, green: 0.90, blue: 1, alpha: 0.55),
                    UIColor(red: 1, green: 0.78, blue: 0.88, alpha: 0.55),
                    UIColor(red: 0.85, green: 0.96, blue: 0.78, alpha: 0.55)
                ]
                for k in 0..<3 {
                    let p = ((elapsed + Double(k) * 0.95).truncatingRemainder(dividingBy: 2.85)) / 2.85
                    let r: CGFloat = CGFloat(3.5 + p * 7)
                    let bx = curX + CGFloat(12 + p * 34) + CGFloat(sin(p * 8 + Double(k)) * 3)
                    let by = curY - CGFloat(2 + p * 28)
                    ctx.saveGState()
                    ctx.setFillColor(colors[k].withAlphaComponent(1 - p).cgColor)
                    ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.9 - p * 0.5).cgColor)
                    ctx.setLineWidth(1)
                    ctx.addArc(center: CGPoint(x: bx, y: by), radius: r,
                               startAngle: 0, endAngle: .pi * 2, clockwise: false)
                    ctx.drawPath(using: .fillStroke)
                    ctx.restoreGState()
                }

            case .flutter:
                // 扑棱翅膀飘落两片小羽毛
                for k in 0..<2 {
                    let p = ((elapsed + Double(k) * 1.1).truncatingRemainder(dividingBy: 2.2)) / 2.2
                    let fx = curX + (k == 0 ? -28 : 28) + CGFloat(sin(p * 6 + Double(k)) * 6)
                    let fy = curY + CGFloat(p * 36 - 6)
                    fillEllipse(ctx, cx: fx, cy: fy, rx: 3, ry: 1.6,
                                color: UIColor.white.withAlphaComponent(0.9 - p * 0.6))
                }

            case .firecrackerPop:
                // 鞭炮噼啪：金色火花 + 红纸屑四散
                for k in 0..<6 {
                    let p = (elapsed.truncatingRemainder(dividingBy: 0.8)) / 0.8
                    let ang = Double(k) * (2 * .pi / 6) + elapsed
                    let dist = CGFloat(p * 20)
                    let fx = curX + 48 + CGFloat(cos(ang)) * dist
                    let fy = curY - 26 + CGFloat(sin(ang)) * dist
                    if k % 2 == 0 {
                        drawStar(ctx, cx: fx, cy: fy, radius: 2.5,
                                 color: UIColor(red: 1, green: 0.85, blue: 0.25, alpha: CGFloat(1 - p)))
                    } else {
                        fillEllipse(ctx, cx: fx, cy: fy, rx: 1.5, ry: 1.5,
                                    color: UIColor(red: 0.90, green: 0.16, blue: 0.16, alpha: CGFloat(1 - p)))
                    }
                }

            case .coupletWave:
                for k in 0..<2 {
                    let sx = curX + (k == 0 ? -38 : 38)
                    let sy = curY - 22 + CGFloat(sin(elapsed * 4 + Double(k)) * 4)
                    drawStar(ctx, cx: sx, cy: sy, radius: 2.8,
                             color: UIColor(red: 1, green: 0.85, blue: 0.30,
                                            alpha: CGFloat(0.5 + 0.45 * abs(sin(elapsed * 5 + Double(k))))))
                }

            case .idle, .spin, .foggyScarf, .snowmanCos, .tummyHold,
                 .giggle, .headTilt, .lookAround, .hop:
                break
            }
        }

        // MARK: - 绘制基础图元

        private func fillEllipse(_ ctx: CGContext, cx: CGFloat, cy: CGFloat,
                                 rx: CGFloat, ry: CGFloat, color: UIColor) {
            ctx.saveGState()
            ctx.setFillColor(color.cgColor)
            ctx.addEllipse(in: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
            ctx.fillPath()
            ctx.restoreGState()
        }

        private func drawPaw(_ ctx: CGContext, x: CGFloat, y: CGFloat, angle: CGFloat) {
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: angle * .pi / 180)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.setStrokeColor(UIColor(red: 0.78, green: 0.86, blue: 0.90, alpha: 1).cgColor)
            ctx.setLineWidth(1)
            let r = CGRect(x: -5.5, y: -4, width: 11, height: 8)
            ctx.addEllipse(in: r)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }

        private func drawBlush(_ ctx: CGContext, color: UIColor) {
            fillEllipse(ctx, cx: faceCX - 11.2, cy: 0.7, rx: 4.3, ry: 2.7, color: color)
            fillEllipse(ctx, cx: faceCX + 11.2, cy: 0.7, rx: 4.3, ry: 2.7, color: color)
        }

        /// 弯弯笑眼（闭眼 ^ ^）
        private func drawSmileEyes(_ ctx: CGContext, color: UIColor) {
            ctx.saveGState()
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineCap(.round)
            for dx in [-eyeDX, eyeDX] {
                let cx = faceCX + dx
                ctx.move(to: CGPoint(x: cx - 3.0, y: eyeY + 0.5))
                ctx.addQuadCurve(to: CGPoint(x: cx + 3.0, y: eyeY + 0.5),
                                 control: CGPoint(x: cx, y: eyeY - 3.2))
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        /// 圆润大眼（带高光），lookX 控制视线左右
        private func drawRoundEyes(_ ctx: CGContext, color: UIColor, lookX: CGFloat = 0) {
            for dx in [-eyeDX, eyeDX] {
                let cx = faceCX + dx
                fillEllipse(ctx, cx: cx, cy: eyeY, rx: 2.9, ry: 3.2, color: color)
                fillEllipse(ctx, cx: cx + 0.8 + lookX, cy: eyeY - 1.1, rx: 1.0, ry: 1.0,
                            color: UIColor.white)
                fillEllipse(ctx, cx: cx - 0.9 + lookX, cy: eyeY + 1.3, rx: 0.55, ry: 0.55,
                            color: UIColor.white.withAlphaComponent(0.8))
            }
        }

        /// 小嘴：微笑「ω」或张嘴笑（带小舌头）
        private func drawSmileMouth(_ ctx: CGContext, color: UIColor, open: Bool) {
            let mx = faceCX - 0.6
            let my: CGFloat = 1.2
            if open {
                fillEllipse(ctx, cx: mx, cy: my + 1.4, rx: 2.3, ry: 2.7, color: color)
                fillEllipse(ctx, cx: mx, cy: my + 2.5, rx: 1.4, ry: 1.1,
                            color: UIColor(red: 0.94, green: 0.48, blue: 0.55, alpha: 1))
            } else {
                ctx.saveGState()
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(1.2)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: mx, y: my - 0.1))
                ctx.addQuadCurve(to: CGPoint(x: mx - 2.9, y: my + 0.4),
                                 control: CGPoint(x: mx - 1.7, y: my + 2.9))
                ctx.move(to: CGPoint(x: mx, y: my - 0.1))
                ctx.addQuadCurve(to: CGPoint(x: mx + 2.9, y: my + 0.4),
                                 control: CGPoint(x: mx + 1.7, y: my + 2.9))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }

        private func drawScarf(_ ctx: CGContext, color: UIColor) {
            ctx.saveGState()
            ctx.setFillColor(color.cgColor)
            let band = CGPath(roundedRect: CGRect(x: -17, y: 6, width: 34, height: 8),
                              cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(band)
            ctx.fillPath()
            let tail = CGPath(roundedRect: CGRect(x: 7, y: 12, width: 7, height: 16),
                              cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(tail)
            ctx.fillPath()
            ctx.restoreGState()
        }

        private func drawStar(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, radius: CGFloat, color: UIColor) {
            let path = CGMutablePath()
            for i in 0..<10 {
                let r = i % 2 == 0 ? radius : radius * 0.45
                let ang = -Double.pi / 2 + Double(i) * Double.pi / 5
                let p = CGPoint(x: cx + CGFloat(cos(ang)) * r, y: cy + CGFloat(sin(ang)) * r)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            ctx.saveGState()
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        private func drawHeart(_ ctx: CGContext, cx: CGFloat, cy: CGFloat,
                               size: CGFloat, color: UIColor, alpha: CGFloat) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: cx, y: cy + size))
            path.addQuadCurve(to: CGPoint(x: cx - size, y: cy - size * 0.2),
                              control: CGPoint(x: cx - size * 1.3, y: cy - size * 0.3))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy - size * 0.6),
                              control: CGPoint(x: cx - size * 0.6, y: cy - size * 1.0))
            path.addQuadCurve(to: CGPoint(x: cx + size, y: cy - size * 0.2),
                              control: CGPoint(x: cx + size * 0.6, y: cy - size * 1.0))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy + size),
                              control: CGPoint(x: cx + size * 1.3, y: cy - size * 0.3))
            path.closeSubpath()
            ctx.saveGState()
            ctx.setAlpha(alpha)
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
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
