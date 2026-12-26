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
// 1.28.3 关键改造（解决「点了刷新却刷不出来」）：
//   1) 多节点并发：jsDelivr 有多个 CDN 节点，各节点对 @main 的缓存 TTL 不同
//      （最长 12 小时），单节点会把新清单卡住。实测 cdn.jsdelivr.net 仍是旧版、
//      gcore / b-cdn / testingcf 已是新版 → 改为全部节点并发拉取取最大版本。
//   2) 多路径兜底：清单同时写 wraps/catalog.json 与 wraps/catalog2.json，
//      新路径在 CDN 上必然未缓存，命中即最新。
//   3) 版本语义：顶层 versionTs（定长时间戳）为主、version（整数）为辅，
//      跨节点比较不会因字符串/整数混用而失效。
//   4) 贴图内容寻址：贴图放 wraps/tex/<id>_v<n>.png，改色即换文件名，
//      永远不会命中 CDN 的旧缓存。
//
// 下载后的贴图缓存在 Caches/CarRemoteOnlineWraps，离线仍可使用已下载的车皮；
// CarLocal3DAssetHandler 会优先从该缓存目录响应 carlocal://textures/wraps/<id>.png，
// 因此云端 three.js 车模无需改动资源加载路径即可显示在线车皮。

enum CarWrapCatalogService {

    private static let owner = "shilei756"
    private static let repo = "CarRemote"
    private static let branch = "main"
    private static let cacheDirName = "CarRemoteOnlineWraps"
    private static let lastKeyDefaultsKey = "carremote.onlinewrap.catalog.key"

    /// jsDelivr 各 CDN 节点（缓存相互独立），顺序即优先级
    private static let mirrorBases: [String] = [
        "https://cdn.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)",
        "https://gcore.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)",
        "https://jsdelivr.b-cdn.net/gh/\(owner)/\(repo)@\(branch)",
        "https://testingcf.jsdelivr.net/gh/\(owner)/\(repo)@\(branch)"
    ]
    /// GitHub 原始文件（部分网络下不可达，作为兜底）
    private static let rawBases: [String] = [
        "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)"
    ]
    /// 清单候选路径：轮换编号，新编号在 CDN 上必然未缓存 → 命中即最新。
    /// 上架新一批车皮时写入下一个编号（catalog4.json、catalog5.json …），
    /// 客户端会扫描全部候选并取版本最大的一份，因此**上架永远即时生效、无需出包**。
    private static let catalogPaths: [String] =
        ["wraps/catalog.json"] + (2...12).map { "wraps/catalog\($0).json" }

    private static let lock = NSLock()
    private static var inFlight: [String: Task<Bool, Never>] = [:]
    /// 上次发起刷新的时间（用于节流，避免每次进首页都打一轮 CDN）
    private static var lastRefreshDate: Date? = nil

    // MARK: 数据模型

    private struct Catalog: Codable {
        var version: Int
        var versionTs: String
        var wraps: [Entry]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
            versionTs = try c.decodeIfPresent(String.self, forKey: .versionTs) ?? ""
            wraps = try c.decodeIfPresent([Entry].self, forKey: .wraps) ?? []
        }

        /// 跨节点可比的版本键：优先 versionTs（定长时间戳），否则用补零整数版本
        var sortKey: String {
            if !versionTs.isEmpty { return versionTs }
            return String(format: "%020d", version)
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

    /// 刷新结果，供 UI 给出明确反馈（不再只显示「连接不上」）
    struct RefreshResult {
        var ok: Bool = false
        var total: Int = 0
        var added: Int = 0
        var version: String = ""
    }

    // MARK: URL 构造

    private static func encodePath(_ path: String) -> String {
        path.split(separator: "/")
            .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
    }

    private static func mirrorURL(base: String, path: String) -> URL? {
        URL(string: "\(base)/\(encodePath(path))")
    }

    private static func rawURL(path: String) -> URL? {
        URL(string: "https://raw.githubusercontent.com/\(owner)/\(repo)/\(branch)/\(encodePath(path))")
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

    /// 精确匹配「id + 版本」的缓存文件是否存在（版本升级后需要重新下载）
    static func hasTexture(for wrap: CarWrapStyle.Wrap) -> Bool {
        guard wrap.isOnline else { return true }
        if wrap.version.isEmpty { return cachedTextureURL(for: wrap.id) != nil }
        let file = cacheDirectory.appendingPathComponent("\(safeToken(wrap.id))_\(safeToken(wrap.version)).png")
        return FileManager.default.fileExists(atPath: file.path)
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
    /// 多节点 × 多路径并发拉取，取版本号最大的一份，避免任何单一 CDN 缓存卡住更新。
    /// - Parameter force: 手动刷新时忽略节流，立即重拉。
    @discardableResult
    static func refresh(force: Bool = false) async -> RefreshResult {
        if !force, let last = lastRefreshDate, Date().timeIntervalSince(last) < 60 {
            // 60 秒内不重复打扰 CDN（首页每次进入都会调用）
            return RefreshResult(ok: true,
                                 total: CarWrapStyle.onlineWraps.count,
                                 added: 0,
                                 version: UserDefaults.standard.string(forKey: lastKeyDefaultsKey) ?? "")
        }
        lastRefreshDate = Date()

        let candidates = await fetchAllCatalogs()
        guard let best = candidates.max(by: { a, b in
            if a.sortKey != b.sortKey { return a.sortKey < b.sortKey }
            return a.wraps.count < b.wraps.count
        }), !best.wraps.isEmpty else {
            return RefreshResult(ok: false)
        }

        let builtIn = Set(CarWrapStyle.trendy.map { $0.id })
        var seen = Set<String>()
        let wraps: [CarWrapStyle.Wrap] = best.wraps.compactMap { e in
            let id = e.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let path = e.path.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
            // 1.28.6：车皮全部走云端，id 不再要求 online_ 前缀
            // （要兼容原先内置的贴花 id，避免用户已选车皮失效），
            // 但不能和内置「原厂」冲突。
            guard !builtIn.contains(id),
                  id.count <= 60,
                  id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }),
                  !seen.contains(id),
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
        guard !wraps.isEmpty else { return RefreshResult(ok: false) }

        let previous = CarWrapStyle.onlineWraps
        let added = wraps.filter { !previous.contains($0) }.count
        if wraps != previous {
            CarWrapStyle.onlineWraps = wraps
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: CarWrapStyle.didChangeOnlineCatalog, object: nil)
            }
        }
        // 1.28.5：标记清单已拉到过 —— 此后被下架的在线车皮才会回退原厂
        CarWrapStyle.catalogLoaded = true
        UserDefaults.standard.set(best.sortKey, forKey: lastKeyDefaultsKey)

        // 预热当前已选中的在线车皮
        let current = SharedStore.loadCarWrap()
        if let selected = CarWrapStyle.wrap(for: current), selected.isOnline {
            Task { await ensureTexture(for: selected) }
        }
        // 1.28.6：后台预下载全部在线车皮贴图 —— 选择页缩略图直接可见，
        // 切换车皮时也无需等待下载（总代价约 0.5MB）。
        let toPreload = wraps.filter { $0.isOnline }.prefix(24)
        Task.detached(priority: .utility) {
            for w in toPreload {
                _ = await ensureTexture(for: w)
            }
        }
        return RefreshResult(ok: true, total: wraps.count, added: added, version: best.sortKey)
    }

    /// 并发拉取「所有节点 × 所有候选路径」的清单。
    /// 不存在的路径会立刻 404，实际耗时接近「最慢的一个可用源」。
    private static func fetchAllCatalogs() async -> [Catalog] {
        var urls: [URL] = []
        for base in mirrorBases {
            for path in catalogPaths { if let u = mirrorURL(base: base, path: path) { urls.append(u) } }
        }
        for path in catalogPaths { if let u = rawURL(path: path) { urls.append(u) } }
        guard !urls.isEmpty else { return [] }

        return await withTaskGroup(of: Catalog?.self, returning: [Catalog].self) { group in
            for url in urls {
                group.addTask { await fetchCatalog(from: url) }
            }
            var out: [Catalog] = []
            for await c in group { if let c { out.append(c) } }
            return out
        }
    }

    private static func fetchCatalog(from url: URL?) async -> Catalog? {
        guard let url else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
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
        if hasTexture(for: wrap) { return true }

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
        var urls: [URL] = []
        for base in mirrorBases { if let u = mirrorURL(base: base, path: path) { urls.append(u) } }
        if let u = rawURL(path: path) { urls.append(u) }
        guard !urls.isEmpty else { return false }

        // 缓存文件名按 id + 版本命名，与 cachedTextureURL 的查找规则一致
        let fileName = "\(safeToken(id))_\(safeToken(version)).png"

        // 任一节点拿到合法 PNG 即成功
        return await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            for url in urls {
                group.addTask { await downloadPNG(from: url, fileName: fileName) }
            }
            var ok = false
            for await r in group {
                if r { ok = true; group.cancelAll() }
            }
            return ok
        }
    }

    private static func downloadPNG(from url: URL, fileName: String) async -> Bool {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("image/png", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  data.count > 1000,
                  data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return false }
            let file = cacheDirectory.appendingPathComponent(fileName)
            try data.write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
