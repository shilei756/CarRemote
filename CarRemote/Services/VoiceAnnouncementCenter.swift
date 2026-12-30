import AVFoundation
import SwiftUI
import UIKit

// MARK: - v3.3.1 全 App「语音 + 文字」播报中心（全神经语音音色）

/// 音色与用户提供的 8 条小羊神经语音完全一致：
/// Edge TTS `zh-CN-XiaoxiaoNeural`，语速 +10%、音调 +30Hz（可爱童声）。
/// 所有新增播报优先从 `voice_phrases.json` 短语库匹配同音色 mp3 顺序播放；
/// 库外任意文字用 `NeuralVoiceOnlineSynthesizer` 联网实时合成同音色并缓存；
/// 仅彻底断网时才降级系统 TTS。
final class VoiceAnnouncementCenter: NSObject, AVSpeechSynthesizerDelegate {

    static let shared = VoiceAnnouncementCenter()

    enum Segment {
        case raw(String)          // 本地预生成同音色 mp3 文件名
        case neuralOnline(String) // 库外任意文字：在线同音色神经合成并缓存
        case speech(String)       // 兜底：离线且在线合成失败时的系统 TTS
    }

    private struct QueueItem {
        let segment: Segment
        let onFinish: (() -> Void)?
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let audioPlayer = AVQueuePlayer()
    private var queue: [QueueItem] = []
    private var busy = false
    private var stopped = false
    private var generation = 0
    private var generationAtLastStart = 0
    private var itemToken: NSObjectProtocol?
    private var fallbackWork: DispatchWorkItem?
    private var currentOnFinish: (() -> Void)?

    // 短语索引：规范化文本 -> mp3 文件名；按长度降序贪心匹配
    private var phraseIndex: [String: String] = [:]
    private var sortedKeys: [String] = []
    private var maxKeyLength = 0

    private override init() {
        super.init()
        synthesizer.delegate = self
        loadPhraseIndex()
        NotificationCenter.default.addObserver(
            self, selector: #selector(stopForBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(stopForBackground),
            name: UIApplication.willResignActiveNotification, object: nil
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func stopForBackground() { stop() }

    private func loadPhraseIndex() {
        guard let url = Bundle.main.url(forResource: "voice_phrases", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return
        }
        phraseIndex = dict
        sortedKeys = dict.keys.sorted { $0.count > $1.count }
        maxKeyLength = sortedKeys.first?.count ?? 0
    }

    // MARK: - 对外入口

    /// 任意界面文案 → 自动拆成同音色神经语音序列并播报。
    func speak(_ rawText: String, interrupt: Bool = true, onFinish: (() -> Void)? = nil) {
        let segments = Self.plan(rawText, index: phraseIndex, sortedKeys: sortedKeys, maxLength: maxKeyLength)
        speakSegments(segments, interrupt: interrupt, onFinish: onFinish)
    }

    /// 直接播报指定神经语音段序列（小羊首次汇报用：开场 mp3 → 数值神经语音 → 情绪尾句）。
    func speakSegments(_ segments: [Segment], interrupt: Bool = true, onFinish: (() -> Void)? = nil) {
        DispatchQueue.main.async {
            if interrupt {
                self.generation += 1
                self.stopped = false
                self.queue.removeAll()
                self.clearCurrent()
            }
            guard !segments.isEmpty else {
                onFinish?()
                return
            }
            for (i, seg) in segments.enumerated() {
                self.queue.append(QueueItem(segment: seg, onFinish: i == segments.count - 1 ? onFinish : nil))
            }
            self.pump()
        }
    }

    /// 把文本拆成神经语音段（供小羊首次汇报拼装数值段使用）
    static func plan(_ raw: String) -> [Segment] {
        plan(raw, index: shared.phraseIndex, sortedKeys: shared.sortedKeys, maxLength: shared.maxKeyLength)
    }

    func stop() {
        DispatchQueue.main.async {
            self.generation += 1
            self.stopped = true
            self.queue.removeAll()
            self.clearCurrent()
        }
    }

    private func clearCurrent() {
        fallbackWork?.cancel()
        fallbackWork = nil
        itemToken = nil
        currentOnFinish = nil
        audioPlayer.pause()
        audioPlayer.removeAllItems()
        synthesizer.stopSpeaking(at: .immediate)
        busy = false
    }

    // MARK: - 队列驱动

    private func pump() {
        guard !busy, !stopped, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        let gen = generation
        switch item.segment {
        case .raw(let name):
            guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else {
                item.onFinish?()
                pump()
                return
            }
            play(rawURL: url, item: item, gen: gen)

        case .neuralOnline(let text):
            busy = true
            generationAtLastStart = gen
            Task {
                let url = await NeuralVoiceOnlineSynthesizer.shared.synthesize(text)
                await MainActor.run {
                    guard self.generation == gen else { return }
                    if let url {
                        self.play(rawURL: url, item: item, gen: gen)
                    } else {
                        // 离线或在线服务不可达：降级系统 TTS，仍保留完整文字播报
                        self.busy = false
                        self.queue.insert(QueueItem(segment: .speech(text), onFinish: item.onFinish), at: 0)
                        self.pump()
                    }
                }
            }

        case .speech(let text):
            let u = AVSpeechUtterance(string: text)
            u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
                ?? AVSpeechSynthesisVoice(language: "zh-Hans")
            // 兜底仍尽量向神经童声靠拢
            u.rate = 0.54
            u.pitchMultiplier = 1.28
            u.volume = 1.0
            busy = true
            generationAtLastStart = gen
            currentOnFinish = item.onFinish
            synthesizer.speak(u)
            fallbackWork?.cancel()
            let expected = max(1.2, Double(text.count) * 0.28) + 2.0
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == gen, self.busy else { return }
                self.synthesizer.stopSpeaking(at: .immediate)
                self.afterCurrent(item.onFinish)
            }
            fallbackWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + expected, execute: work)
        }
    }

    private func play(rawURL url: URL, item: QueueItem, gen: Int) {
        busy = true
        generationAtLastStart = gen
        currentOnFinish = item.onFinish
        let avItem = AVPlayerItem(url: url)
        audioPlayer.removeAllItems()
        audioPlayer.insert(avItem, after: nil)
        if let token = itemToken { NotificationCenter.default.removeObserver(token) }
        itemToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: avItem, queue: .main
        ) { [weak self] _ in
            guard let self, self.generation == gen else { return }
            self.afterCurrent(item.onFinish)
        }
        // 播放失败的兜底（损坏/格式不支持）
        fallbackWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == gen, self.busy else { return }
            self.afterCurrent(item.onFinish)
        }
        fallbackWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
        audioPlayer.play()
    }

    private func afterCurrent(_ onFinish: (() -> Void)?) {
        fallbackWork?.cancel()
        fallbackWork = nil
        if let token = itemToken {
            NotificationCenter.default.removeObserver(token)
            itemToken = nil
        }
        audioPlayer.pause()
        audioPlayer.removeAllItems()
        let done = onFinish ?? currentOnFinish
        currentOnFinish = nil
        busy = false
        done?()
        pump()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.generation == self.generationAtLastStart, self.busy else { return }
            self.afterCurrent(nil)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        // 由 stop()/interrupt 主动取消时 generation 已变化，忽略；其余由超时兜底推进
    }

    // MARK: - 文本规范化与神经语音切分

    /// 界面文案 → 朗读文本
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

    /// 与生成脚本 normalize() 完全一致的匹配键
    private static func normalizedKey(_ speakable: String) -> String {
        var s = speakable
        // 逐字符重建：去掉非数字之间的句点，保留小数点的 "."
        let chars = Array(s)
        var cleaned = ""
        for (idx, ch) in chars.enumerated() {
            if ch == "." {
                let prevIsDigit = idx > 0 && chars[idx - 1].isNumber
                let nextIsDigit = idx + 1 < chars.count && chars[idx + 1].isNumber
                if prevIsDigit && nextIsDigit { cleaned.append(ch) }
                continue
            }
            cleaned.append(ch)
        }
        s = cleaned
        for ch in ["「", "」", "『", "』", "【", "】", "[", "]", "（", "）", "(", ")",
                   "：", ":", "，", ",", "。", "、", "；", ";", "!", "！", "?", "？",
                   " ", "\n", "\t", "/", "-", "—", "·", "～", "~", "%"] {
            s = s.replacingOccurrences(of: ch, with: "")
        }
        return s
    }

    /// 贪心最长匹配：把任意文案拆为同音色神经语音片段；未覆盖部分降级 TTS
    private static func plan(
        _ raw: String, index: [String: String], sortedKeys: [String], maxLength: Int
    ) -> [Segment] {
        let key = normalizedKey(speakable(raw))
        guard !key.isEmpty else { return [] }
        let chars = Array(key)
        var out: [Segment] = []
        var residual = ""
        var i = 0

        func flushResidual() {
            let t = residual.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.neuralOnline(t)) }
            residual = ""
        }

        while i < chars.count {
            // 1. 优先匹配完整短语（最长优先；纯数字短语交给数字分支，避免 "45.5" 被截断）
            var matched: String? = nil
            let upper = min(maxLength, chars.count - i)
            if upper > 0 {
                for len in stride(from: upper, through: 1, by: -1) {
                    let sub = String(chars[i..<(i + len)])
                    guard let name = index[sub] else { continue }
                    if sub.allSatisfy({ $0.isNumber }) && name.hasPrefix("num_") { continue }
                    flushResidual()
                    out.append(.raw(name))
                    matched = sub
                    i += len
                    break
                }
            }
            if matched != nil { continue }

            // 2. 数字串（含小数）→ 数字神经语音片段
            if chars[i].isNumber {
                var j = i
                var num = ""
                while j < chars.count, chars[j].isNumber || (chars[j] == "." && j + 1 < chars.count && chars[j + 1].isNumber) {
                    num.append(chars[j])
                    j += 1
                }
                var numSegs: [Segment] = []
                let parts = num.split(separator: ".", omittingEmptySubsequences: false)
                for (pi, part) in parts.enumerated() {
                    if pi > 0 { numSegs.append(.raw("num_dot")) }
                    if let intVal = Int(part), let name = index[String(intVal)] {
                        numSegs.append(.raw(name))
                    } else {
                        for d in part {
                            if let name = index[String(d)] { numSegs.append(.raw(name)) }
                        }
                    }
                }
                if !numSegs.isEmpty {
                    flushResidual()
                    out.append(contentsOf: numSegs)
                    i = j
                    continue
                }
            }

            // 3. 未覆盖字符累计到兜底 TTS
            residual.append(chars[i])
            i += 1
        }
        flushResidual()
        return out
    }
}

// MARK: - 小羊语音队列（全部复用同一神经语音引擎，不叠音）

enum MascotVoicePlayer {
    typealias Segment = VoiceAnnouncementCenter.Segment

    static func enqueue(_ segments: [Segment]) {
        VoiceAnnouncementCenter.shared.speakSegments(segments, interrupt: true)
    }

    static func stop() {
        VoiceAnnouncementCenter.shared.stop()
    }
}

// MARK: - 小羊播报通知（由 DashboardView / ToastModifier 转发到小羊气泡）

extension Notification.Name {
    static let mascotActionTip = Notification.Name("carremote.mascotActionTip")
    static let mascotOpeningReport = Notification.Name("carremote.mascotOpeningReport")
    static let mascotCancelReport = Notification.Name("carremote.mascotCancelReport")
}
