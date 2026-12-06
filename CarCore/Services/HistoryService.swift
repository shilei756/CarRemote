import Foundation

/// 控车操作历史记录
public struct ControlActionRecord: Sendable, Equatable, Identifiable {
    public var id: String { "\(createAt)-\(cmdDescription)" }
    public let cmdDescription: String
    /// "Completed" 成功 / "RunFailure" 失败
    public let handleStatus: String
    public let resultDesc: String
    public let createAt: String

    public init(cmdDescription: String, handleStatus: String, resultDesc: String, createAt: String) {
        self.cmdDescription = cmdDescription
        self.handleStatus = handleStatus
        self.resultDesc = resultDesc
        self.createAt = createAt
    }

    public var statusText: String {
        switch handleStatus {
        case "Completed": return "成功"
        case "RunFailure": return "失败"
        default: return handleStatus.isEmpty ? "未知" : handleStatus
        }
    }

    public var isSuccess: Bool { handleStatus == "Completed" }
}

/// 消息记录
public struct MessageRecord: Sendable, Equatable, Identifiable {
    public var id: String { "\(msgTime)-\(msgContent)" }
    public let msgTime: String
    public let msgContent: String
    public let typeName: String

    public init(msgTime: String, msgContent: String, typeName: String) {
        self.msgTime = msgTime
        self.msgContent = msgContent
        self.typeName = typeName
    }
}

/// 轨迹点（车联网上报的经纬度 + 时间戳）
public struct TrackPoint: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(latitude)-\(longitude)-\(timeMs)" }
    public let latitude: Double
    public let longitude: Double
    /// 毫秒时间戳（可选）
    public let timeMs: Int64?
    /// 车速 km/h（可选）
    public let speed: Double?

    public init(latitude: Double, longitude: Double, timeMs: Int64? = nil, speed: Double? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.timeMs = timeMs
        self.speed = speed
    }

    /// 高德/车联网坐标多为 GCJ-02；苹果地图用 WGS-84。此处只做有效性判断，
    /// 坐标转换在地图渲染层按需处理。
    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite &&
        abs(latitude) <= 90 && abs(longitude) <= 180 &&
        (abs(latitude) > 0.0001 || abs(longitude) > 0.0001)
    }
}

/// 行程记录
public struct TripRecord: Sendable, Equatable, Identifiable {
    public var id: String { "\(drivingHistoryId)-\(startTime)-\(endTime)" }
    public let drivingHistoryId: String
    public let startTime: String
    public let endTime: String
    public let startAddress: String
    public let endAddress: String
    public let mileage: Double?
    public let spendTime: Double?
    public let avgSpeed: Double?
    public let oil: Double?
    /// 车联网上报的经纬度轨迹点（点火→熄火期间的真实路径）
    public let points: [TrackPoint]
    /// 起点/终点经纬度（接口若单独给出）
    public let startCoordinate: TrackPoint?
    public let endCoordinate: TrackPoint?

    public init(drivingHistoryId: String = "", startTime: String, endTime: String,
                startAddress: String, endAddress: String,
                mileage: Double?, spendTime: Double?, avgSpeed: Double?, oil: Double?,
                points: [TrackPoint] = [], startCoordinate: TrackPoint? = nil, endCoordinate: TrackPoint? = nil) {
        self.drivingHistoryId = drivingHistoryId
        self.startTime = startTime
        self.endTime = endTime
        self.startAddress = startAddress
        self.endAddress = endAddress
        self.mileage = mileage
        self.spendTime = spendTime
        self.avgSpeed = avgSpeed
        self.oil = oil
        self.points = points
        self.startCoordinate = startCoordinate
        self.endCoordinate = endCoordinate
    }

    /// 是否有可用于画地图的轨迹点
    public var hasTrack: Bool { points.count >= 2 }
}

/// 操作历史 / 消息记录 / 我的行程（与网页版更多功能一致，直连车联网接口）
public enum HistoryService {

    /// 控车操作历史（最近 20 条）
    public static func controlActions(carId: String, accessToken: String) async throws -> [ControlActionRecord] {
        guard var components = URLComponents(string: "https://m.iov.changan.com.cn/appserver/api/car/getControlActionHistory") else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "carId", value: carId),
            URLQueryItem(name: "pageSize", value: "20"),
            URLQueryItem(name: "page", value: "0"),
            URLQueryItem(name: "toast", value: "false"),
            URLQueryItem(name: "ErrorAutoProjectile", value: "false"),
            URLQueryItem(name: "token", value: accessToken),
            URLQueryItem(name: "isNev", value: "0")
        ]
        let object = try await APIClient.request(components.url!, method: "POST", headers: APIClient.changanHeaders)
        guard let dict = object as? [String: Any], dict.bool("success") == true,
              let data = dict["data"] as? [String: Any],
              let array = data["data"] as? [[String: Any]] else { return [] }
        return array.map { item in
            ControlActionRecord(
                cmdDescription: item.string("cmdDescription") ?? "未知操作",
                handleStatus: item.string("handleStatus") ?? "",
                resultDesc: item.string("resultDesc") ?? "",
                createAt: item.string("createAt") ?? item.string("cmdSendTime") ?? ""
            )
        }
    }

    /// 消息记录（最近 30 天，最多 10 条）
    public static func messages(carId: String, accessToken: String) async throws -> [MessageRecord] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd+HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let now = Date()
        let monthAgo = now.addingTimeInterval(-30 * 24 * 3600)
        guard var components = URLComponents(string: "https://m.iov.changan.com.cn/appserver/api/information/pageReceiverInfo") else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "startTime", value: formatter.string(from: monthAgo)),
            URLQueryItem(name: "endTime", value: formatter.string(from: now)),
            URLQueryItem(name: "actionType", value: "1"),
            URLQueryItem(name: "trunkFullPath", value: "APP-CONTROL"),
            URLQueryItem(name: "token", value: accessToken),
            URLQueryItem(name: "isNev", value: "0"),
            URLQueryItem(name: "deviceId", value: "00000000-5768-bcb8-ffff-ffffef05ac4a")
        ]
        let object = try await APIClient.request(components.url!, method: "POST", headers: APIClient.changanHeaders)
        guard let dict = object as? [String: Any] else { return [] }
        guard dict.bool("success") == true || dict.int("status_code") == 0 || dict.int("code") == 0,
              let data = dict["data"] as? [String: Any],
              let array = data["content"] as? [[String: Any]] else { return [] }
        return array.prefix(10).map { item in
            MessageRecord(
                msgTime: item.string("msgTime") ?? item.string("createdAt") ?? "",
                msgContent: item.string("msgContent") ?? item.string("content") ?? "--",
                typeName: item.string("typeName") ?? item.string("infoTypeName") ?? item.string("title") ?? ""
            )
        }
    }

    /// 我的行程（默认近 30 天）
    public static func trips(carId: String, accessToken: String, startDate: String, endDate: String) async throws -> [TripRecord] {
        guard var components = URLComponents(string: APIConfig.iovBaseURL + "/driving") else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "carId", value: carId),
            URLQueryItem(name: "startDate", value: startDate),
            URLQueryItem(name: "endDate", value: endDate),
            URLQueryItem(name: "toast", value: "false"),
            URLQueryItem(name: "token", value: accessToken),
            URLQueryItem(name: "isNev", value: "0"),
            URLQueryItem(name: "deviceId", value: "00000000-5768-bcb8-ffff-ffffef05ac4a")
        ]
        let object = try await APIClient.getJSON(components.url!, headers: APIClient.changanHeaders)
        guard let dict = object as? [String: Any],
              dict.bool("success") == true || dict.int("status_code") == 0 || dict.int("code") == 0,
              let array = dict["data"] as? [[String: Any]] else { return [] }
        return array.reversed().map { item in
            // 1.17.1：全字段扫描解析轨迹点（字段名/结构各版本差异很大）
            let points = Self.parseTrack(from: item)
            let startCoord = Self.parseCoordinate(item, prefix: "start") ?? points.first
            let endCoord = Self.parseCoordinate(item, prefix: "end") ?? points.last
            return TripRecord(
                drivingHistoryId: item.string("drivingHistoryId") ?? "",
                startTime: item.string("startTime") ?? "--",
                endTime: item.string("endTime") ?? "--",
                startAddress: item.string("startAddressName") ?? "--",
                endAddress: item.string("endAddressName") ?? "--",
                mileage: item.double("mileage"),
                spendTime: item.double("spendTime"),
                avgSpeed: item.double("avrgSpeed"),
                oil: item.double("oil"),
                points: points,
                startCoordinate: startCoord,
                endCoordinate: endCoord
            )
        }
    }

    // MARK: - 官方行车轨迹接口（绕过官方 App 屏蔽的入口）

    /// 1.17.2：用 drivingHistoryId 调官方「行车轨迹详情」接口拿真实经纬度点。
    ///
    /// 来源：智慧云控/引力域官方 App 内置 H5（`getDetailPoints`）：
    ///   POST /appserver/api/cardata/historyTrackDetail  注释"根据路径ID拉取路径的坐标点"
    /// 官方 App 把该入口屏蔽了，但接口仍在。iOS 原生无 CORS，直接调官方域名即可。
    /// 路径ID参数名各版本不同（historyId / routeId / drivingHistoryId / trackId / id），
    /// 这里一次性全带上，服务端只认它需要的那个，其余忽略。
    public static func fetchOfficialTrackPoints(
        drivingHistoryId: String,
        accessToken: String,
        carId: String,
        startDate: String? = nil,
        endDate: String? = nil
    ) async throws -> [TrackPoint] {
        guard !drivingHistoryId.isEmpty, !carId.isEmpty else { return [] }
        // 官方 app 只在「非 gps-」的真实行程上才有轨迹详情
        if drivingHistoryId.hasPrefix("gps-") { return [] }

        // 多接口容错：详情接口（按路径ID）优先，其次按日期的两个接口
        var endpoints = [
            "https://incallapi.changan.com.cn/appserver/api/cardata/historyTrackDetail",
            "https://m.iov.changan.com.cn/appserver/api/cardata/historyTrackDetail"
        ]
        if let s = startDate, let e = endDate, !s.isEmpty, !e.isEmpty {
            endpoints += [
                "https://incallapi.changan.com.cn/appserver/api/cardata/historyTrackByDate",
                "https://m.iov.changan.com.cn/appserver/api/cardata/historyTrackByDate"
            ]
        }

        var best: [TrackPoint] = []
        for endpoint in endpoints {
            guard var comps = URLComponents(string: endpoint) else { continue }
            var items: [URLQueryItem] = [
                URLQueryItem(name: "token", value: accessToken),
                URLQueryItem(name: "carId", value: carId),
                URLQueryItem(name: "isNev", value: "0"),
                URLQueryItem(name: "toast", value: "false"),
                URLQueryItem(name: "ErrorAutoProjectile", value: "false")
            ]
            // 详情接口：把路径ID塞进所有可能的参数名
            for key in ["drivingHistoryId", "historyId", "routeId", "trackId", "id", "pathId", "detailId"] {
                items.append(URLQueryItem(name: key, value: drivingHistoryId))
            }
            // 按日期接口额外带日期参数
            if let s = startDate, let e = endDate {
                items += [
                    URLQueryItem(name: "startDate", value: s),
                    URLQueryItem(name: "endDate", value: e),
                    URLQueryItem(name: "startTime", value: s),
                    URLQueryItem(name: "endTime", value: e),
                    URLQueryItem(name: "date", value: s)
                ]
            }
            comps.queryItems = items
            guard let url = comps.url else { continue }
            do {
                let object = try await APIClient.request(url, method: "POST", headers: APIClient.changanHeaders)
                let pts = Self.extractOfficialPoints(object)
                if pts.count > best.count { best = pts }
                if best.count >= 2 { break } // 拿到足够点就不再试下一个接口
            } catch { continue }
        }
        return best
    }

    // MARK: - 轨迹接口诊断（一次定位官方接口到底返回什么）

    /// 单个接口的诊断结果
    public struct TrackDiagnosticEntry: Sendable {
        public let label: String
        public let status: Int
        public let raw: String
        public let pointCount: Int
        public let error: String?
        public init(label: String, status: Int, raw: String, pointCount: Int, error: String?) {
            self.label = label; self.status = status; self.raw = raw
            self.pointCount = pointCount; self.error = error
        }
    }

    /// 完整诊断报告（可直接复制文本反馈）
    public struct TrackDiagnostic: Sendable {
        public let tokenPrefix: String
        public let tokenLen: Int
        public let carId: String
        public let tripId: String
        public let entries: [TrackDiagnosticEntry]
        public var report: String {
            var lines: [String] = []
            lines.append("=== 行车轨迹接口诊断 ===")
            lines.append("token: \(tokenPrefix)… (长度\(tokenLen))")
            lines.append("carId: \(carId)")
            lines.append("行程ID: \(tripId)")
            lines.append("")
            for e in entries {
                lines.append("【\(e.label)】HTTP \(e.status) · 解析出\(e.pointCount)点")
                if let err = e.error, !err.isEmpty { lines.append("  错误: \(err)") }
                if !e.raw.isEmpty { lines.append("  返回: \(e.raw)") }
                lines.append("")
            }
            return lines.joined(separator: "\n")
        }
    }

    /// 逐个请求候选接口/参数组合，把每次的原始响应记录下来，用于定位官方接口真实行为。
    /// 用你 App 当前的 token 和 carId，因此反映的是真实现网状态。
    public static func diagnoseTrackAPI(
        drivingHistoryId: String,
        accessToken: String,
        carId: String,
        startDate: String? = nil,
        endDate: String? = nil
    ) async -> TrackDiagnostic {
        let tokenPrefix = String(accessToken.prefix(8))
        let tokenLen = accessToken.count
        var entries: [TrackDiagnosticEntry] = []

        let targets: [(host: String, path: String, method: String)] = [
            ("https://incallapi.changan.com.cn", "/appserver/api/cardata/historyTrackDetail", "POST"),
            ("https://m.iov.changan.com.cn", "/appserver/api/cardata/historyTrackDetail", "POST"),
            ("https://incallapi.changan.com.cn", "/appserver/api/cardata/historyTrackByDate", "POST"),
            ("https://m.iov.changan.com.cn", "/appserver/api/cardata/historyTrackByDate", "POST"),
            ("https://m.iov.changan.com.cn", "/appserver/api/cardata/historyTrackDetail", "GET")
        ]

        for target in targets {
            guard var comps = URLComponents(string: target.host + target.path) else { continue }
            var items: [URLQueryItem] = [
                URLQueryItem(name: "token", value: accessToken),
                URLQueryItem(name: "access_token", value: accessToken),
                URLQueryItem(name: "carId", value: carId),
                URLQueryItem(name: "mapType", value: "GCJ02"),
                URLQueryItem(name: "isNev", value: "0"),
                URLQueryItem(name: "toast", value: "false"),
                URLQueryItem(name: "ErrorAutoProjectile", value: "false")
            ]
            for key in ["drivingHistoryId", "historyId", "routeId", "trackId", "id", "pathId"] {
                items.append(URLQueryItem(name: key, value: drivingHistoryId))
            }
            if target.path.contains("ByDate"), let s = startDate, let e = endDate {
                items += [
                    URLQueryItem(name: "startDate", value: s), URLQueryItem(name: "endDate", value: e),
                    URLQueryItem(name: "startTime", value: s), URLQueryItem(name: "endTime", value: e),
                    URLQueryItem(name: "date", value: s)
                ]
            }
            comps.queryItems = items
            guard let url = comps.url else { continue }
            let hostTag = target.host.contains("incallapi") ? "incallapi" : "m.iov"
            let pathTag = target.path.split(separator: "/").last.map(String.init) ?? "track"
            let label = "\(hostTag)/\(pathTag)/\(target.method)"

            var req = URLRequest(url: url)
            req.httpMethod = target.method
            req.timeoutInterval = 12
            APIClient.changanHeaders.forEach { req.setValue($1, forHTTPHeaderField: $0) }
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                let pts = Self.extractOfficialPoints(parsed)
                entries.append(TrackDiagnosticEntry(
                    label: label, status: status,
                    raw: String(text.prefix(1500)), pointCount: pts.count, error: nil))
            } catch {
                entries.append(TrackDiagnosticEntry(
                    label: label, status: 0, raw: "", pointCount: 0,
                    error: error.localizedDescription))
            }
        }
        return TrackDiagnostic(
            tokenPrefix: tokenPrefix, tokenLen: tokenLen,
            carId: carId, tripId: drivingHistoryId, entries: entries)
    }

    /// 1.18.1 诊断：把「我的行程」列表接口 `/app2/api/driving` 的第一条原始记录 dump 出来，
    /// 用来确认车机上传的起终点经纬度到底藏在哪个字段、是什么坐标系。
    /// 之前只诊断了官方轨迹接口(code:7)，没看过行程列表接口本身。
    public static func diagnoseTripRaw(carId: String, accessToken: String,
                                       startDate: String, endDate: String) async -> String {
        guard var components = URLComponents(string: APIConfig.iovBaseURL + "/driving") else {
            return "URL 构造失败"
        }
        components.queryItems = [
            URLQueryItem(name: "carId", value: carId),
            URLQueryItem(name: "startDate", value: startDate),
            URLQueryItem(name: "endDate", value: endDate),
            URLQueryItem(name: "toast", value: "false"),
            URLQueryItem(name: "token", value: accessToken),
            URLQueryItem(name: "isNev", value: "0"),
            URLQueryItem(name: "deviceId", value: "00000000-5768-bcb8-ffff-ffffef05ac4a")
        ]
        var req = URLRequest(url: components.url!)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        APIClient.changanHeaders.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let full = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            var out = "HTTP \(status) · 共 \(full.count) 字符\n"
            // 尽量只截取 data 数组第一条，避免太长
            if let obj = try? JSONSerialization.jsonObject(with: data),
               let dict = obj as? [String: Any],
               let arr = dict["data"] as? [[String: Any]],
               let first = arr.first,
               let pretty = try? JSONSerialization.data(withJSONObject: first, options: [.prettyPrinted]) {
                out += "第一条行程原始字段：\n"
                out += String(data: pretty, encoding: .utf8) ?? ""
            } else {
                out += String(full.prefix(3000))
            }
            return out
        } catch {
            return "请求失败: \(error.localizedDescription)"
        }
    }

    /// 从官方轨迹接口的各种返回结构里提取坐标点。
    public static func extractOfficialPoints(_ object: Any?) -> [TrackPoint] {
        guard let object else { return [] }
        // 先定位 data 容器
        var data: Any? = object
        if let dict = object as? [String: Any] {
            if let d = dict["data"] { data = d }
            // 注意：不因 code 提前返回——各版本成功码不一（0/200/1000/字符串），
            // 直接尝试解析 data，解析不到点自然返回空，更鲁棒。
        }
        // data 里可能有 points / pointList / trackList / list / gpsList 等
        var best: [TrackPoint] = []
        if let dict = data as? [String: Any] {
            for key in ["points", "pointList", "trackList", "trackPoints", "gpsList", "list", "data", "path", "locationList", "coords"] {
                if let v = dict[key] {
                    let pts = Self.parsePoints(v)
                    if pts.count > best.count { best = pts }
                }
            }
            // 扫描所有值找数组
            if best.isEmpty {
                for (_, v) in dict where v is [Any] || v is [[String: Any]] {
                    let pts = Self.parsePoints(v)
                    if pts.count > best.count { best = pts }
                }
            }
            // 单个嵌套
            if best.isEmpty {
                best = Self.parseTrack(from: dict)
            }
        } else if let arr = data as? [Any] {
            best = Self.parsePoints(arr)
        }
        return best
    }

    // MARK: - 轨迹点解析（车联网 points 字段，兼容多种版本/结构）

    /// 1.17.1：全字段扫描找轨迹点。官方 App 逆向显示字段有 points / gpsTime / timeMs，
    /// 但不同版本/车型字段名和结构差异极大（points / gpsList / trajectory / trackPoints …），
    /// 故遍历行程对象的所有键，凡是「数组且元素含经纬度」的都尝试解析，取点最多的一组。
    private static func parseTrack(from item: [String: Any]) -> [TrackPoint] {
        var best: [TrackPoint] = []
        // 优先尝试已知轨迹字段
        let preferred = ["points", "gpsList", "gpsPoints", "trajectory", "trackPoints",
                         "track", "path", "locations", "locationList", "gps", "route", "line"]
        var candidates: [Any] = []
        for key in preferred {
            if let v = item[key] { candidates.append(v) }
        }
        // 兜底：扫描全部字段（跳过地址/时间等标量，只收容器）
        for (key, value) in item {
            if preferred.contains(key) { continue }
            if value is [Any] || value is [[String: Any]] || value is [String: Any] {
                candidates.append(value)
            }
        }
        for raw in candidates {
            let pts = parsePoints(raw)
            if pts.count > best.count { best = pts }
        }
        // 最后再试：整个 item 序列化成 JSON 字符串里回搜 points 片段（极少数版本 points 是转义字符串）
        if best.isEmpty {
            best = parsePoints(embeddedPointsJSON(in: item))
        }
        return best
    }

    /// 极少数版本把 points 作为一段 JSON 字符串塞进别的字段，这里回搜。
    private static func embeddedPointsJSON(in item: [String: Any]) -> Any? {
        for (_, value) in item {
            guard let s = value as? String, s.contains("lat") || s.contains("lng") || s.contains("longitude"),
                  let data = s.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { continue }
            if obj is [Any] { return obj }
        }
        return nil
    }

    /// points 可能是：数组字典 [{lat,lon,timeMs}, ...] / 字符串 "lat,lon;lat,lon" / 嵌套 data / JSON 字符串。
    /// 字段名也兼容 lat/latitude/gpsLatitude、lon/lng/longitude/gpsLongitude、x/y 等。
    private static let latKeys = ["latitude", "lat", "gpsLatitude", "gpsLat", "LAT", "pointLat", "y"]
    private static let lonKeys = ["longitude", "lon", "lng", "gpsLongitude", "gpsLon", "LON", "pointLon", "x"]

    private static func parsePoints(_ raw: Any?) -> [TrackPoint] {
        guard let raw else { return [] }
        var dicts: [[String: Any]] = []

        if let arr = raw as? [[String: Any]] {
            dicts = arr
        } else if let arr = raw as? [Any] {
            dicts = arr.compactMap { $0 as? [String: Any] }
            // 元素可能直接是 "lat,lon" 字符串
            if dicts.isEmpty {
                var pts: [TrackPoint] = []
                for el in arr {
                    if let s = el as? String {
                        pts.append(contentsOf: parsePairString(s))
                    } else if let pair = el as? [Double], pair.count >= 2 {
                        // 元素本身是 [lat, lon]（或 [lon, lat]）
                        let p = TrackPoint(latitude: pair[0], longitude: pair[1])
                        if p.isValid { pts.append(p) }
                    } else if let pair = el as? [NSNumber], pair.count >= 2 {
                        let p = TrackPoint(latitude: pair[0].doubleValue, longitude: pair[1].doubleValue)
                        if p.isValid { pts.append(p) }
                    }
                }
                if !pts.isEmpty { return pts }
            }
        } else if let s = raw as? String, !s.isEmpty {
            // 兼容 "lat,lon;lat,lon"、"lat,lon|lat,lon"，或整段 JSON 数组字符串
            if let data = s.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) {
                return parsePoints(obj)
            }
            return parsePairString(s)
        } else if let dict = raw as? [String: Any] {
            // 嵌套一层：{data:[...]} / {list:[...]}
            for k in ["data", "list", "points", "rows", "items"] {
                if let inner = dict[k] {
                    let pts = parsePoints(inner)
                    if !pts.isEmpty { return pts }
                }
            }
            // 单个点
            if let p = point(from: dict) { return [p] }
            return []
        }

        guard !dicts.isEmpty else { return [] }
        return dicts.compactMap { point(from: $0) }
    }

    /// 解析 "lat,lon;lat,lon" / "lat lon,lat lon" 形式的坐标串
    private static func parsePairString(_ s: String) -> [TrackPoint] {
        let separated = s.replacingOccurrences(of: "|", with: ";")
            .components(separatedBy: ";")
        var pts: [TrackPoint] = []
        for pair in separated {
            let trimmed = pair.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let nums = trimmed.components(separatedBy: ",")
            guard nums.count >= 2,
                  let lat = Double(nums[0].trimmingCharacters(in: .whitespaces)),
                  let lon = Double(nums[1].trimmingCharacters(in: .whitespaces)) else { continue }
            let p = TrackPoint(latitude: lat, longitude: lon)
            if p.isValid { pts.append(p) }
        }
        return pts
    }

    /// 从字典里按多组键名提取一个轨迹点
    private static func point(from d: [String: Any]) -> TrackPoint? {
        let lat = number(in: d, keys: latKeys)
        let lon = number(in: d, keys: lonKeys)
        guard let lat, let lon else { return nil }
        let ms: Int64? = {
            if let v = number(in: d, keys: ["timeMs", "timestamp", "gpsTime", "time", "t"]) {
                // 秒级时间戳换算成毫秒
                return abs(v) < 1e11 ? Int64(v * 1000) : Int64(v)
            }
            return nil
        }()
        let speed = number(in: d, keys: ["speed", "vehicleSpeed", "gpsSpeed"])
        let p = TrackPoint(latitude: lat, longitude: lon, timeMs: ms, speed: speed)
        return p.isValid ? p : nil
    }

    /// 1.18.1 起/终点坐标：递归扫描整个行程对象，抓出带 start/end 语义的经纬度对。
    /// 车机上传的坐标字段名各版本差异极大（startLatitude / startPoint.lat /
    /// startAddress.gpsLatitude / departureLat / fromLat …），固定键名猜不全。
    /// 这里深度遍历所有层级的字典，把「键名含 sem 语义 + 值是合法中国境内经纬度」的点收齐。
    private static func parseCoordinate(_ item: [String: Any], prefix: String) -> TrackPoint? {
        let isStart = (prefix == "start")
        let semantic: (String) -> Bool = { key in
            let k = key.lowercased()
            if isStart {
                return k.contains("start") || k.contains("depart") || k.contains("from") ||
                       k.contains("begin") || k.contains("origin") || k.contains("saddress")
            } else {
                return k.contains("end") || k.contains("arriv") || k.contains("to") ||
                       k.contains("dest") || k.contains("finish") || k.contains("eaddress")
            }
        }
        var found: [TrackPoint] = []
        collectCoordinates(from: item, path: "", semantic: semantic, into: &found, depth: 0)
        // 取第一个合法点（递归已按语义优先排序）
        return found.first
    }

    /// 递归收集坐标：优先语义匹配的分支；经纬度须落在中国大陆合理范围。
    private static func collectCoordinates(from value: Any, path: String,
                                           semantic: (String) -> Bool,
                                           into result: inout [TrackPoint], depth: Int) {
        guard depth < 6 else { return }
        if let dict = value as? [String: Any] {
            // 先看这个字典自身能否组成一个经纬度对
            if let p = coordinatePair(in: dict) {
                result.append(p)
                return
            }
            // 语义匹配的键优先递归
            let sorted = dict.keys.sorted { a, b in
                let sa = semantic(a), sb = semantic(b)
                if sa != sb { return sa }
                return a < b
            }
            for key in sorted {
                if let child = dict[key] {
                    collectCoordinates(from: child, path: path + "/" + key,
                                       semantic: semantic, into: &result, depth: depth + 1)
                }
            }
        } else if let arr = value as? [Any] {
            for child in arr {
                collectCoordinates(from: child, path: path, semantic: semantic,
                                   into: &result, depth: depth + 1)
            }
        }
    }

    /// 从一个字典里识别经纬度：键名含 lat/y 与 lon/lng/x，值在中国范围内
    private static func coordinatePair(in dict: [String: Any]) -> TrackPoint? {
        var lat: Double?
        var lon: Double?
        for (k, v) in dict {
            let key = k.lowercased()
            let num: Double? = {
                if let n = v as? NSNumber { return n.doubleValue }
                if let d = v as? Double { return d }
                if let i = v as? Int { return Double(i) }
                if let s = v as? String, let d = Double(s) { return d }
                return nil
            }()
            guard let num else { continue }
            if lat == nil, key.contains("lat") || key == "y" {
                if num >= 3 && num <= 54 { lat = num }
            } else if lon == nil, key.contains("lon") || key.contains("lng") || key == "x" {
                if num >= 73 && num <= 135 { lon = num }
            }
        }
        guard let lat, let lon else { return nil }
        let p = TrackPoint(latitude: lat, longitude: lon)
        return p.isValid ? p : nil
    }

    private static func number(in dict: [String: Any], keys: [String]) -> Double? {
        for k in keys {
            if let v = dict[k] as? NSNumber { return v.doubleValue }
            if let v = dict[k] as? Double { return v }
            if let v = dict[k] as? Int { return Double(v) }
            if let s = dict[k] as? String, let v = Double(s) { return v }
        }
        return nil
    }
}
