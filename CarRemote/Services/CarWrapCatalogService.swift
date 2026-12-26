import Foundation
import UIKit
import CarCore

// MARK: - 在线车皮目录（1.28）
//
// 目标：新增个性车皮只需往仓库 wraps/ 放一张 PNG + 在 wraps/catalog.json 加一行，
// 用户打开 App 即可在线看到并切换，无需重新编译出包。
//
// 通道复用 AnnouncementService 已验证的 GitHub + jsDelivr CDN（免运维、无独立后台）：
//   - 清单：https://cdn.jsdelivr.net/gh/<owner>/<repo>@main/wraps/catalog.json
//   - 贴图：仓库内相对路径（catalog 的 path 字段）
//   - 双源回退，取 version 较大的一份，规避 @main 分支 CDN 缓存延迟
//
// 下载后的贴图缓存在 Caches/CarRemoteOnlineWraps，离线仍可使用已下载的车皮；
// CarLocal3DAssetHandler 会优先从该缓存目录响应 carlocal://textures/wraps/<id>.png，
// 因此云端 three.js 车模无需改动资源加载路径即可显示在线车皮。

enum CarWrapCatalogService {

    private static let owner = "shilei756"
    private static let repo = "CarRemote"
    private static let branch = "main"
    private static let catalogPath = "wraps/catalog.json"
    private static let cacheDirName = "CarRemoteOnlineWraps"

    private static let lock = NSLock()
    private static var inFlight: [String: Task<Bool, Never>] = [:]
    private static var lastCatalogVersion = -1

    // MARK: 数据模型

    private struct Catalog: Codable {
        var version: Int
        var wraps: [Entry]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
            wraps = try c.decodeIfPresent([Entry].self, forKey: .wraps) ?? []
        }
    }

    private struct Entry: Codable {
        var id: String
        var name: String
        var subtitle: String
        var path: String
        var version: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
            path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
            version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1"
        }
    }

    // MARK: URL 构造

    private static func cdnURL(for path: String, bust: Bool = false) -> URL? {
        let encoded = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        let base = "https://cdn.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)/\(encoded)"
        let s = bust ? "\(base)?t=\(Int(Date().timeIntervalSince1970))" : base
        return URL(string: s)
    }

    private static func rawURL(for path: String) -> URL? {
        let encoded = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return URL(string: "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(encoded)")
    }

    // MARK: 本地缓存

    private static var cacheDirectory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(cacheDirName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func safeToken(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        return String(s.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : Character("_") })
    }

    /// 供 CarLocal3DAssetHandler 查询：在线车皮贴图是否已缓存到本地。
    /// 先按版本精确匹配，找不到时按 id 扫描最新一份（冷启动清单尚未拉取时也能命中）。
    static func cachedTextureURL(for id: String) -> URL? {
        let fm = FileManager.default
        let dir = cacheDirectory
        let stem = "\(safeToken(id))_"
        if let wrap = CarWrapStyle.wrap(for: id), !wrap.version.isEmpty {
            let exact = dir.appendingPathComponent("\(stem)\(safeToken(wrap.version)).png")
            if fm.fileExists(atPath: exact.path) { return exact }
        }
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return nil
        }
        return files
            .filter { $0.lastPathComponent.hasPrefix(stem) && $0.pathExtension.lowercased() == "png" }
            .sorted { (a, b) -> Bool in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            .first
    }

    /// 缩略图：内置读 App Bundle，在线读本地缓存（未下载时返回 nil，由 UI 触发下载）
    static func image(for wrap: CarWrapStyle.Wrap) -> UIImage? {
        if !wrap.isOnline { return UIImage(named: wrap.textureName) }
        guard let url = cachedTextureURL(for: wrap.id),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 快照缓存 key 后缀：在线车皮换版本后自动使旧快照失效
    static func cacheTag(for wrapID: String) -> String {
        guard let wrap = CarWrapStyle.wrap(for: wrapID), wrap.isOnline else { return "" }
        return "_v\(safeToken(wrap.version))"
    }

    // MARK: 拉取清单

    /// 拉取线上车皮清单并合并到 CarWrapStyle.onlineWraps。
    /// 双源并发读取，取版本号较大的一份，避免 jsDelivr 对 @main 的缓存延迟。
    @discardableResult
    static func refresh() async -> Bool {
        async let cdn = fetchCatalog(from: cdnURL(for: catalogPath, bust: true))
        async let raw = fetchCatalog(from: rawURL(for: catalogPath))
        let c = await cdn
        let r = await raw
        let candidates = [c, r].compactMap { $0 }
        guard let best = candidates.max(by: { $0.version < $1.version }) else { return false }
        guard best.version > lastCatalogVersion else { return true }

        let builtIn = Set(CarWrapStyle.trendy.map { $0.id })
        var seen = Set<String>()
        let wraps: [CarWrapStyle.Wrap] = best.wraps.compactMap { e in
            let id = e.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let path = e.path.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard CarWrapStyle.isOnlineID(id),
                  id.count <= 60,
                  id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }),
                  !builtIn.contains(id), !seen.contains(id),
                  !name.isEmpty, !path.isEmpty,
                  !path.hasPrefix("/"), !path.contains(".."),
                  path.lowercased().hasSuffix(".png") else { return nil }
            seen.insert(id)
            return CarWrapStyle.Wrap(
                id: id,
                name: name,
                subtitle: e.subtitle.isEmpty ? "云端下发涂装" : e.subtitle,
                textureName: id,
                remotePath: path,
                version: e.version.isEmpty ? "1" : e.version
            )
        }
        lastCatalogVersion = best.version
        let changed = wraps != CarWrapStyle.onlineWraps
        if changed {
            CarWrapStyle.onlineWraps = wraps
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: CarWrapStyle.didChangeOnlineCatalog, object: nil)
            }
        }
        // 预热当前已选中的在线车皮
        let current = SharedStore.loadCarWrap()
        if let selected = CarWrapStyle.wrap(for: current), selected.isOnline {
            Task { await ensureTexture(for: selected) }
        }
        return true
    }

    private static func fetchCatalog(from url: URL?) async -> Catalog? {
        guard let url else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return try JSONDecoder().decode(Catalog.self, from: data)
        } catch {
            return nil
        }
    }

    // MARK: 贴图下载与缓存

    /// 确保在线车皮贴图已缓存；重复调用共享同一个下载任务。
    @discardableResult
    static func ensureTexture(for wrap: CarWrapStyle.Wrap) async -> Bool {
        guard wrap.isOnline, let path = wrap.remotePath else { return true }
        if cachedTextureURL(for: wrap.id) != nil { return true }

        let key = "\(wrap.id)_\(wrap.version)"
        lock.lock()
        if let running = inFlight[key] {
            lock.unlock()
            return await running.value
        }
        let task = Task<Bool, Never> {
            let ok = await downloadTexture(id: wrap.id, version: wrap.version, path: path)
            lock.lock(); inFlight.removeValue(forKey: key); lock.unlock()
            return ok
        }
        inFlight[key] = task
        lock.unlock()
        return await task.value
    }

    private static func downloadTexture(id: String, version: String, path: String) async -> Bool {
        guard let cdn = cdnURL(for: path, bust: true), let raw = rawURL(for: path) else { return false }
        for url in [cdn, raw] {
            do {
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
                req.setValue("image/png", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      data.count > 1000,
                      data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { continue }
                let file = cacheDirectory.appendingPathComponent("\(safeToken(id))_\(safeToken(version)).png")
                try data.write(to: file, options: .atomic)
                return true
            } catch {
                continue
            }
        }
        return false
    }
}
