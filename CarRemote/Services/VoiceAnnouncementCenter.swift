import AVFoundation
import SwiftUI
import UIKit
import CarCore

// MARK: - v3.3.1 全 App「语音 + 文字」播报中心（全神经语音音色，1.34.0 连续无卡顿引擎）

/// 音色与用户提供的 8 条小羊神经语音完全一致：
/// Edge TTS `zh-CN-XiaoxiaoNeural`，语速 +10%、音调 +30Hz（可爱童声）。
///
/// 1.34.0 消除「遇到字母 / 数字就卡顿」的两处根因：
/// 1) 旧版把每个数字拆成单独 mp3，每读一个数字都重建 AVQueuePlayer → 逐个缓冲停顿；
///    现改为 AVAudioEngine + AVAudioPlayerNode，把全部片段解码成 PCM 后在同一时间轴连续排程，段间零间隙。
/// 2) 旧版未命中短语库的字母 / 数字逐字符发起在线合成，每个字符一次网络往返；
///    现改为把连续未覆盖文本合并为整段（含数字、字母、单位），一次在线合成、本地缓存，顺序自然连读。
final class VoiceAnnouncementCenter: NSObject, AVSpeechSynthesizerDelegate {

    static let shared = VoiceAnnouncementCenter()

    /// 1.35.0 播报分类，对应「我的」里可独立开关的语音入口
    enum AnnouncementCategory {
        case opening   // 开屏首次车况汇报
        case command   // 控车指令执行中 / 成功 / 失败
        case general   // 刷新车况 / 车牌 / 车皮 / 卡密 / 全景等其他提示
        case interaction // 戳小羊互动语音
    }

    /// 按当前设置判断该分类是否允许播报（每次读取最新存档，改开关立即生效）
    static func isEnabled(_ category: AnnouncementCategory) -> Bool {
        let s = SharedStore.loadSettings()
        guard s.voiceEnabled else { return false }
        switch category {
        case .opening:     return s.openingVoiceEnabled
        case .command:     return s.commandVoiceEnabled
        case .general:     return s.otherVoiceEnabled
        case .interaction: return s.otherVoiceEnabled
        }
    }

    enum Segment {
        case raw(String)           // 本地预生成同音色 mp3 文件名
        case neuralOnline(String)  // 库外任意文字：在线同音色合成并缓存
        case speech(String)        // 仅显式指定时的系统 TTS 兜底
    }

    private struct QueueItem {
        let segment: Segment
        let onFinish: (() -> Void)?
    }

    private enum PlayUnit {
        case url(URL)
        case speech(String)
    }

    /// 只有长度 ≥ 5 的完整短语才切成本地 mp3；
    /// 短词、单位、数字、字母一律并入在线神经合成整段，避免碎片化播放与多次网络请求。
    private static let minRawPhraseLength = 5

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let synthesizer = AVSpeechSynthesizer()
    /// 全部神经语音素材统一 24kHz / mono，直接按此格式解码与排程
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: 24000, channels: 1, interleaved: false)!
    private let bufferCache = NSCache<NSString, AVAudioPCMBuffer>()
    private var engineReady = false

    private var queue: [QueueItem] = []
    private var activeTask: Task<Void, Never>?
    private var busy = false
    private var stopped = false
    private var generation = 0
    private var generationAtLastStart = 0
    private var fallbackWork: DispatchWorkItem?
    private var currentOnFinish: (() -> Void)?

    // 短语索引：规范化文本 -> mp3 文件名
    private var phraseIndex: [String: String] = [:]
    private var sortedKeys: [String] = []
    private var maxKeyLength = 0

    private override init() {
        super.init()
        bufferCache.countLimit = 160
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
        NotificationCenter.default.addObserver(
            self, selector: #selector(onVoiceSettingsChanged),
            name: .voiceSettingsDidChange, object: nil
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func stopForBackground() { stop() }
    @objc private func onVoiceSettingsChanged() { stop() }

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
    func speak(_ rawText: String, category: AnnouncementCategory = .general,
               interrupt: Bool = true, onFinish: (() -> Void)? = nil) {
        guard Self.isEnabled(category) else { onFinish?(); return }
        let segments = Self.plan(rawText, index: phraseIndex, sortedKeys: sortedKeys, maxLength: maxKeyLength)
        speakSegments(segments, category: category, interrupt: interrupt, onFinish: onFinish)
    }

    /// 直接播报指定神经语音段序列（小羊首次汇报用：开场 mp3 → 数值神经语音 → 情绪尾句）。
    func speakSegments(_ segments: [Segment], category: AnnouncementCategory = .general,
                       interrupt: Bool = true, onFinish: (() -> Void)? = nil) {
        guard Self.isEnabled(category) else { onFinish?(); return }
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
        activeTask?.cancel()
        activeTask = nil
        fallbackWork?.cancel()
        fallbackWork = nil
        currentOnFinish = nil
        player.stop()
        synthesizer.stopSpeaking(at: .immediate)
        busy = false
    }

    private func startEngine() {
        if !engineReady {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: outputFormat)
            engineReady = true
        }
        if !engine.isRunning { try? engine.start() }
    }

    // MARK: - 队列驱动（并发预取 + 连续 PCM 排程）

    private func pump() {
        guard !busy, !stopped, !queue.isEmpty else { return }
        let items = queue
        queue.removeAll()
        let gen = generation
        busy = true
        generationAtLastStart = gen
        let finish = items.last?.onFinish

        let task = Task { [weak self] in
            guard let self else { return }
            // 所有未缓存的在线段一次性预合成：缓存命中秒回，未命中只等一次网络往返
            let pending = items.compactMap { item -> String? in
                guard case .neuralOnline(let text) = item.segment,
                      NeuralVoiceOnlineSynthesizer.shared.cachedURL(for: text) == nil else { return nil }
                return text
            }
            if !pending.isEmpty {
                await NeuralVoiceOnlineSynthesizer.shared.prefetch(pending)
            }
            await MainActor.run {
                guard self.generation == gen, !self.stopped else { return }
                let units = self.resolve(items)
                self.playUnits(units, index: 0, gen: gen) { [weak self] in
                    guard let self else { return }
                    self.busy = false
                    finish?()
                    self.pump()
                }
            }
        }
        activeTask = task
    }

    private func resolve(_ items: [QueueItem]) -> [PlayUnit] {
        var units: [PlayUnit] = []
        for item in items {
            switch item.segment {
            case .raw(let name):
                if let url = Bundle.main.url(forResource: name, withExtension: "mp3") {
                    units.append(.url(url))
                }
            case .neuralOnline(let text):
                if let url = NeuralVoiceOnlineSynthesizer.shared.cachedURL(for: text) {
                    units.append(.url(url))
                } else {
                    // 彻底断网 / 在线合成失败：用本地同音色短语库拼装，绝不突然切成系统女声
                    for name in Self.localFallbackNames(text, index: phraseIndex,
                                                        sortedKeys: sortedKeys, maxLength: maxKeyLength) {
                        if let url = Bundle.main.url(forResource: name, withExtension: "mp3") {
                            units.append(.url(url))
                        }
                    }
                }
            case .speech(let text):
                units.append(.speech(text))
            }
        }
        return units
    }

    private func playUnits(_ units: [PlayUnit], index: Int, gen: Int, done: @escaping () -> Void) {
        guard generation == gen, !stopped else { return }
        if index >= units.count { done(); return }

        // 把从 index 起连续的所有已就绪音频一次性排进同一时间轴：无重启、无间隙、无逐字停顿
        var buffers: [AVAudioPCMBuffer] = []
        var next = index
        while next < units.count, case .url(let url) = units[next] {
            if let buf = pcmBuffer(for: url) { buffers.append(buf) }
            next += 1
        }
        if !buffers.isEmpty {
            playBuffers(buffers, gen: gen) { [weak self] in
                self?.playUnits(units, index: next, gen: gen, done: done)
            }
            return
        }
        if case .speech(let text) = units[index] {
            playSpeech(text, gen: gen) { [weak self] in
                guard let self else { return }
                self.fallbackWork?.cancel()
                self.fallbackWork = nil
                self.currentOnFinish = nil
                self.playUnits(units, index: index + 1, gen: gen, done: done)
            }
        } else {
            playUnits(units, index: index + 1, gen: gen, done: done)
        }
    }

    private func playBuffers(_ buffers: [AVAudioPCMBuffer], gen: Int, completion: @escaping () -> Void) {
        startEngine()
        player.stop()
        for (idx, buf) in buffers.enumerated() {
            let isLast = idx == buffers.count - 1
            player.scheduleBuffer(buf, at: nil, options: [], completionHandler: { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.generation == gen, !self.stopped else { return }
                    if isLast { completion() }
                }
            })
        }
        player.play()
    }

    private func playSpeech(_ text: String, gen: Int, completion: @escaping () -> Void) {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            ?? AVSpeechSynthesisVoice(language: "zh-Hans")
        u.rate = 0.54
        u.pitchMultiplier = 1.28
        u.volume = 1.0
        currentOnFinish = completion
        synthesizer.speak(u)
        fallbackWork?.cancel()
        let expected = max(1.2, Double(text.count) * 0.28) + 2.0
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == gen, self.busy, let cb = self.currentOnFinish else { return }
            self.currentOnFinish = nil
            self.synthesizer.stopSpeaking(at: .immediate)
            cb()
        }
        fallbackWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + expected, execute: work)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard self.generation == self.generationAtLastStart, self.busy,
                  let cb = self.currentOnFinish else { return }
            self.currentOnFinish = nil
            self.fallbackWork?.cancel()
            self.fallbackWork = nil
            cb()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        // stop()/interrupt 主动取消时 generation 已变化，忽略；其余由超时兜底推进
    }

    /// MP3 → 24kHz mono PCM，解码结果缓存复用（首次解码后重播零开销）
    private func pcmBuffer(for url: URL) -> AVAudioPCMBuffer? {
        let key = url.lastPathComponent as NSString
        if let cached = bufferCache.object(forKey: key) { return cached }
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        guard let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        do { try file.read(into: source) } catch { return nil }
        guard let buffer = Self.convert(source, to: outputFormat) else { return nil }
        bufferCache.setObject(buffer, forKey: key)
        return buffer
    }

    private static func convert(_ source: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if source.format.isEqual(format) { return source }
        guard let converter = AVAudioConverter(from: source.format, to: format) else { return nil }
        let ratio = format.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, outStatus in
            if fed { outStatus.pointee = .endOfStream; return nil }
            fed = true
            outStatus.pointee = .haveData
            return source
        }
        return (status == .haveData || status == .endOfStream) ? out : nil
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
        s = s.replacingOccurrences(of: " km/h", with: " 公里每小时")
        s = s.replacingOccurrences(of: " km", with: " 公里")
        s = s.replacingOccurrences(of: "KM", with: "公里")
        s = s.replacingOccurrences(of: " L)", with: " 升)")
        s = s.replacingOccurrences(of: " L，", with: " 升，")
        s = s.replacingOccurrences(of: "L ", with: "升 ")
        s = s.replacingOccurrences(of: "V，", with: "伏，")
        // 数字紧跟单位时改为中文读法，避免 Edge 把 "13.4V" 逐字符生硬拼读
        s = replaceUnitAfterDigit(s)
        s = s.replacingOccurrences(of: "·", with: "，")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "13.4V" → "13.4伏"、"7L" → "7升"、"245km" → "245公里"
    private static func replaceUnitAfterDigit(_ s: String) -> String {
        let chars = Array(s)
        var out: [String] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            out.append(String(c))
            if c.isNumber, i + 1 < chars.count {
                let next = chars[i + 1]
                let following: Character? = i + 2 < chars.count ? chars[i + 2] : nil
                if next == "V" || next == "v" {
                    out.append("伏"); i += 2; continue
                }
                if next == "L" || next == "l" {
                    out.append("升"); i += 2; continue
                }
                if (next == "k" || next == "K") && following == "m" {
                    out.append("公里"); i += 3; continue
                }
            }
            i += 1
        }
        return out.joined()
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

    /// 整段合并切分：仅完整长短语走本地 mp3；数字、字母、单位与短词合并为一次在线神经合成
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
            let t = readableForNeural(residual.trimmingCharacters(in: .whitespacesAndNewlines))
            residual = ""
            guard !t.isEmpty else { return }
            // 防止单次 SSML 过长，按 120 字切分（正常播报几乎不会触发）
            var rest = t
            while rest.count > 120 {
                let end = rest.index(rest.startIndex, offsetBy: 120)
                out.append(.neuralOnline(String(rest[..<end])))
                rest = String(rest[end...])
            }
            if !rest.isEmpty { out.append(.neuralOnline(rest)) }
        }

        while i < chars.count {
            var matched: (sub: String, name: String)? = nil
            let upper = min(maxLength, chars.count - i)
            if upper >= minRawPhraseLength {
                for len in stride(from: upper, through: minRawPhraseLength, by: -1) {
                    let sub = String(chars[i..<(i + len)])
                    guard let name = index[sub], !name.hasPrefix("num_") else { continue }
                    matched = (sub, name)
                    break
                }
            }
            if let m = matched {
                flushResidual()
                out.append(.raw(m.name))
                i += m.sub.count
                continue
            }
            // 数字 / 字母 / 短词不立刻切断，继续累积到同一个在线合成整段
            residual.append(chars[i])
            i += 1
        }
        flushResidual()
        return out
    }

    /// 字母与数字交界补空格，让 Edge 把车牌 / 型号 / 电压逐字符清楚读出
    private static func readableForNeural(_ s: String) -> String {
        let chars = Array(s)
        var out = ""
        for (idx, ch) in chars.enumerated() {
            if idx > 0 {
                let prev = chars[idx - 1]
                let boundary = (prev.isLetter && ch.isNumber)
                    || (prev.isNumber && ch.isLetter)
                    || (prev.isASCII && prev.isLetter && ch.isASCII && !ch.isLetter && !ch.isNumber
                        && ch != "." && ch != " ")
                if boundary { out.append(" ") }
            }
            out.append(ch)
        }
        return out
    }

    /// 离线兜底：从本地同音色短语库尽力拼装（连续 PCM 排程，不会逐字缓冲卡顿）
    private static func localFallbackNames(_ text: String, index: [String: String],
                                           sortedKeys: [String], maxLength: Int) -> [String] {
        let key = normalizedKey(speakable(text))
        let chars = Array(key)
        var out: [String] = []
        var i = 0
        while i < chars.count {
            var matched = false
            let upper = min(maxLength, chars.count - i)
            for len in stride(from: upper, through: 1, by: -1) {
                let sub = String(chars[i..<(i + len)])
                guard let name = index[sub] else { continue }
                if sub.allSatisfy({ $0.isNumber }) && name.hasPrefix("num_") && len > 3 { continue }
                out.append(name)
                i += len
                matched = true
                break
            }
            if !matched { i += 1 }
        }
        return out
    }
}

// MARK: - 小羊语音队列（全部复用同一神经语音引擎，不叠音）

enum MascotVoicePlayer {
    typealias Segment = VoiceAnnouncementCenter.Segment
    typealias Category = VoiceAnnouncementCenter.AnnouncementCategory

    static func enqueue(_ segments: [Segment], category: Category = .general) {
        VoiceAnnouncementCenter.shared.speakSegments(segments, category: category, interrupt: true)
    }

    static func stop() {
        VoiceAnnouncementCenter.shared.stop()
    }
}

// MARK: - 小羊播报与语音设置通知（由 DashboardView / ToastModifier / SettingsView 发出）

extension Notification.Name {
    static let mascotActionTip = Notification.Name("carremote.mascotActionTip")
    static let mascotOpeningReport = Notification.Name("carremote.mascotOpeningReport")
    static let mascotCancelReport = Notification.Name("carremote.mascotCancelReport")
    static let voiceSettingsDidChange = Notification.Name("carremote.voiceSettingsDidChange")
    static let springPreviewDidChange = Notification.Name("carremote.springPreviewDidChange")
    /// userInfo: ["isError": Bool, "text": String]
    static let mascotResultReaction = Notification.Name("carremote.mascotResultReaction")
}
