import AVFoundation
import SwiftUI
import UIKit

// MARK: - v3.3.1 全局「语音 + 文字」播报中心

/// 全 App 统一中文语音播报出口（所有 toast / 操作反馈自动接入）。
/// - 语速、音调对齐安卓 v3.3.1 活泼分句 TTS（rate 1.06 / pitch 1.28）
/// - 队列串行、切后台立即停播、不叠音
/// - 播报前净化文案：去 emoji、把单位转成中文读法、去掉通道标签
final class VoiceAnnouncementCenter: NSObject, AVSpeechSynthesizerDelegate {

    static let shared = VoiceAnnouncementCenter()

    private let synthesizer = AVSpeechSynthesizer()
    private var pending: [String] = []
    private var finishQueue: [() -> Void] = []
    private var isSpeaking = false
    private var stopped = false
    private var finishHandler: (() -> Void)?
    private var generation = 0

    /// 语速：AVSpeech 0.54 ≈ 安卓 TextToSpeech 1.06（略快、活泼）
    private let speechRate: Float = 0.54
    /// 音调：对齐安卓 1.28（轻快童声感）
    private let speechPitch: Float = 1.28

    override init() {
        super.init()
        synthesizer.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(stopForBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func stopForBackground() { stop() }

    /// 入队播报。interrupt=true 时打断当前播报（新操作反馈优先）。
    func speak(_ rawText: String, interrupt: Bool = true, onFinish: (() -> Void)? = nil) {
        let text = Self.speakable(rawText)
        guard !text.isEmpty else {
            onFinish?()
            return
        }
        DispatchQueue.main.async {
            self.stopped = false
            if interrupt {
                self.generation += 1
                self.pending.removeAll()
                self.finishQueue.removeAll()
                self.finishHandler = nil
                self.synthesizer.stopSpeaking(at: .immediate)
                self.isSpeaking = false
                self.finishHandler = onFinish
                self.startSpeaking(text, gen: self.generation)
            } else {
                self.pending.append(text)
                if let onFinish { self.finishQueue.append(onFinish) }
                self.pump()
            }
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.generation += 1
            self.stopped = true
            self.pending.removeAll()
            self.finishQueue.removeAll()
            self.finishHandler = nil
            self.isSpeaking = false
            self.synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func pump() {
        guard !isSpeaking, !stopped, !pending.isEmpty else { return }
        let text = pending.removeFirst()
        finishHandler = finishQueue.isEmpty ? nil : finishQueue.removeFirst()
        startSpeaking(text, gen: generation)
    }

    private func fireFinish() {
        let h = finishHandler
        finishHandler = nil
        h?()
    }

    private func startSpeaking(_ text: String, gen: Int) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            ?? AVSpeechSynthesisVoice(language: "zh-Hans")
        u.rate = speechRate
        u.pitchMultiplier = speechPitch
        u.volume = 1.0
        isSpeaking = true
        generationAtLastStart = gen
        synthesizer.speak(u)
        // 兜底：无中文语音/引擎异常时仍能推进队列，不影响已被打断的旧段
        let expected = max(1.2, Double(text.count) * 0.28)
        DispatchQueue.main.asyncAfter(deadline: .now() + expected + 2.0) { [weak self] in
            guard let self, gen == self.generation, self.isSpeaking, !self.stopped else { return }
            self.synthesizer.stopSpeaking(at: .immediate)
            self.isSpeaking = false
            self.fireFinish()
            self.pump()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.generation == self.generationAtLastStart else { return }
            self.isSpeaking = false
            self.fireFinish()
            self.pump()
        }
    }

    /// 记录每段开始时的 generation，避免旧 utterance 的回调误推进新队列
    private var generationAtLastStart = 0

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.generation == self.generationAtLastStart else { return }
            self.isSpeaking = false
            if self.stopped {
                self.finishHandler = nil
            } else {
                self.fireFinish()
                self.pump()
            }
        }
    }

    /// 把界面文案转成适合朗读的自然中文
    static func speakable(_ raw: String) -> String {
        var s = raw
        let symbols = ["✅", "❌", "⚠️", "ℹ️", "🔔", "🚗", "📍", "🎉", "✨", "～", "~"]
        for sym in symbols { s = s.replacingOccurrences(of: sym, with: "") }
        s = s.replacingOccurrences(of: "[官方直连] ", with: "通过官方直连通道，")
        s = s.replacingOccurrences(of: "[开放平台] ", with: "通过开放平台通道，")
        s = s.replacingOccurrences(of: "[原生] ", with: "通过原生通道，")
        s = s.replacingOccurrences(of: "[open] ", with: "通过开放平台通道，")
        s = s.replacingOccurrences(of: "[official] ", with: "通过官方直连通道，")
        s = s.replacingOccurrences(of: "[native] ", with: "通过原生通道，")
        s = s.replacingOccurrences(of: "°C", with: "摄氏度")
        s = s.replacingOccurrences(of: "℃", with: "摄氏度")
        s = s.replacingOccurrences(of: " km", with: " 公里")
        s = s.replacingOccurrences(of: "KM", with: "公里")
        s = s.replacingOccurrences(of: " L)", with: " 升)")
        s = s.replacingOccurrences(of: " L，", with: " 升，")
        s = s.replacingOccurrences(of: "L ", with: "升 ")
        s = s.replacingOccurrences(of: "V，", with: "伏，")
        s = s.replacingOccurrences(of: "·", with: "，")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 小羊语音队列（8 条神经语音 + 活泼 TTS，对齐安卓 MascotVoicePlayer.kt）

enum MascotVoicePlayer {
    enum Segment {
        case raw(String)      // 8 条 mp3 文件名（不含扩展名）
        case speech(String)   // 动态数值 TTS
    }

    private static var player: AVPlayer?
    private static var queue: [Segment] = []
    private static var busy = false
    private static var stopped = false
    private static var obsToken: NSObjectProtocol?

    static func enqueue(_ segments: [Segment]) {
        stopped = false
        queue = segments
        pump()
    }

    static func stop() {
        stopped = true
        queue.removeAll()
        busy = false
        if let token = obsToken {
            NotificationCenter.default.removeObserver(token)
            obsToken = nil
        }
        player?.pause()
        player = nil
        VoiceAnnouncementCenter.shared.stop()
    }

    private static func pump() {
        guard !busy, !stopped, !queue.isEmpty else { return }
        let seg = queue.removeFirst()
        switch seg {
        case .raw(let name):
            guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else {
                pump()
                return
            }
            busy = true
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            player = p
            if let token = obsToken { NotificationCenter.default.removeObserver(token) }
            obsToken = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
            ) { _ in
                rawDidFinish()
            }
            p.play()
        case .speech(let text):
            busy = true
            VoiceAnnouncementCenter.shared.speak(text, interrupt: false) {
                self.busy = false
                self.pump()
            }
        }
    }

    private static func rawDidFinish() {
        if let token = obsToken {
            NotificationCenter.default.removeObserver(token)
            obsToken = nil
        }
        player = nil
        busy = false
        pump()
    }
}

// MARK: - 小羊播报通知（由 DashboardView / ToastModifier 转发到小羊气泡）

extension Notification.Name {
    static let mascotActionTip = Notification.Name("carremote.mascotActionTip")
    static let mascotOpeningReport = Notification.Name("carremote.mascotOpeningReport")
    static let mascotCancelReport = Notification.Name("carremote.mascotCancelReport")
}
