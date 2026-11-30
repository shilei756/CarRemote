import Foundation
import UIKit

// =============================================================
// 近程通信 · 行车记录仪文件导出（1.14.0）
//
// 原理（对齐智慧云控「近程通信」#communication 与专利 CN113689592A）：
//   1) 手机连上车辆热点的 WiFi（车机 HU 建立的局域热点）
//   2) 手机与车机网关建立 HTTP 通信，下发指令（POST / JSON）
//   3) 车机 MCU 经 CAN 把指令转发给 DVR 行车记录仪
//   4) DVR 返回文件列表（分页，字段 id/name/size/type/path）
//   5) 按文件 id 下载视频/图片到手机本地
//
// 说明：不同车型/记录仪的网关地址、端口、指令字可能存在差异。
// 本实现采用车机 DVR 通用协议，并把「网关地址」做成可配置 + 全程诊断日志，
// 便于真机测试时按实际返回快速校正（无需重新发版）。
// =============================================================

/// 记录仪里的一个媒体文件
public struct DVRFile: Identifiable, Codable, Equatable {
    public var id: String
    public var name: String
    public var size: Int64
    public var type: String        // video / image / mp4 / jpg ...
    public var path: String
    public var time: String?

    enum CodingKeys: String, CodingKey {
        case id, name, size, type, path, time
    }

    /// 兼容网关返回的多种字段命名（fileId / fileName / fileSize / fileType / filePath）
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func pick(_ keys: [String], as fallback: String = "") -> String {
            for k in keys {
                if let v = try? c.decode(String.self, forKey: CodingKeys(stringValue: k)!), !v.isEmpty { return v }
                if let v = try? c.decode(Int.self, forKey: CodingKeys(stringValue: k)!) { return String(v) }
            }
            return fallback
        }
        id   = pick(["id", "fileId", "file_id"])
        if id.isEmpty { id = UUID().uuidString }
        name = pick(["name", "fileName", "file_name", "title"], as: "未命名")
        type = pick(["type", "fileType", "file_type", "suffix"], as: "video")
        path = pick(["path", "filePath", "file_path", "url"])
        time = try? c.decode(String.self, forKey: .time)
        let sizeInt = (try? c.decode(Int64.self, forKey: .size))
            ?? (try? c.decode(Int64.self, forKey: CodingKeys(stringValue: "fileSize")!))
            ?? (try? c.decode(Int64.self, forKey: CodingKeys(stringValue: "file_size")!))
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
    }
}

/// 近程通信服务（单车单例，全部在主线程回调）
public final class NearbyCommunicationService: ObservableObject {

    public static let shared = NearbyCommunicationService()

    /// 车机 DVR 网关地址（可配置，默认车机热点常见网关段）
    @Published public var gateway: String {
        didSet { UserDefaults.standard.set(gateway, forKey: Self.gatewayKey) }
    }
    /// 每页文件数（默认 15，对齐专利描述）
    @Published public var pageSize: Int {
        didSet { UserDefaults.standard.set(pageSize, forKey: Self.pageSizeKey) }
    }

    @Published public private(set) var isConnecting = false
    @Published public private(set) var isDownloading = false
    @Published public private(set) var logs: [String] = []
    @Published public private(set) var lastError: String?

    private static let gatewayKey = "nearby.dvr.gateway"
    private static let pageSizeKey = "nearby.dvr.pagesize"

    private init() {
        self.gateway = UserDefaults.standard.string(forKey: Self.gatewayKey) ?? "http://192.168.1.1"
        self.pageSize = UserDefaults.standard.object(forKey: Self.pageSizeKey) as? Int ?? 15
    }

    private func log(_ s: String) {
        DispatchQueue.main.async {
            self.logs.append(s)
            if self.logs.count > 200 { self.logs.removeFirst(self.logs.count - 200) }
        }
    }

    public func clearLogs() { logs.removeAll(); lastError = nil }

    /// 探测网关是否可达：并行尝试常用端口，找到可达的自动切换地址
    @discardableResult
    public func probe() async -> Bool {
        await MainActor.run { self.isConnecting = true; self.lastError = nil }
        let candidates = Self.buildCandidates(from: gateway)
        log("开始探测车机网关（\(candidates.count) 个候选地址）...")

        struct Hit { let base: String; let code: Int; let bytes: Int }
        let hit: Hit? = await withTaskGroup(of: Hit?.self) { group in
            for base in candidates {
                group.addTask {
                    guard let url = URL(string: base) else { return nil }
                    var req = URLRequest(url: url)
                    req.httpMethod = "GET"
                    req.timeoutInterval = 4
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
            if h.base != gateway {
                await MainActor.run { self.gateway = h.base }
                log("已自动切换网关为 \(h.base)")
            }
            await MainActor.run { self.isConnecting = false; self.lastError = nil }
            return true
        }

        await MainActor.run {
            self.isConnecting = false
            self.lastError = "连不上车机网关。请依次确认：①手机已连车机 WiFi；②系统「设置 → 长安控车 → 本地网络」已开启；③网关地址/端口正确"
        }
        log("✗ 所有候选网关均不可达")
        return false
    }

    /// 由网关地址生成候选（含常见 DVR 端口）
    private static func buildCandidates(from raw: String) -> [String] {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "http://" + s }
        guard var comp = URLComponents(string: s), let _ = comp.host else { return [s] }
        let userPort = comp.port
        var out: [String] = []
        func add(_ port: Int?) {
            var c = comp
            c.scheme = "http"
            c.port = port
            c.path = ""
            c.query = nil
            c.fragment = nil
            if let str = c.string, !out.contains(str) { out.append(str) }
        }
        add(userPort)
        for p in [80, 8080, 8000, 9000, 8081, 5000] { add(p) }
        return out
    }

    /// 带错误码的探测日志，便于定位 ATS / 本地网络权限 / 端口问题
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

    /// 拉取文件列表（分页；把多页合并）
    public func fetchFiles(pages: Int = 20) async -> [DVRFile] {
        log("拉取记录仪文件列表（每页 \(pageSize)，最多 \(pages) 页）")
        var all: [DVRFile] = []
        for page in 0..<pages {
            let body: [String: Any] = [
                "cmd": "getFileList",
                "type": 0,               // 0=全部；可按需要扩展（1=视频 2=图片）
                "page": page,
                "pageSize": pageSize,
                "count": pageSize
            ]
            guard let data = await requestJSON(path: "/api/dvr/fileList", method: "POST", body: body) else {
                log("第 \(page) 页请求失败，停止")
                break
            }
            let files = Self.parseFileList(data)
            log("第 \(page) 页：\(files.count) 个文件")
            if files.isEmpty { break }
            all.append(contentsOf: files)
            if files.count < pageSize { break }
        }
        log("合计 \(all.count) 个文件")
        return all
    }

    /// 从各种可能的 JSON 结构里解析文件数组
    private static func parseFileList(_ any: Any) -> [DVRFile] {
        var arr: [[String: Any]]? = nil
        if let d = any as? [String: Any] {
            for k in ["data", "files", "fileList", "list", "result", "items"] {
                if let a = d[k] as? [[String: Any]] { arr = a; break }
                if let inner = d[k] as? [String: Any] {
                    for kk in ["files", "fileList", "list", "items"] {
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

    /// 下载单个文件到临时目录，返回本地 URL
    public func download(_ file: DVRFile) async -> URL? {
        await MainActor.run { self.isDownloading = true }
        defer { Task { await MainActor.run { self.isDownloading = false } } }
        log("下载 \(file.name) ...")
        let body: [String: Any] = ["cmd": "downloadFile", "id": file.id, "fileId": file.id]
        guard let data = await requestData(path: "/api/dvr/download", method: "POST", body: body) else {
            log("✗ 下载失败 \(file.name)")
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
        guard let base = URL(string: gateway),
              let url = URL(string: path, relativeTo: base)?.absoluteURL else { log("地址无效"); return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 8
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            log("\(method) \(path) → HTTP \(code), \(data.count) B")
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
