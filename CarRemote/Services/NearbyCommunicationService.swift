import Foundation
import UIKit
#if canImport(Darwin)
import Darwin
#endif

// =============================================================
// 近程通信 · 行车记录仪文件导出
//
// ★ 2026-12-02 完整真机抓包确认的真实协议（不再靠猜，已逐字段核对）：
//   手机连车机热点 CHANGAN 后，网关 192.168.43.1:7788（AndServer/2.1.9）
//
//   1) 列表：POST http://192.168.43.1:7788/getFileList
//        Content-Type: application/json
//        Body: {"fileType":1,"pageIndex":0,"pageSize":10}
//          · fileType: 0=照片(PHO*.jpg) 1=正常视频(NOR*.ts) 2=事件视频(EVT/LENG*.ts) 3=空
//          · pageIndex: 从 0 开始，翻到 data 为空结束
//        Resp:
//        {
//          "statue": 0, "message": "Success",
//          "data": [                       ← 按日期分组的数组
//            { "data": "2026-08-22",
//              "file": [                   ← 真正的文件对象在每组 file 里
//                { "id": "/mnt/media_rw/udisk_dvr/EVT/xxx.ts",
//                  "fileName": "xxx.ts",
//                  "fileSize": 17470652,
//                  "thumbnailPath": "http://192.168.43.1:7788/thumbnail/xxx.jpg",
//                  "filePath": "http://192.168.43.1:7788/EVT/xxx.ts",  ← 完整下载 URL
//                  "fileType": 2,
//                  "createTime": 1787368852000,   ← 毫秒时间戳
//                  "showNewCreateTime": 1 }
//              ] } ] }
//        注意字段名是拼写错误的 "statue"（非 status），照服务端原样。
//   2) 缩略图：GET thumbnailPath（完整 URL）→ JPEG
//   3) 下载：  GET filePath（完整 URL）→ 视频 .ts / 照片 .jpg
// =============================================================

/// 智慧云控风格的记录仪分类
public enum DVRCategory: String, CaseIterable, Identifiable {
    case loop      = "循环"       // NOR_ 正常循环录像
    case emergency = "紧急"       // EVT_ 事件/碰撞录像
    case adas      = "辅助驾驶"   // LENG_ 长时/辅助驾驶录像
    case photo     = "图片"       // PHO_ 照片
    case local     = "本地"       // 已下载到手机的文件

    public var id: String { rawValue }
    /// 该分类对应的服务端 fileType（本地分类无服务端类型）
    public var fileType: Int? {
        switch self {
        case .loop: return 1
        case .emergency, .adas: return 2
        case .photo: return 0
        case .local: return nil
        }
    }
    public var icon: String {
        switch self {
        case .loop: return "arrow.triangle.2.circlepath"
        case .emergency: return "exclamationmark.triangle.fill"
        case .adas: return "steeringwheel"
        case .photo: return "photo.fill"
        case .local: return "folder.fill"
        }
    }
}

/// 记录仪里的一个媒体文件
public struct DVRFile: Identifiable, Codable, Equatable {
    public var id: String
    public var name: String
    public var size: Int64
    public var type: String
    public var path: String        // filePath：完整下载 URL
    public var thumbPath: String   // thumbnailPath：完整缩略图 URL
    public var time: String?
    public var fileTypeValue: Int  // 0=照片 1=正常视频 2=事件视频

    /// 可接受任意字段名的动态 key
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func pick(_ keys: [String], as fallback: String = "") -> String {
            for k in keys {
                guard let key = AnyKey(stringValue: k) else { continue }
                if let v = try? c.decode(String.self, forKey: key), !v.isEmpty { return v }
                if let v = try? c.decode(Int.self, forKey: key) { return String(v) }
                if let v = try? c.decode(Int64.self, forKey: key) { return String(v) }
                if let v = try? c.decode(Double.self, forKey: key) { return String(v) }
                if let v = try? c.decode(Bool.self, forKey: key) { return v ? "1" : "0" }
            }
            return fallback
        }
        id   = pick(["id", "fileId", "file_id", "fileID", "uuid", "md5"])
        if id.isEmpty { id = UUID().uuidString }
        name = pick(["fileName", "name", "file_name", "title"], as: "未命名")
        path = pick(["filePath", "file_path", "fileUrl", "url", "path"])
        thumbPath = pick(["thumbnailPath", "thumbnail_path", "thumbnailUrl", "thumbnail", "thumb"])
        let ft = Int(pick(["fileType", "file_type"])) ?? 1
        fileTypeValue = ft
        type = (ft == 0) ? "照片" : (ft == 2 ? "事件视频" : "视频")
        let sizeStr = pick(["fileSize", "size", "file_size", "length"])
        size = Int64(sizeStr) ?? 0
        // createTime 毫秒时间戳 → yyyy-MM-dd HH:mm；若已是字符串日期则直接用
        let timeRaw = pick(["createTime", "create_time", "time"])
        if let ms = Int64(timeRaw), ms > 0 {
            let d = Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd HH:mm"
            time = fmt.string(from: d)
        } else {
            time = timeRaw.isEmpty ? nil : timeRaw
        }
    }

    public init(id: String = UUID().uuidString, name: String, size: Int64 = 0,
                type: String = "视频", path: String = "", thumbPath: String = "",
                time: String? = nil, fileTypeValue: Int = 1) {
        self.id = id; self.name = name; self.size = size
        self.type = type; self.path = path; self.thumbPath = thumbPath
        self.time = time; self.fileTypeValue = fileTypeValue
    }

    public var isVideo: Bool { fileTypeValue != 0 }

    /// 按文件名前缀归入智慧云控的显示分类
    public var category: DVRCategory {
        let u = name.uppercased()
        if u.hasPrefix("PHO") { return .photo }
        if u.hasPrefix("EVT") { return .emergency }
        if u.hasPrefix("LENG") { return .adas }
        return .loop   // NOR 及未知，默认循环
    }
}

/// 近程通信服务（单车单例，全部在主线程回调）
public final class NearbyCommunicationService: ObservableObject {

    public static let shared = NearbyCommunicationService()

    @Published public var gateway: String {
        didSet { UserDefaults.standard.set(gateway, forKey: Self.gatewayKey) }
    }
    @Published public var pageSize: Int {
        didSet { UserDefaults.standard.set(pageSize, forKey: Self.pageSizeKey) }
    }

    @Published public private(set) var isConnecting = false
    @Published public private(set) var isDownloading = false
    /// 当前下载进度 0~1（流式下载实时回调）
    @Published public private(set) var downloadProgress: Double = 0
    @Published public private(set) var downloadFileName: String = ""
    @Published public private(set) var logs: [String] = []
    @Published public private(set) var lastError: String?

    private static let gatewayKey = "nearby.dvr.gateway"
    private static let pageSizeKey = "nearby.dvr.pagesize"
    private static let localFilesKey = "nearby.dvr.localfiles"
    private static let defaultGateway = "192.168.43.1:7788"
    private static let dvrPort = 7788

    /// 已下载到本地的文件（供「本地」分类展示）
    @Published public private(set) var localFiles: [DVRFile] = []

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.gatewayKey)
        self.gateway = Self.cleanBase(saved) ?? Self.defaultGateway
        self.pageSize = UserDefaults.standard.object(forKey: Self.pageSizeKey) as? Int ?? 10
        self.localFiles = Self.loadLocalFiles()
    }

    /// 读取本地已下载记录
    private static func loadLocalFiles() -> [DVRFile] {
        guard let data = UserDefaults.standard.data(forKey: localFilesKey),
              let arr = try? JSONDecoder().decode([DVRFile].self, from: data) else { return [] }
        return arr
    }
    private func persistLocalFiles() {
        if let data = try? JSONEncoder().encode(localFiles) {
            UserDefaults.standard.set(data, forKey: Self.localFilesKey)
        }
    }
    public func removeLocalFile(_ file: DVRFile) {
        localFiles.removeAll { $0.id == file.id }
        persistLocalFiles()
    }

    private static func cleanBase(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    private static func hostOnly(_ raw: String?) -> String? {
        guard var s = cleanBase(raw) else { return nil }
        if let colon = s.lastIndex(of: ":"), Int(s[s.index(after: colon)...]) != nil {
            s = String(s[..<colon])
        }
        return s.isEmpty ? nil : s
    }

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

    private func baseURL() -> URL? {
        var s = gateway.trimmingCharacters(in: .whitespaces)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "http://" + s }
        guard var comps = URLComponents(string: s) else { return nil }
        if comps.port == nil { comps.port = Self.dvrPort }
        return comps.url
    }

    /// 探测网关是否可达（串行、只探真实网关，不再并发扫端口风暴——否则会压垮车机热点导致掉线）
    @discardableResult
    public func probe() async -> Bool {
        await MainActor.run { self.isConnecting = true; self.lastError = nil }
        struct Hit { let base: String; let code: Int }
        // 只探 1 个真实网关地址，串行发 1 个请求（智慧云控的做法）
        let candidates = Self.buildCandidates(from: gateway)
        log("探测网关：\(candidates.first ?? gateway)（单连接，不扫端口）")
        var hit: Hit?
        for base in candidates {
            guard let url = URL(string: base) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 3
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                hit = Hit(base: base, code: (resp as? HTTPURLResponse)?.statusCode ?? -1)
                break
            } catch {
                self.logProbeError(base, error)
            }
        }

        if let h = hit {
            log("✓ 网关可达 \(h.base) → HTTP \(h.code)")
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
        log("✗ 网关不可达")
        return false
    }

    /// 只返回真实网关地址：默认 192.168.43.1:7788，最多附一个历史可用地址，绝不扫端口
    private static func buildCandidates(from raw: String) -> [String] {
        var out: [String] = []
        if let h = hostOnly(raw) {
            let real = "http://\(h):\(dvrPort)/"
            if !out.contains(real) { out.append(real) }
        }
        return out
    }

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

    /// 拉取文件列表（真实接口 POST /getFileList，按 fileType 翻页合并）
    public func fetchFiles(fileType: Int = 1, pages: Int = 30) async -> [DVRFile] {
        let typeName = fileType == 0 ? "照片" : (fileType == 2 ? "事件视频" : "正常视频")
        log("拉取记录仪\(typeName)列表：POST /getFileList (fileType=\(fileType))")
        var all: [DVRFile] = []
        var emptyStreak = 0
        for pageIndex in 0..<pages {
            let body: [String: Any] = [
                "fileType": fileType,
                "pageIndex": pageIndex,
                "pageSize": pageSize
            ]
            guard let data = await requestData(path: "/getFileList", method: "POST", body: body) else {
                log("第 \(pageIndex) 页请求失败，停止")
                break
            }
            if pageIndex == 0 {
                let raw = String(data: data, encoding: .utf8) ?? "<非 UTF-8 响应>"
                log("getFileList 原始响应(前300字符): \(String(raw.prefix(300)))")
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
            log("第 \(pageIndex) 页：\(files.count) 个文件")
            if files.isEmpty {
                emptyStreak += 1
                if emptyStreak >= 2 { break } else { continue }
            }
            emptyStreak = 0
            all.append(contentsOf: files)
            if files.count < pageSize { break }
        }
        log("合计 \(all.count) 个\(typeName)")
        return all
    }

    /// 按智慧云控分类拉取：循环/紧急/辅助驾驶/图片走服务端，本地读已下载记录
    public func fetchFiles(category: DVRCategory) async -> [DVRFile] {
        if category == .local { return localFiles }
        guard let ft = category.fileType else { return [] }
        let all = await fetchFiles(fileType: ft)
        // 紧急(EVT)与辅助驾驶(LENG)共用 fileType=2，需按文件名前缀再过滤
        if category == .emergency {
            return all.filter { $0.category == .emergency }
        }
        if category == .adas {
            return all.filter { $0.category == .adas }
        }
        return all
    }

    /// 解析按日期分组的 data：[{data:"日期", file:[文件...]}] → 扁平文件数组
    private static func parseFileList(_ any: Any?) -> [DVRFile] {
        guard let any else { return [] }
        var out: [DVRFile] = []
        // 真实结构：data 是分组数组，每组含 "file" 数组
        if let groups = any as? [[String: Any]] {
            for g in groups {
                if let files = g["file"] as? [[String: Any]] {
                    for f in files { if let file = Self.fileFrom(f) { out.append(file) } }
                }
            }
        }
        // 兜底：data 直接是文件数组 / 包了一层对象
        if out.isEmpty {
            if let d = any as? [String: Any] {
                for k in ["data", "files", "fileList", "list", "result", "items", "records"] {
                    if let a = d[k] as? [[String: Any]] {
                        out = a.compactMap { Self.fileFrom($0) }
                        if !out.isEmpty { break }
                    }
                }
            } else if let a = any as? [[String: Any]] {
                out = a.compactMap { Self.fileFrom($0) }
            }
        }
        return out
    }

    private static func fileFrom(_ dict: [String: Any]) -> DVRFile? {
        guard let j = try? JSONSerialization.data(withJSONObject: dict),
              let f = try? JSONDecoder().decode(DVRFile.self, from: j) else {
            return DVRFile(name: dict["fileName"] as? String ?? "未命名")
        }
        return f
    }

    /// 视频在线播放地址（不下载，直接交给 AVPlayer 播服务端视频流）
    public func streamURL(for file: DVRFile) -> URL? {
        let urlStr = file.path
        guard !urlStr.isEmpty else { return nil }
        return urlStr.hasPrefix("http") ? URL(string: urlStr) : URL(string: urlStr, relativeTo: baseURL())?.absoluteURL
    }

    /// 为裸 .ts 生成 HLS 播放列表：iOS 的 AVPlayer 不直接支持裸 MPEG-TS（黑屏），
    /// 但支持 HLS。用本地 m3u8 指向车机 TS 地址，走 HLS 解码即可在线播放，不用等下载。
    public func hlsPlaylistURL(for file: DVRFile) -> URL? {
        guard file.isVideo, let stream = streamURL(for: file) else { return nil }
        let playlist = """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:60
        #EXT-X-MEDIA-SEQUENCE:0
        #EXTINF:60.0,
        \(stream.absoluteString)
        #EXT-X-ENDLIST
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dvr_play_\(UUID().uuidString).m3u8")
        do {
            try playlist.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            log("✗ 生成播放列表失败: \(error.localizedDescription)")
            return nil
        }
    }

    /// 下载目录：App 文档目录/DVR，可在「文件」App → 我的 iPhone → CarRemote 中看到
    public static func downloadDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("DVR", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 下载单个文件：流式下载 + 实时进度 + 存到「文件」App 可见目录
    public func download(_ file: DVRFile) async -> URL? {
        await MainActor.run {
            self.isDownloading = true
            self.downloadProgress = 0
            self.downloadFileName = file.name
        }
        defer { Task { await MainActor.run { self.isDownloading = false } } }
        log("下载 \(file.name) ...")
        let urlStr = file.path
        guard !urlStr.isEmpty,
              let full = urlStr.hasPrefix("http") ? URL(string: urlStr) : URL(string: urlStr, relativeTo: baseURL()) else {
            log("✗ 下载失败 \(file.name)：无有效 filePath")
            await MainActor.run { self.lastError = "下载失败：无有效文件地址" }
            return nil
        }
        // bytes(from:) 直接收 URL；用带超时的 session 配置（.ts 可达 200MB）
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 300
        cfg.timeoutIntervalForResource = 900
        let session = URLSession(configuration: cfg)

        let ext = (file.name as NSString).pathExtension.isEmpty ? (file.isVideo ? "ts" : "jpg") : (file.name as NSString).pathExtension
        let targetURL = Self.downloadDirectory().appendingPathComponent(file.name.hasSuffix(ext) ? file.name : "\(file.name).\(ext)")

        // 断点续传：已有完整文件则直接返回
        if let attrs = try? FileManager.default.attributesOfItem(atPath: targetURL.path),
           let existing = attrs[.size] as? NSNumber, existing.int64Value > 0, file.size > 0,
           existing.int64Value == file.size {
            log("✓ 本地已存在完整文件，跳过下载：\(file.name)")
            await MainActor.run { self.downloadProgress = 1 }
            self.recordLocal(file, url: targetURL)
            return targetURL
        }

        do {
            // iOS 15+ 流式字节下载，实时回调进度，不把 200MB 一次性塞进内存
            let (bytes, response) = try await session.bytes(from: full.absoluteURL)
            let expected = (response as? HTTPURLResponse)?.expectedContentLength ?? -1
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                log("✗ 下载失败 \(file.name)：HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
                return nil
            }
            try? FileManager.default.removeItem(at: targetURL)
            FileManager.default.createFile(atPath: targetURL.path, contents: nil)
            guard let handle = try? FileHandle(forWritingTo: targetURL) else {
                log("✗ 下载失败 \(file.name)：无法创建文件")
                return nil
            }
            defer { try? handle.close() }

            var received: Int64 = 0
            var lastReport = Date.distantPast
            var buffer = Data()
            buffer.reserveCapacity(64 * 1024)
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= 64 * 1024 {
                    try handle.write(contentsOf: buffer)
                    received += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    let now = Date()
                    if now.timeIntervalSince(lastReport) > 0.1 {
                        lastReport = now
                        let p = expected > 0 ? Double(received) / Double(expected) : 0
                        await MainActor.run { self.downloadProgress = p }
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
            }
            log("✓ 已下载 \(file.name) (\(received/1024/1024) MB) → \(targetURL.path)")
            await MainActor.run { self.downloadProgress = 1 }
            self.recordLocal(file, url: targetURL)
            return targetURL
        } catch {
            let ns = error as NSError
            log("✗ 下载失败 \(file.name) [\(ns.code)/\(ns.domain)] \(ns.localizedDescription)")
            await MainActor.run { self.lastError = "下载失败：\(ns.localizedDescription)" }
            return nil
        }
    }

    private func recordLocal(_ file: DVRFile, url: URL) {
        var local = file
        local.path = url.absoluteString   // 让「本地」分类点开能播放/预览本地文件
        if !localFiles.contains(where: { $0.id == file.id }) {
            localFiles.insert(local, at: 0)
            persistLocalFiles()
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
        req.timeoutInterval = 15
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

    private func requestData(path: String, method: String, body: [String: Any]?) async -> Data? {
        await request(path: path, method: method, body: body)
    }
}
