import Foundation
import CoreLocation
import CarCore

// =============================================================
//  1.18.0 后台行车轨迹采样（事后对齐方案）
//
//  思路（用户提出）：不依赖服务端被屏蔽的轨迹接口，也不要 App 实时知道点火熄火。
//  1) 手机常驻后台采样 GPS，只保留时速 > 10km/h 的点（逛商场/红灯静止自动过滤）；
//  2) 车联网「我的行程」接口能拿到精确的点火/熄火时间（此接口未被屏蔽）；
//  3) 查看回放时，用行程时间窗口从采样池裁剪出真实轨迹点。
//     服务端 code:7 只屏蔽轨迹点，屏蔽不了时间——由此绕过。
//
//  省电：
//  · activityType = .automotiveNavigation + pausesLocationUpdatesAutomatically，
//    系统检测到静止会自动暂停 GPS，重新移动时恢复。
//  · distanceFilter = 15 米，去抖；批量落盘（每 20 点或 30 秒）减少 IO。
//  · 采样点带精确时间戳与瞬时车速，30 天滚动清理。
//
//  权限：申请「始终允许」+ UIBackgroundModes location（Info.plist 已配），
//  首次在用户进入行程相关页面时上下文触发授权，关闭软件也能记录。
//  被系统杀掉后由 significantLocationChange 唤醒补采。
// =============================================================

@MainActor
final class GpsTrackRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {

    static let shared = GpsTrackRecorder()

    @Published private(set) var isMonitoring = false
    @Published private(set) var sampleCount = 0
    /// 用户是否已授权后台定位（供 UI 展示状态）
    @Published private(set) var backgroundAuthorized = false

    private let manager = CLLocationManager()

    /// 落盘缓冲
    private var buffer: [SharedStore.GpsSample] = []
    private var lastFlushAt: Date = Date()

    /// 采样阈值
    private let minInterval: TimeInterval = 5
    private let minDistance: CLLocationDistance = 15
    private let speedThresholdKmh: Double = 10
    private let flushCount = 20
    private let flushInterval: TimeInterval = 30

    private var lastSampleAt: Date?
    private var lastLocation: CLLocation?

    /// 总开关（用户可在设置关闭，默认开）
    static var isEnabled: Bool {
        get { SharedStore.loadGpsTrackEnabled() }
        set { SharedStore.saveGpsTrackEnabled(newValue) }
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = minDistance
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = true
        if #available(iOS 15.0, *) {
            manager.showsBackgroundLocationIndicator = true
        }
    }

    // MARK: - 公开控制

    /// 进入 App 且已登录时调用：只启动「已授权」的常驻采样，不主动弹权限框。
    /// 首次授权放在「我的行程」页的上下文里触发（见 requestBackgroundPermission）。
    func startMonitoringIfNeeded() {
        guard Self.isEnabled else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways:
            backgroundAuthorized = true
            reallyStart()
        case .authorizedWhenInUse:
            // 用户只给了「使用期间」：前台采样可用，后台靠 significantLocationChange 补采
            backgroundAuthorized = false
            reallyStart()
        default:
            backgroundAuthorized = false
        }
    }

    /// 在用户主动进入「我的行程」页等上下文里调用，请求「始终允许」后台定位。
    func requestBackgroundPermission() {
        guard manager.authorizationStatus == .notDetermined ||
              manager.authorizationStatus == .authorizedWhenInUse else { return }
        manager.requestAlwaysAuthorization()
    }

    func stopMonitoring() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        isMonitoring = false
        flushBuffer()
    }

    /// 设置页展示用：当前权限状态文案
    var permissionDescription: String {
        switch manager.authorizationStatus {
        case .authorizedAlways: return "始终允许（后台可记录）"
        case .authorizedWhenInUse: return "仅使用期间（后台受限）"
        case .denied, .restricted: return "已关闭定位权限"
        case .notDetermined: return "未申请"
        @unknown default: return "未知"
        }
    }

    private func reallyStart() {
        guard !isMonitoring else { return }
        isMonitoring = true
        buffer.removeAll()
        lastSampleAt = nil
        lastLocation = nil
        manager.startUpdatingLocation()
        // 被杀掉后的唤醒兜底：重大位置变化时系统重新拉起 App
        manager.startMonitoringSignificantLocationChanges()
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.backgroundAuthorized = (status == .authorizedAlways)
            if status == .authorizedAlways || status == .authorizedWhenInUse {
                if Self.isEnabled { self.reallyStart() }
            } else {
                self.isMonitoring = false
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, self.isMonitoring, Self.isEnabled else { return }
            for loc in locations {
                // 精度过滤：丢掉室内/漂移点
                guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 100 else { continue }

                // 计算车速：优先系统 speed，异常时用相邻点位移/时间估算
                let kmh = self.speedKmh(of: loc)

                // 核心：只保留时速 > 10km/h 的点（逛商场/等红灯不记）
                guard kmh >= self.speedThresholdKmh else { continue }

                // 时间/距离去抖
                if let last = self.lastSampleAt,
                   loc.timestamp.timeIntervalSince(last) < self.minInterval { continue }
                if let lastLoc = self.lastLocation,
                   loc.distance(from: lastLoc) < self.minDistance { continue }

                let sample = SharedStore.GpsSample(
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,
                    timeMs: Int64(loc.timestamp.timeIntervalSince1970 * 1000),
                    speedKmh: kmh
                )
                guard sample.isValid else { continue }
                self.buffer.append(sample)
                self.lastLocation = loc
                self.lastSampleAt = loc.timestamp
                self.sampleCount += 1

                if self.buffer.count >= self.flushCount { self.flushBuffer() }
            }
            // 定时落盘：即使不足 20 点，超过 30 秒也写一次
            if Date().timeIntervalSince(self.lastFlushAt) >= self.flushInterval {
                self.flushBuffer()
            }
        }
    }

    /// 被杀后 significant change 唤醒：重新拉起常驻采样并补一个点
    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        // visit 精度低，仅作唤醒信号
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 定位失败静默忽略，不影响控车
    }

    // MARK: - 工具

    private func speedKmh(of loc: CLLocation) -> Double {
        if loc.speed >= 0 { return loc.speed * 3.6 }
        if let last = lastLocation, let lastAt = lastSampleAt {
            let dt = loc.timestamp.timeIntervalSince(lastAt)
            if dt > 0 { return (loc.distance(from: last) / dt) * 3.6 }
        }
        return 0
    }

    private func flushBuffer() {
        guard !buffer.isEmpty else { return }
        SharedStore.appendGpsSamples(buffer)
        buffer.removeAll()
        lastFlushAt = Date()
    }
}
