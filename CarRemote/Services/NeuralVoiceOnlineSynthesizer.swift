import Foundation
import JavaScriptCore
import CommonCrypto

// MARK: - 库外任意文字的在线同音色神经语音合成
/// 与预生成 350 条短语库、以及用户提供的 8 条小羊语音完全同源：
/// Edge TTS `Microsoft Server Speech Text to Speech Voice (zh-CN, XiaoxiaoNeural)`，
/// rate=+10%, pitch=+30Hz, 24kHz/48kbps/mono MP3。
/// 合成结果本地缓存，离线复用；仅彻底失败时调用方才降级系统 TTS。
final class NeuralVoiceOnlineSynthesizer {

    static let shared = NeuralVoiceOnlineSynthesizer()

    private let tokenConst = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private let gecVersion = "2-143.0.3650.75"
    private let agent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0"

    private var jsContext: JSContext?
    private var cachedGec: (token: String, expires: Date)?
    private let cacheDir: URL

    private init() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NeuralVoice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cacheDir = dir
        setupJS()
    }

    private func setupJS() {
        guard let url = Bundle.main.url(forResource: "EdgeGECToken", withExtension: "js"),
              let src = try? String(contentsOf: url, encoding: .utf8) else { return }
        let ctx = JSContext()
        ctx?.evaluateScript(src)
        jsContext = ctx
    }

    private func secMsGec() -> String? {
        if let c = cachedGec, Date() < c.expires { return c.token }
        guard let token = jsContext?.evaluateScript("generateSecMsGec()")?.toString(),
              !token.isEmpty else { return nil }
        cachedGec = (token, Date().addingTimeInterval(240)) // 5 分钟窗口，提前 1 分钟刷新
        return token
    }

    /// 已缓存则直接返回本地 URL；否则联网合成并缓存，失败返回 nil。
    func cachedURL(for text: String) -> URL? {
        let file = cacheDir.appendingPathComponent(key(for: text) + ".mp3")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// 预合成一组文本（去重、跳过已缓存），供播报队列一次性备齐后连续播放，
    /// 避免每个字母 / 数字各等一次网络往返。
    func prefetch(_ texts: [String]) async {
        var seen = Set<String>()
        for raw in texts {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, !seen.contains(t), cachedURL(for: t) == nil else { continue }
            seen.insert(t)
            _ = await synthesize(t)
        }
    }

    func synthesize(_ text: String, timeout: TimeInterval = 8) async -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hit = cachedURL(for: trimmed) { return hit }
        guard let gec = secMsGec() else { return nil }

        let requestId = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let connectId = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        var urlString = "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1"
        urlString += "?TrustedClientToken=\(tokenConst)&ConnectionId=\(connectId)"
        urlString += "&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=\(gecVersion)"
        guard let url = URL(string: urlString) else { return nil }

        var req = URLRequest(url: url)
        req.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        req.setValue(agent, forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")

        let ws = URLSession.shared.webSocketTask(with: req)
        ws.resume()

        let ts = Self.rfc2616(Date())
        let config = "X-Timestamp:\(ts)\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n"
            + "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{"
            + "\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"true\"},"
            + "\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n"
        let escaped = Self.xmlEscape(trimmed)
        let ssml = "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
            + "<voice name='Microsoft Server Speech Text to Speech Voice (zh-CN, XiaoxiaoNeural)'>"
            + "<prosody pitch='+30Hz' rate='+10%' volume='+0%'>\(escaped)</prosody></voice></speak>"
        let ssmlMsg = "X-RequestId:\(requestId)\r\nContent-Type:application/ssml+xml\r\n"
            + "X-Timestamp:\(ts)Z\r\nPath:ssml\r\n\r\n\(ssml)"

        ws.send(.string(config)) { _ in }
        ws.send(.string(ssmlMsg)) { _ in }

        var audio = Data()
        var finished = false
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline && !finished {
            let received: URLSessionWebSocketTask.Message
            do {
                received = try await withThrowingTaskGroup(of: URLSessionWebSocketTask.Message.self) { group in
                    group.addTask { try await ws.receive() }
                    group.addTask {
                        try await Task.sleep(nanoseconds: UInt64(max(0.1, deadline.timeIntervalSinceNow) * 1_000_000_000))
                        throw NSError(domain: "NeuralVoice", code: -1, userInfo: nil)
                    }
                    let result = try await group.next()!
                    group.cancelAll()
                    return result
                }
            } catch {
                break
            }
            switch received {
            case .data(let data):
                // Edge 二进制帧前 2 字节为头长度，余下为 MP3 分片
                if data.count > 2 {
                    audio.append(data.dropFirst(2))
                }
            case .string(let text):
                if text.contains("Path:turn.end") { finished = true }
            @unknown default:
                break
            }
        }
        ws.cancel(with: .normalClosure, reason: nil)

        guard finished, audio.count > 1000 else { return nil }
        let file = cacheDir.appendingPathComponent(key(for: trimmed) + ".mp3")
        try? audio.write(to: file, options: .atomic)
        return file
    }

    private func key(for text: String) -> String {
        let data = Data(text.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_SHA256(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func rfc2616(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = cal.dateComponents([.weekday, .month, .day, .year, .hour, .minute, .second], from: date)
        let wk = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][(c.weekday ?? 1) - 1]
        let mo = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(c.month ?? 1) - 1]
        return String(format: "%@, %02d %@ %04d %02d:%02d:%02d GMT",
                      wk, c.day ?? 1, mo, c.year ?? 2026, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
