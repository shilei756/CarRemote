import Foundation
import UIKit
#if canImport(Darwin)
import Darwin
#endif

// =============================================================
// 近程通信 · 行车记录仪文件导出
//
// ★ 2026-12-02 真机抓包确认的真实协议（不再靠猜）：
//   手机连车机热点 CHANGAN 后：
//   · 网关：192.168.43.1:7788   （真实端口 7788，之前猜的 80/8080/8000 全错）
//   · 列表：POST http://192.168.43.1:7788/getFileList
//           Content-Type: application/json
//           Body: {"fileType":1,"pageSize":10,"pageIndex":3}
//           Resp: {"message":"Success","data":[...],"statue":0}
//           注意：字段名是拼写错误的 "statue"（非 status），照服务端原样解析。
//   · 缩略图：GET /thumbnail/... → JPEG
//   服务端：AndServer/2.1.9（车机上的 Java HTTP 服务）。
//
// 说明：抓包时 data 为空数组（那一页无文件），文件对象的具体字段名尚未抓到。
// 本实现用宽容解析覆盖常见命名，并把首条原始对象打进诊断日志；
// 真机若列表能出但字段对不上，把日志发回即可按真实字段一次校正。
// =============================================================

/// 记录仪里的一个媒体文件
public struct DVRFile: Identifiable, Codable, Equatable {
    public var id: String
    public var name: String
    public var size: Int64
    public var type: String        // video / image / mp4 / jpg ...
    public var path: String
    public var time: String?

    /// 可接受任意字段名的动态 key（服务端真实字段未确定，不能只认固定几个 case）
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }

    /// 兼容服务端返回的多种字段命名（真机字段未确定，尽量多覆盖）
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func pick(_ keys: [String], as fallback: String = "") -> String {
            for k in keys {
                guard let key = AnyKey(stringValue: k) else { continue }
                if let v = try? c.decode(String.self, forKey: key), !v.isEmpty { return v }
                if let v = try? c.decode(Int.self, forKey: key) { return String(v) }
                if let v = try? c.decode(Double.self, forKey: key) { return String(v) }
                if let v = try? c.decode(Bool.self, forKey: key) { return v ? "1" : "0" }
            }
            return fallback
        }
        id   = pick(["id", "fileId", "file_id", "fileID", "uuid", "md5"])
        if id.isEmpty { id = UUID().uuidString }
        name = pick(["name", "fileName", "file_name", "title", "videoName", "dvrName", "fileName"], as: "未命名")
        type = pick(["type", "fileType", "file_type", "suffix", "ext", "extension", "format"], as: "video")
        path = pick(["path", "filePath", "file_path", "url", "fileUrl", "uri", "videoUrl", "downloadUrl", "thumbnail"])
        time = pick(["time", "createTime", "create_time", "recordTime", "date", "startTime", "timestamp"], as: "")
        if time?.isEmpty == true { time = nil }
        let sizeInt = pick(["size", "fileSize", "file_size", "length"]).flatMap({ Int64($0) })
        size = sizeInt ?? 0
    }

    public init(id: String = UUID().uuidString, name: String, size: Int64 = 0,
                type: String = "video", path: String = "", time: String? = nil) {
        self.id = id; self.name = name; self.size = size
        self.type = type; self.path = path; self.time = time
    }

    public var isVideo: Bool {
        let t = (type + " " + (name as NSString).pathExtension).lowercased()
        return t.contains("video") || t.contains("mp4") || t.contains("mov") || t.contains("avi") || t.contains("mkv")
            || (!t.contains("image") && !t.contains("jpg") && !t.contains("png"))
    }
}

/// 近程通信服务（单车单例，全部在主线程回调）
public final class NearbyCommunicationService: ObservableObject {

    public static let shared = NearbyCommunicationService()

    /// 车机 DVR 网关地址（可配置，默认抓包实测的 192.168.43.1:7788）
    @Published public var gateway: String {
        didSet { UserDefaults.standard.set(gateway, forKey: Self.gatewayKey) }
    }
    /// 每页文件数（抓包实测服务端用 10）
    @Published public var pageSize: Int {
        didSet { UserDefaults.standard.set(pageSize, forKey: Self.pageSizeKey) }
    }

    @Published public private(set) var isConnecting = false
    @Published public private(set) var isDownloading = false
    @Published public private(set) var logs: [String] = []
    @Published public private(set) var lastError: String?

    private static let gatewayKey = "nearby.dvr.gateway"
    private static let pageSizeKey = "nearby.dvr.pagesize"
    private static let defaultGateway = "192.168.43.1:7788"
    private static let dvrPort = 7788

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.gatewayKey)
        self.gateway = Self.cleanBase(saved) ?? Self.defaultGateway
        // 老用户存的是不带端口的旧地址时，请求层会自动补 :7788（见 baseURL）
        self.pageSize = UserDefaults.standard.object(forKey: Self.pageSizeKey) as? Int ?? 10
    }

    /// 剥离协议头 / 路径，保留 host[:port]。
    private static func cleanBase(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    /// 纯 host（去掉端口），用于网关去重与常见段扫描。
    private static func hostOnly(_ raw: String?) -> String? {
        guard var s = cleanBase(raw) else { return nil }
        if let colon = s.lastIndex(of: ":"), Int(s[s.index(after: colon)...]) != nil {
            s = String(s[..<colon])
        }
        return s.isEmpty ? nil : s
    }

    /// 常见车机热点网关段（真机抓包为 192.168.43.1）。
    private static let commonGateways = [
        "192.168.43.1", "192.168.1.1", "192.168.0.1",
        "192.168.137.1", "192.168.49.1", "10.0.0.1"
    ]

    private func log(_ s: String) {
        DispatchQueue.main.async {
            self.logs.append(s)
            if self.logs.count > 200 { self.logs.removeFirst(self.logs.count - 200) }
        }
    }

    public func clearLogs() { logs.removeAll(); lastError = nil }

    /// 组装 base URL；未显式带端口时补真实端口 7788。
    private func baseURL() -> URL? {
        var s = gateway.trimmingCharacters(in: .whitespaces)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "http://" + s }
        guard var comps = URLComponents(string: s) else { return nil }
        if comps.port == nil { comps.port = Self.dvrPort }
        return comps.url
    }

    /// 探测网关是否可达：并行尝试候选，命中后自动切换地址。
    @discardableResult
    public func probe() async -> Bool {
        await MainActor.run { self.isConnecting = true; self.lastError = nil }
        let candidates = Self.buildCandidates(from: gateway)
        let localIP = Self.localIPAddress() ?? "未获取"
        log("本机局域网 IP：\(localIP)")
        log("开始扫描 \(candidates.count) 个候选地址（真实端口 7788 优先）...")

        struct Hit { let base: String; let code: Int; let bytes: Int }
        let hit: Hit? = await withTaskGroup(of: Hit?.self) { group in
            for base in candidates {
                group.addTask {
                    guard let url = URL(string: base) else { return nil }
                    var req = URLRequest(url: url)
                    req.httpMethod = "GET"
                    req.timeoutInterval = 2
                    do {
                        let (data, resp) = try await URLSession.shared.data(for: req)
                        return Hit(base: base, code: (resp as? HTTPURLResponse)?.statusCode ?? -1, bytes: data.count)
                    } catch {
                        self.logProbeError(base, error)
                        return nil
                    }
                }
            }
            var first: Hit?
            for await r in group { if first == nil, let r = r { first = r } }
            group.cancelAll()
            return first
        }

        if let h = hit {
            log("✓ 网关可达 \(h.base) → HTTP \(h.code), \(h.bytes) B")
            let normalized = Self.cleanBase(h.base) ?? h.base
            if normalized != gateway {
                await MainActor.run { self.gateway = normalized }
                log("已自动切换网关为 \(normalized)")
            }
            await MainActor.run { self.isConnecting = false; self.lastError = nil }
            return true
        }

        await MainActor.run {
            self.isConnecting = false
            self.lastError = "连不上车机网关。请确认：①手机已连车机 CHANGAN 热点；②系统「设置 → 长安控车 → 本地网络」已开启"
        }
        log("✗ 所有候选网关均不可达")
        return false
    }

    /// 由网关地址生成候选（真实端口 7788 优先，其余端口兜底）。
    private static func buildCandidates(from raw: String) -> [String] {
        var hosts: [String] = []
        if let h = hostOnly(raw) { hosts.append(h) }
        for g in commonGateways where !hosts.contains(g) { hosts.append(g) }

        var out: [String] = []
        for host in hosts {
            // 用户若显式带端口，优先放第一个
            if let cb = cleanBase(raw), let hOnly = hostOnly(raw),
               cb.hasPrefix("\(hOnly):"), let c = URLComponents(string: "http://\(cb)"), let p = c.port {
                let s = "http://\(host):\(p)/"
                if !out.contains(s) { out.append(s) }
            }
            // ★ 真实端口 7788 必须优先
            let real = "http://\(host):\(Self.dvrPort)/"
            if !out.contains(real) { out.append(real) }
            // 其余端口兜底（兼容其他车型）
            for p in [80, 8080, 8000, 9000, 8081, 5000, 8888, 8088] {
                let s = "http://\(host):\(p)/"
                if !out.contains(s) { out.append(s) }
            }
        }
        return out
    }

    /// 获取本机在 WiFi 上的 IPv4 地址
    private static func localIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            let addr = p.pointee.ifa_addr.pointee
            if (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING), Int32(addr.sa_family) == AF_INET {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                if getnameinfo(p.pointee.ifa_addr, addrLen,
                               &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: p.pointee.ifa_name)
                    if name.hasPrefix("en") && ip != "127.0.0.1" { return ip }
                }
            }
            ptr = p.pointee.ifa_next
        }
        return nil
    }

    private func logProbeError(_ base: String, _ error: Error) {
        let ns = error as NSError
        var hint = ""
        switch ns.code {
        case -1022: hint = "（ATS 拦截明文 HTTP）"
        case -1004: hint = "（主机不可达：本地网络权限未开或服务未监听该端口）"
        case -1001: hint = "（超时）"
        case -1003: hint = "（找不到主机：网关地址可能不对）"
        default: break
        }
        log("✗ \(base) [\(ns.code)/\(ns.domain)] \(ns.localizedDescription)\(hint)")
    }

    /// 拉取文件列表（真实接口 POST /getFileList，逐页合并）
    public func fetchFiles(pages: Int = 50) async -> [DVRFile] {
        log("拉取记录仪文件列表：POST /getFileList (fileType=1, pageSize=\(pageSize))")
        var all: [DVRFile] = []
        var emptyStreak = 0
        for pageIndex in 0..<pages {
            let body: [String: Any] = [
                "fileType": 1,
                "pageSize": pageSize,
                "pageIndex": pageIndex
            ]
            guard let data = await requestData(path: "/getFileList", method: "POST", body: body) else {
                log("第 \(pageIndex) 页请求失败，停止")
                break
            }
            if pageIndex == 0 {
                let raw = String(data: data, encoding: .utf8) ?? "<非 UTF-8 响应>"
                log("getFileList 原始响应(前400字符): \(String(raw.prefix(400)))")
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data),
                  let dict = obj as? [String: Any] else {
                log("第 \(pageIndex) 页响应不是 JSON 对象，停止")
                break
            }
            let msg = (dict["message"] as? String) ?? ""
            let statue: Int
            if let n = dict["statue"] as? NSNumber { statue = n.intValue }
            else if let i = dict["statue"] as? Int { statue = i }
            else { statue = -1 }
            guard msg.lowercased() == "success" || statue == 0 else {
                log("第 \(pageIndex) 页返回失败: message=\(msg), statue=\(statue)")
                break
            }
            let files = Self.parseFileList(dict["data"])
            if pageIndex == 0, let arr = dict["data"] as? [[String: Any]], let first = arr.first {
                log("首条文件对象字段: \(first.keys.sorted().joined(separator: ","))")
                log("首条文件对象原始: \(first)")
            }
            log("第 \(pageIndex) 页：\(files.count) 个文件")
            if files.isEmpty {
                emptyStreak += 1
                // 容忍个别空页；连续 2 页为空才认为翻到末尾
                if emptyStreak >= 2 { break } else { continue }
            }
            emptyStreak = 0
            all.append(contentsOf: files)
            if files.count < pageSize { break }
        }
        log("合计 \(all.count) 个文件")
        return all
    }

    /// 从服务端 data 字段宽容解析文件数组
    private static func parseFileList(_ any: Any?) -> [DVRFile] {
        guard let any else { return [] }
        var arr: [[String: Any]]? = nil
        if let d = any as? [String: Any] {
            for k in ["data", "files", "fileList", "list", "result", "items", "records"] {
                if let a = d[k] as? [[String: Any]] { arr = a; break }
                if let inner = d[k] as? [String: Any] {
                    for kk in ["files", "fileList", "list", "items", "records"] {
                        if let a = inner[kk] as? [[String: Any]] { arr = a; break }
                    }
                }
                if arr != nil { break }
            }
        } else if let a = any as? [[String: Any]] { arr = a }
        guard let arr else { return [] }
        return arr.compactMap { dict in
            let j = try? JSONSerialization.data(withJSONObject: dict)
            let f = j.flatMap { try? JSONDecoder().decode(DVRFile.self, from: $0) }
            return f ?? DVRFile(name: dict["name"] as? String ?? "未命名")
        }
    }

    /// 下载单个文件到临时目录，返回本地 URL。
    /// 注：抓包只确认了缩略图 GET /thumbnail/...；视频下载路径待真机确认，
    ///     这里多候选尝试并把结果写进日志，便于按真实路径一次校正。
    public func download(_ file: DVRFile) async -> URL? {
        await MainActor.run { self.isDownloading = true }
        defer { Task { await MainActor.run { self.isDownloading = false } } }
        log("下载 \(file.name) ...")
        let encName = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.name
        let encPath = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
        let candidates: [(String, String, [String: Any]?)] = [
            ("GET",  "/download/\(encName)", nil),
            ("GET",  "/video/\(encName)", nil),
            ("GET",  encPath.hasPrefix("/") ? encPath : "/\(encPath)", nil),
            ("POST", "/download", ["fileName": file.name, "path": file.path]),
            ("POST", "/getFile", ["fileId": file.id, "fileName": file.name])
        ]
        var data: Data?
        for (method, path, body) in candidates {
            guard let d = await requestData(path: path, method: method, body: body), d.count > 1024 else { continue }
            data = d
            log("✓ 下载命中 \(method) \(path)")
            break
        }
        guard let data else {
            log("✗ 下载失败 \(file.name)（下载路径待按真机抓包校正）")
            return nil
        }
        let ext = (file.name as NSString).pathExtension.isEmpty ? (file.isVideo ? "mp4" : "jpg") : (file.name as NSString).pathExtension
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dvr_\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: url)
            log("✓ 已下载 \(file.name) (\(data.count/1024) KB)")
            return url
        } catch {
            log("✗ 写入失败 \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - 底层请求

    private func request(path: String, method: String, body: [String: Any]?) async -> Data? {
        guard let base = baseURL(),
              let url = URL(string: path, relativeTo: base)?.absoluteURL else {
            log("地址无效: \(gateway)")
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("TestApp/3.2.0", forHTTPHeaderField: "User-Agent")
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            log("\(method) \(url.absoluteString) → HTTP \(code), \(data.count) B")
            return data
        } catch {
            let ns = error as NSError
            log("✗ 请求失败 [\(ns.code)/\(ns.domain)] \(ns.localizedDescription)")
            return nil
        }
    }

    private func requestJSON(path: String, method: String, body: [String: Any]?) async -> Any? {
        guard let data = await request(path: path, method: method, body: body) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func requestData(path: String, method: String, body: [String: Any]?) async -> Data? {
        await request(path: path, method: method, body: body)
    }
}
