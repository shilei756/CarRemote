import Foundation
import CoreLocation

// =============================================================
//  天气服务（1.15.7）
//  自动根据「手机当前位置」获取实时天气，驱动云端车模右上角的
//  太阳 / 乌云 / 下雨 / 下雪场景。
//
//  数据源：Open-Meteo（免费、免 key、国内可直连），返回 WMO weather_code。
//  定位：使用 CoreLocation 单次定位（requestLocation），遵循 Apple HIG——
//        在用户进入控车页的使用上下文中请求「使用期间」权限，不在启动时弹。
//  降级：定位被拒 / 网络失败 → 返回 nil，车模显示默认晴天，不影响控车。
// =============================================================

@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {

    /// 车模场景用的天气类型（与 viewer.js setWeather 的 code 一致）
    enum Kind: String {
        case clear      // 晴
        case cloudy     // 多云
        case overcast   // 阴
        case fog        // 雾（WMO 45/48）
        case rain       // 雨
        case snow       // 雪
    }

    @Published private(set) var kind: Kind? = nil
    @Published private(set) var authorized = false

    private let manager = CLLocationManager()
    /// 天气缓存：避免每次进页面都定位 + 联网（30 分钟内复用）
    private var lastFetch: Date?
    private var lastKind: Kind?
    private let cacheSeconds: TimeInterval = 30 * 60

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers // 天气只需城市级精度，省电
    }

    /// 进入控车页时调用：已授权直接取天气；未授权则请求「使用期间」权限。
    func refresh() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            authorized = true
            requestWeather()
        case .notDetermined:
            // 上下文驱动：用户已经进入控车页才请求，符合 HIG
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            authorized = false
            applyFallback()
        @unknown default:
            applyFallback()
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.authorized = true
                self.requestWeather()
            case .denied, .restricted:
                self.authorized = false
                self.applyFallback()
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor [weak self] in
            await self?.fetchWeather(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.applyFallback()
        }
    }

    // MARK: - 取天气

    private func requestWeather() {
        // 缓存有效直接复用
        if let last = lastFetch, let cached = lastKind,
           Date().timeIntervalSince(last) < cacheSeconds {
            kind = cached
            return
        }
        manager.requestLocation()
    }

    private func fetchWeather(lat: Double, lon: Double) async {
        guard var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else {
            applyFallback(); return
        }
        url.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
            URLQueryItem(name: "current", value: "weather_code"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let u = url.url else { applyFallback(); return }
        do {
            var req = URLRequest(url: u, timeoutInterval: 12)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { applyFallback(); return }
            struct WeatherResp: Decodable {
                let current: Current
                struct Current: Decodable { let weather_code: Int }
            }
            let decoded = try JSONDecoder().decode(WeatherResp.self, from: data)
            let mapped = Self.map(code: decoded.current.weather_code)
            lastKind = mapped
            lastFetch = Date()
            kind = mapped
        } catch {
            applyFallback()
        }
    }

    /// 无天气时回退晴天（车模默认展示太阳，比空白自然）
    private func applyFallback() {
        kind = .clear
    }

    /// WMO weather_code → 车模场景
    /// 0 晴；1-2 多云；3 阴；45/48 雾；51-67 雨；71-77 雪；80-82 阵雨；85-86 阵雪；95+ 雷雨(按雨)
    static func map(code: Int) -> Kind {
        switch code {
        case 0:
            return .clear
        case 1, 2:
            return .cloudy
        case 3:
            return .overcast
        case 45, 48:
            return .fog
        case 51...67, 80...82, 95...99:
            return .rain
        case 71...77, 85...86:
            return .snow
        default:
            return .clear
        }
    }
}
