import Foundation

/// 1.27 车牌系统（参照「岁岁长安」v1.37 GA36 方案）
/// 只存本机：车牌内容 + 逐车型前后牌位置微调，通过 carlocal:// 页面实时贴到 3D 车模前后保险杠。
struct CarPlateConfig: Codable, Equatable {
    enum PlateType: String, Codable, CaseIterable {
        case none
        case blue
        case green

        var title: String {
            switch self {
            case .none:  return "不显示"
            case .blue:  return "蓝牌"
            case .green: return "新能源绿牌"
            }
        }
    }

    /// 前后牌位置微调（单位：dx/dy/dz 米，sc 缩放倍数，tilt 度）
    struct TuneAxis: Codable, Equatable {
        var dx: Double = 0
        var dy: Double = 0
        var dz: Double = 0
        var sc: Double = 1
        var tilt: Double = 0
    }

    struct Tune: Codable, Equatable {
        var F = TuneAxis()
        var R = TuneAxis()
        static let `default` = Tune()
    }

    var on: Bool = true
    var type: PlateType = .blue
    var prov: String = "京"
    var num: String = "A12345"

    static let provinces = ["京","津","冀","晋","蒙","辽","吉","黑","沪","苏","浙","皖","闽","赣",
                            "鲁","豫","鄂","湘","粤","桂","琼","渝","川","贵","云","藏","陕","甘",
                            "青","宁","新"]
    /// GA36 不使用字母 I、O，避免与数字 1、0 混淆
    static let letters = ["A","B","C","D","E","F","G","H","J","K","L","M","N","P","Q","R",
                          "S","T","U","V","W","X","Y","Z"]
    static let keys = (["1","2","3","4","5","6","7","8","9","0"] + letters)

    static let didChange = Notification.Name("carremote.didChangePlate")
    static let didChangeTune = Notification.Name("carremote.didChangePlateTune")

    private static let storeKey = "carremote.plate"
    /// 1.27.1：车身坐标修正后换新前缀，避免 1.27.0 的错误偏移微调叠加到新基准上
    private static let tunePrefix = "carremote.plate.tune2."

    var maxLength: Int { type == .green ? 7 : 6 }

    /// 设置页摘要显示，例如「京·A12345」
    var displayText: String {
        let t = prov + num
        return t.count > 2 ? String(t.prefix(2)) + "·" + String(t.dropFirst(2)) : t
    }

    var summary: String {
        guard on, type != .none else { return "未显示" }
        return displayText + " · " + (type == .green ? "新能源绿牌" : "蓝牌")
    }

    /// 传给 JS 的字典（与 window.Car3D.setPlate 契约一致）
    var jsObject: [String: Any] {
        ["on": on, "type": type.rawValue, "prov": prov, "num": num]
    }

    /// 规范化：过滤非法字符、限制位数；第二位必须是字母（蓝牌/绿牌）
    func normalized() -> CarPlateConfig {
        var c = self
        c.type = type
        c.on = (on && type != .none)
        c.prov = Self.provinces.contains(prov) ? prov : "京"
        let cleaned = num.uppercased().filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "I", with: "")
            .replacingOccurrences(of: "O", with: "")
        c.num = String(cleaned.prefix(maxLength))
        return c
    }

    // 1.28.9：内存缓存，避免车模舞台每帧 body 重算时反复读 UserDefaults + JSONDecoder
    private static var memConfig: CarPlateConfig?
    private static var memTune: [String: Tune] = [:]

    static func load() -> CarPlateConfig {
        if let memConfig { return memConfig }
        let cfg: CarPlateConfig
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let decoded = try? JSONDecoder().decode(CarPlateConfig.self, from: data) {
            cfg = decoded.normalized()
        } else {
            cfg = CarPlateConfig()
        }
        memConfig = cfg
        return cfg
    }

    static func save(_ cfg: CarPlateConfig) {
        let clean = cfg.normalized()
        memConfig = clean
        if let data = try? JSONEncoder().encode(clean) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
        NotificationCenter.default.post(name: didChange, object: clean)
    }

    static func tuneKey(modelCode: String) -> String {
        tunePrefix + modelCode.lowercased().replacingOccurrences(of: ".glb", with: "")
    }

    static func loadTune(modelCode: String) -> Tune {
        let key = tuneKey(modelCode: modelCode)
        if let cached = memTune[key] { return cached }
        let t: Tune
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(Tune.self, from: data) {
            t = decoded
        } else {
            t = .default
        }
        memTune[key] = t
        return t
    }

    static func saveTune(_ tune: Tune, modelCode: String) {
        let key = tuneKey(modelCode: modelCode)
        memTune[key] = tune
        if let data = try? JSONEncoder().encode(tune) {
            UserDefaults.standard.set(data, forKey: key)
        }
        NotificationCenter.default.post(name: didChangeTune, object: tune)
    }

    /// 编码为 JS 可直接使用的对象字面量
    static func jsTune(_ tune: Tune) -> String {
        func axis(_ a: TuneAxis) -> String {
            "{\"dx\":\(a.dx),\"dy\":\(a.dy),\"dz\":\(a.dz),\"sc\":\(a.sc),\"tilt\":\(a.tilt)}"
        }
        return "{\"F\":\(axis(tune.F)),\"R\":\(axis(tune.R))}"
    }
}
