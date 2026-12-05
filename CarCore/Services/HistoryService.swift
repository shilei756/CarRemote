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

    /// 我的行程（默认近 7 天）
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
            let points = Self.parsePoints(item["points"])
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

    // MARK: - 轨迹点解析（车联网 points 字段，兼容多种格式）

    /// points 可能是：数组字典 [{lat,lon,timeMs}, ...] / 字符串 "lat,lon;lat,lon" / 嵌套 data。
    /// 字段名也兼容 lat/latitude/gpsLatitude、lon/lng/longitude/gpsLongitude。
    private static func parsePoints(_ raw: Any?) -> [TrackPoint] {
        guard let raw else { return [] }
        var dicts: [[String: Any]] = []

        if let arr = raw as? [[String: Any]] {
            dicts = arr
        } else if let arr = raw as? [Any] {
            dicts = arr.compactMap { $0 as? [String: Any] }
        } else if let s = raw as? String, !s.isEmpty {
            // 兼容 "lat,lon;lat,lon" 或 "lat,lon|lat,lon"
            let separated = s.replacingOccurrences(of: "|", with: ";")
                .components(separatedBy: ";")
            var pts: [TrackPoint] = []
            for pair in separated {
                let nums = pair.components(separatedBy: ",")
                guard nums.count >= 2,
                      let lat = Double(nums[0].trimmingCharacters(in: .whitespaces)),
                      let lon = Double(nums[1].trimmingCharacters(in: .whitespaces)) else { continue }
                let p = TrackPoint(latitude: lat, longitude: lon)
                if p.isValid { pts.append(p) }
            }
            return pts
        }

        guard !dicts.isEmpty else { return [] }
        return dicts.compactMap { d -> TrackPoint? in
            let lat = number(in: d, keys: ["latitude", "lat", "gpsLatitude", "LAT"])
            let lon = number(in: d, keys: ["longitude", "lon", "lng", "gpsLongitude", "LON"])
            guard let lat, let lon else { return nil }
            let ms: Int64? = {
                if let v = number(in: d, keys: ["timeMs", "timestamp", "gpsTime"]) { return Int64(v) }
                return nil
            }()
            let speed = number(in: d, keys: ["speed", "vehicleSpeed", "gpsSpeed"])
            let p = TrackPoint(latitude: lat, longitude: lon, timeMs: ms, speed: speed)
            return p.isValid ? p : nil
        }
    }

    /// 起/终点坐标：兼容 startLat/startLon、startLatitude/startLongitude、startPoint 字典
    private static func parseCoordinate(_ item: [String: Any], prefix: String) -> TrackPoint? {
        let latKeys = ["\(prefix)Latitude", "\(prefix)Lat", "\(prefix)PointLat"]
        let lonKeys = ["\(prefix)Longitude", "\(prefix)Lon", "\(prefix)Lng", "\(prefix)PointLon"]
        if let lat = number(in: item, keys: latKeys), let lon = number(in: item, keys: lonKeys) {
            let p = TrackPoint(latitude: lat, longitude: lon)
            return p.isValid ? p : nil
        }
        // 嵌套字典形式 startPoint:{lat,lon}
        if let nested = item["\(prefix)Point"] as? [String: Any],
           let lat = number(in: nested, keys: ["latitude", "lat"]),
           let lon = number(in: nested, keys: ["longitude", "lon", "lng"]) {
            let p = TrackPoint(latitude: lat, longitude: lon)
            return p.isValid ? p : nil
        }
        return nil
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
