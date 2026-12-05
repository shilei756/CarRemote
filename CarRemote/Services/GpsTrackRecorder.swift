import Foundation
import CoreLocation
import CarCore

// =============================================================
//  手机 GPS 兜底轨迹记录（1.17.0）
//  车联网行程没有 points 时的兜底：App 在前台、车辆点火期间采样 GPS，
//  熄火自动停止并落地为一条本地行程（SharedStore.gpsTracks）。
//  · 只申请「使用期间」权限（Info.plist 已有），不做后台常驻——省电、无审核风险。
//  · 采样间隔 5 秒 / 位移 > 8 米才记一点，避免原地抖动。
//  · 里程按相邻点 Haversine 距离累加。
// =============================================================

@MainActor
final class GpsTrackRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {

    static let shared = GpsTrackRecorder()

    @Published private(set) var isRecording = false
    @Published private(set) var pointCount = 0

    private let manager = CLLocationManager()
    private var points: [TrackPoint] = []
    private var startTime: Date?
    private var lastLocation: CLLocation?

    /// 采样阈值
    private let minInterval: TimeInterval = 5
    private let minDistance: CLLocationDistance = 8
    private var lastSampleAt: Date?
    /// 用户点火时未授权，先记下"待启动"，授权回调后自动开始
    private var pendingStart = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 8
        manager.activityType = .automotiveNavigation
    }

    /// 车辆从熄火→点火时调用（前台）。已授权则开始采样，未授权则请求权限。
    func startIfAuthorized() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            startRecording()
        case .notDetermined:
            pendingStart = true
            manager.requestWhenInUseAuthorization()
        default:
            break
        }
    }

    /// 车辆熄火时调用：停止采样并落地。
    func stopAndSave() {
        guard isRecording, let start = startTime else { return }
        manager.stopUpdatingLocation()
        isRecording = false
        pendingStart = false

        let mileage = accumulatedKm(points)
        let track = SharedStore.GpsTrack(
            startTime: Self.fmt(start),
            endTime: Self.fmt(Date()),
            startAddress: "手机记录",
            endAddress: "手机记录",
            points: points,
            mileageKm: mileage > 0 ? mileage : nil
        )
        SharedStore.appendGpsTrack(track)
        points.removeAll()
        lastLocation = nil
        startTime = nil
        pointCount = 0
    }

    private func startRecording() {
        guard !isRecording else { return }
        points.removeAll()
        lastLocation = nil
        startTime = Date()
        lastSampleAt = nil
        isRecording = true
        manager.startUpdatingLocation()
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, status == .authorizedWhenInUse || status == .authorizedAlways else { return }
            // 若用户点火时请求过授权，授权完成后自动开始采样
            if self.pendingStart {
                self.pendingStart = false
                if !self.isRecording { self.startRecording() }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, self.isRecording else { return }
            for loc in locations where loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 100 {
                if let last = self.lastSampleAt, Date().timeIntervalSince(last) < self.minInterval { continue }
                if let lastLoc = self.lastLocation, loc.distance(from: lastLoc) < self.minDistance { continue }
                let p = TrackPoint(
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,
                    timeMs: Int64(loc.timestamp.timeIntervalSince1970 * 1000),
                    speed: loc.speed >= 0 ? loc.speed * 3.6 : nil
                )
                self.points.append(p)
                self.lastLocation = loc
                self.lastSampleAt = Date()
                self.pointCount = self.points.count
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 定位失败不影响控车，静默忽略
    }

    // MARK: - 工具

    private func accumulatedKm(_ pts: [TrackPoint]) -> Double {
        guard pts.count >= 2 else { return 0 }
        var total: CLLocationDistance = 0
        for i in 1..<pts.count {
            let a = CLLocation(latitude: pts[i-1].latitude, longitude: pts[i-1].longitude)
            let b = CLLocation(latitude: pts[i].latitude, longitude: pts[i].longitude)
            total += a.distance(from: b)
        }
        return total / 1000
    }

    private static func fmt(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }
}
