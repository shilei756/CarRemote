import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif

// MARK: - 本地设置

/// 仪表盘车型外观（与网页版 CAR_MODELS 一一对应：侧视大图 + 俯视小图 + 油箱容积）
public enum CarModelStyle: String, Codable, CaseIterable, Sendable {
    case yidong = "yidong"                  // 逸动PLUS
    case yidongWhite = "yidong_white"       // 逸动PLUS 白色
    case yidong3 = "yidong3"                // 三代逸动 / 逸达
    case univ = "univ"                      // UNI-V
    case cs75 = "cs75"                      // CS75PLUS
    case univK = "univ_k"                   // UNI-K
    case cs7520 = "cs75_20"                 // CS75 20款
    case cs75Black = "cs75_black"            // CS75PLUS 黑色
    // 1.11.5：车型卡片覆盖「我的爱车」全部车模，个是个的、每款用自己的 GLB + 内饰
    case shenlanSl03 = "shenlan_sl03"       // 深蓝 SL03（c236）
    case univPhev = "univ_phev"             // UNI-V 智电 iDD（c281phev）
    case yidaPhev = "yida_phev"             // 逸达 iDD（c589phev）
    case unit = "unit"                      // UNI-T（s202）
    case cs55 = "cs55"                      // CS55PLUS（s203）
    case cs55Phev = "cs55_phev"             // CS55PLUS 智电 iDD（s203phev）
    case cs75Mca = "cs75_mca"               // CS75PLUS 改款（s311mca）
    case cs75Mca1Phev = "cs75_mca1_phev"    // CS75PLUS 三代 iDD（s311mca1phev）
    case cs75Phev = "cs75_phev"             // CS75PLUS iDD（s311phev）

    /// 车型 → 官方 GLB 车模映射（每款车对应自己独立的模型与内饰）。
    public static let glbModelNames: [CarModelStyle: String] = [
        .univ: "c281",          // UNI-V → C281 官方 GLB（门/窗/尾门/天窗/车轮全联动）
        .yidong3: "c589",       // 三代逸动 → C589 官方 GLB
        .cs75: "s311",          // CS75PLUS → S311 二代官方 GLB
        .cs75Black: "s311",     // CS75PLUS 黑色（同 S311 车身）
        .cs7520: "s311",        // CS75 20款（暂以二代模顶替）
        .univK: "cd569",        // UNI-K → CD569 官方 GLB
        .shenlanSl03: "c236",   // 深蓝 SL03 → C236
        .univPhev: "c281phev",  // UNI-V 智电 iDD → C281_P
        .yidaPhev: "c589phev",  // 逸达 iDD → C589_P
        .unit: "s202",          // UNI-T → S202
        .cs55: "s203",          // CS55PLUS → S203
        .cs55Phev: "s203phev",  // CS55PLUS 智电 → S203_P
        .cs75Mca: "s311mca",    // CS75PLUS 改款 → S311MCA
        .cs75Mca1Phev: "s311mca1phev", // CS75PLUS 三代 iDD → S311_P
        .cs75Phev: "s311phev"   // CS75PLUS iDD → S311_PHEV
    ]

    /// 展示名（网页版 CAR_MODELS.name）
    public var displayName: String {
        switch self {
        case .yidong: return "逸动PLUS"
        case .yidongWhite: return "逸动PLUS 白色"
        case .yidong3: return "三代逸动"
        case .univ: return "UNI-V"
        case .cs75: return "CS75PLUS"
        case .univK: return "UNI-K"
        case .cs7520: return "CS75 20款"
        case .cs75Black: return "CS75 黑色"
        case .shenlanSl03: return "深蓝 SL03"
        case .univPhev: return "UNI-V 智电 iDD"
        case .yidaPhev: return "逸达 iDD"
        case .unit: return "UNI-T"
        case .cs55: return "CS55PLUS"
        case .cs55Phev: return "CS55PLUS 智电"
        case .cs75Mca: return "CS75PLUS 改款"
        case .cs75Mca1Phev: return "CS75PLUS 三代 iDD"
        case .cs75Phev: return "CS75PLUS iDD"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .yidong, .yidongWhite, .yidong3, .yidaPhev: return "car"
        case .univ, .univPhev, .shenlanSl03: return "car.rear"
        case .cs75, .cs75Black, .univK, .cs7520, .cs75Mca, .cs75Mca1Phev, .cs75Phev, .cs55, .cs55Phev, .unit: return "car.front"
        }
    }

    /// 侧视大图资源名（网页版 /static/img/*_side.png）
    public var sideImageName: String {
        switch self {
        case .yidong: return "car_yidong"
        case .yidongWhite: return "car_yidong_white"
        case .yidong3: return "car_yidong3"
        case .univ: return "car_univ"
        case .cs75: return "car_cs75plus"
        case .univK: return "car_univ_k"
        case .cs7520: return "car_cs75_20"
        case .cs75Black: return "car_cs75_black"
        // 以下车型无独立 2D 图（正式版已不用 2D 贴图），复用最接近的现有图占位
        case .shenlanSl03: return "car_univ"
        case .univPhev: return "car_univ"
        case .yidaPhev: return "car_yidong3"
        case .unit: return "car_univ_k"
        case .cs55: return "car_cs75plus"
        case .cs55Phev: return "car_cs75plus"
        case .cs75Mca: return "car_cs75plus"
        case .cs75Mca1Phev: return "car_cs75plus"
        case .cs75Phev: return "car_cs75plus"
        }
    }

    /// 俯视小图资源名（网页版 /static/img/*_top.png，车况卡右侧）
    public var topImageName: String {
        switch self {
        case .yidong: return "car_top_yidong"
        case .yidongWhite: return "car_top_yidong_white"
        case .yidong3: return "car_top_yidong3"
        case .univ: return "car_top_univ"
        case .cs75: return "car_top_cs75plus"
        case .univK: return "car_top_univ_k"
        case .cs7520: return "car_top_cs75_20"
        case .cs75Black: return "car_top_cs75_black"
        case .shenlanSl03: return "car_top_univ"
        case .univPhev: return "car_top_univ"
        case .yidaPhev: return "car_top_yidong3"
        case .unit: return "car_top_univ_k"
        case .cs55: return "car_top_cs75plus"
        case .cs55Phev: return "car_top_cs75plus"
        case .cs75Mca: return "car_top_cs75plus"
        case .cs75Mca1Phev: return "car_top_cs75plus"
        case .cs75Phev: return "car_top_cs75plus"
        }
    }

    /// 是否有内置官方 3D 车模（.rk 全件模或「我的爱车」GLB 官方模）
    public var has3DModel: Bool {
        guard #available(iOS 15.0, *) else { return false }
        return model3DName != nil
    }

    /// 3D 车模资源名（全部为「我的爱车」GLB 官方模，GLBCarModelLoader 解析，
    /// 门窗/尾门/天窗/车轮联动）：
    ///   - "c211_gray.glb" → c211 车模 + 灰漆变体（网页版 #C6C6C6 加深一档）
    ///   - 其余按 glbModelNames 映射
    public var model3DName: String? {
        switch self {
        case .yidong: return "c211_gray.glb"   // 逸动PLUS · 深空灰（1.5.1 用户指定：替换旧 .rk 全件模）
        case .yidongWhite: return "c211.glb"   // 逸动PLUS · 白色款
        default:
            guard let glb = Self.glbModelNames[self] else { return nil }
            return "\(glb).glb"
        }
    }

    /// 座舱（车内第一视角）使用的 3D 模型。
    ///
    /// 1.6.0：按「内饰建模完整度」分流。c211 / s311 的 `Int_P` 有 15+ 个分件网格
    /// （座椅、仪表台、门内板、顶棚都是独立几何）；而 c281(UNI-V) / c589(三代逸动)
    /// 的 `Int_P` 只有 5 个贴图面片，缺门板与侧壁，切进车内两侧会透出背景，
    /// 即用户反馈的「座舱建模不完整」。无 3D 车模的车型同理。
    /// 这三类统一改用白逸动（`c211.glb`，也就是 .yidongWhite）的完整座舱渲染，
    /// 车外仍显示各车型自己的车模/车图，互不影响。
    public var cockpitModelName: String {
        #if CAKOCHE
        // CAKOCHE 维持旧的「借白逸动完整座舱」逻辑不动（新增 case 走 default）。
        switch self {
        case .univ, .yidong3, .univK:
            return "c211.glb"
        default:
            return model3DName ?? "c211.glb"
        }
        #else
        // 1.11.3「个是个的」：每款 GLB 的 Int_P 子树都自带完整分件内饰
        //（门板 Tex_Door_Int / 仪表台 Tex_IP_Int / 顶棚 Tex_Roof_Int / 座椅 Tex_Seat_Int），
        // 所以座舱直接用车型自己的 3D 车模、只把相机坐进去即可，
        // 而不是全车型统一换成白逸动 c211（那样会丢掉 UNI-V/三代逸动各自的内饰，
        // 也是「进不去座舱」的根因）。无 3D 车模的车型仍回退白逸动。
        return model3DName ?? "c211.glb"
        #endif
    }

    /// 油箱容积 L（网页版 CAR_MODELS.tank：切换车型时联动油量百分比）
    public var tankCapacityL: Double {
        switch self {
        case .yidong, .yidongWhite, .yidong3, .yidaPhev: return 53
        case .univ, .univPhev, .shenlanSl03: return 51
        case .cs75, .cs75Black, .cs7520, .cs75Mca, .cs75Mca1Phev, .cs75Phev, .cs55, .cs55Phev: return 58
        case .univK, .unit: return 56
        }
    }

    /// 小组件按钮默认配置（闪灯/开锁/闭锁/鸣笛/寻车）
    public static let defaultWidgetCommands: [String] = [
        CarCommand.flashLight.rawValue,
        CarCommand.unlockDoor.rawValue,
        CarCommand.lockDoor.rawValue,
        CarCommand.whistle.rawValue,
        CarCommand.remoteSearchCar.rawValue
    ]

    /// 1.11.1：车架号系列码 → 正式版车型外观（自动识别）。
    /// 复刻网页版 detectModelKey：归一化 → 折算 GLB id → 反查有 3D 的车型。
    /// 正式版只有 8 款外观，映射粒度较粗：新能/iDD 并入对应燃油款显示。
    public static func from(seriesCode: String?) -> CarModelStyle? {
        guard let sc = seriesCode, !sc.isEmpty else { return nil }
        let raw = sc.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let cands = [
            raw.replacingOccurrences(of: "-", with: "_"),
            raw.replacingOccurrences(of: "[_-]", with: "", options: .regularExpression),
            raw.split(separator: "-").first.map(String.init) ?? "",
            raw
        ]
        // seriesCode 前缀 → GLB id（与 Gallery 命名一致）
        let glbID: String? = {
            if cands.contains(where: { $0.hasPrefix("c211") }) { return "c211" }
            if cands.contains(where: { $0.hasPrefix("c281") }) { return "c281" }
            if cands.contains(where: { $0.hasPrefix("c589") }) { return "c589" }
            if cands.contains(where: { $0.hasPrefix("s311mca") }) { return "s311" }
            if cands.contains(where: { $0.hasPrefix("s311") }) { return "s311" }
            if cands.contains(where: { $0.hasPrefix("cd569") }) { return "cd569" }
            if cands.contains(where: { $0.hasPrefix("s203") }) { return "s203" }
            if cands.contains(where: { $0.hasPrefix("s202") }) { return "s202" }
            if cands.contains(where: { $0.hasPrefix("c236") }) { return "c236" }
            return nil
        }()
        guard let id = glbID else { return nil }
        switch id {
        case "c211": return .yidongWhite          // 逸动 PLUS（白，完整座舱）
        case "c236": return .shenlanSl03          // 深蓝 SL03
        case "c281": return .univ                 // UNI-V
        case "c589": return .yidong3              // 三代逸动 / 逸达
        case "cd569": return .univK               // UNI-K
        case "s202": return .unit                 // UNI-T
        case "s203": return .cs55                 // CS55PLUS
        case "s311": return .cs75                 // CS75 PLUS
        default: return nil
        }
    }
}

/// App 主题（与网页版夜间模式对应）
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case light = "浅色"
    case dark = "夜间"
}

/// 神兽主题（网页版 MYTH_THEMES：整套界面换装，白名单授权用户可用）
/// 配色与网页版 html.glass.myth-* CSS 变量一一对应
public enum MythTheme: String, Codable, CaseIterable, Sendable {
    case qinglong = "qinglong"
    case zhuque = "zhuque"
    case qilin = "qilin"
    case baihu = "baihu"
    // 1.11.2 正式版：QQ 式酷炫全局主题（所有用户可用，不受神兽白名单限制）
    case neon = "neon"          // 霓虹科技（第一款，电光青×品红）
    case aurora = "aurora"      // 极光流光（极光绿×青蓝）
    case cyber = "cyber"        // 赛博机甲（橙红×琥珀）
    case comic = "comic"        // 1.14.6 漫画主题（亮黄网点×粗黑描边×漫画红，全局含 3D 车模）

    /// 是否深色科技主题（深色底 + 深色卡片 + 深色系统控件）
    public var isDark: Bool {
        switch self {
        case .neon, .aurora, .cyber: return true
        default: return false
        }
    }

    /// 是否 1.11.2 新增的科技主题（与神兽水墨主题区分：无图腾、走科技光效）
    public var isTech: Bool {
        switch self {
        case .neon, .aurora, .cyber: return true
        default: return false
        }
    }

    /// 是否 1.14.6 漫画主题（走专属网点背景 + 粗黑描边 + 车模卡通化）
    public var isComic: Bool { self == .comic }

    /// 名称（网页版 name）
    public var name: String {
        switch self {
        case .qinglong: return "青龙"
        case .zhuque: return "朱雀"
        case .qilin: return "麒麟"
        case .baihu: return "白虎"
        case .neon: return "霓虹科技"
        case .aurora: return "极光流光"
        case .cyber: return "赛博机甲"
        case .comic: return "漫画"
        }
    }

    /// 副标题（网页版 sub）
    public var subtitle: String {
        switch self {
        case .qinglong: return "苍岚·青碧鎏金"
        case .zhuque: return "丹霞·赤金羽焰"
        case .qilin: return "鎏金·瑞兽献祥"
        case .baihu: return "玄墨·银霜"
        case .neon: return "电光·赛博霓虹"
        case .aurora: return "流光·极光幻境"
        case .cyber: return "机甲·琥珀动能"
        case .comic: return "热血·黑白漫画家"
        }
    }

    /// 描述（网页版 desc）
    public var desc: String {
        switch self {
        case .qinglong: return "青碧山水为底、鎏金为纹，按键与图标染青碧色，寓意东方青龙守行"
        case .zhuque: return "赤霞羽焰为底、丹金为纹，按键与图标染朱赤色，寓意南方朱雀护佑"
        case .qilin: return "鎏金祥云为底、琥珀为纹，按键与图标染鎏金色，寓意金麒麟踏云献瑞"
        case .baihu: return "玄铁墨灰为底、水墨为纹，按键与图标染墨灰色，寓意西方白虎镇煞辟邪"
        case .neon: return "深空为底、电光青与品红霓虹为纹，按键图标与底栏整体发光，赛博科技拉满"
        case .aurora: return "极夜为底、极光绿与青蓝流转为纹，按键图标与底栏随极光一起流动"
        case .cyber: return "碳黑为底、橙红与琥珀机甲为纹，按键图标与底栏染上机械动能质感"
        case .comic: return "亮黄网点为底、粗黑描边与漫画红为纹，整个界面连 3D 车模都变成热血漫画风"
        }
    }

    /// 主色（--myth-main）
    public var mainHex: UInt {
        switch self {
        case .qinglong: return 0x0d9488
        case .zhuque: return 0xdc2626
        case .qilin: return 0xb8860b
        case .baihu: return 0x4a4f57
        case .neon: return 0x00e5ff
        case .aurora: return 0x34d8a0
        case .cyber: return 0xff5a1f
        case .comic: return 0xe63329       // 漫画红（主色）
        }
    }

    /// 深色（--myth-deep）
    public var deepHex: UInt {
        switch self {
        case .qinglong: return 0x115e59
        case .zhuque: return 0x991b1b
        case .qilin: return 0x7a5a06
        case .baihu: return 0x23272e
        case .neon: return 0x0a0e27
        case .aurora: return 0x0b2a2a
        case .cyber: return 0x1a1d24
        case .comic: return 0x1a1a1a       // 漫画黑（深色）
        }
    }

    /// 鎏金 / 辅色（--myth-gold）
    public var goldHex: UInt {
        switch self {
        case .qinglong: return 0xb8860b
        case .zhuque: return 0xd97706
        case .qilin: return 0xe3b23c
        case .baihu: return 0x8a8f98
        case .neon: return 0xff2e97
        case .aurora: return 0x4fa8ff
        case .cyber: return 0xffb020
        case .comic: return 0xffc800       // 漫画黄（辅色）
        }
    }

    /// 背景底色（--bg0）
    public var bgHex: UInt {
        switch self {
        case .qinglong: return 0xe6f2ee
        case .zhuque: return 0xf9ede6
        case .qilin: return 0xfdf8ec
        case .baihu: return 0xececee
        case .neon: return 0x070b14
        case .aurora: return 0x08161c
        case .cyber: return 0x0d0f14
        case .comic: return 0xfff6cc       // 漫画纸黄底
        }
    }

    /// 正文色（--txt）
    public var txtHex: UInt {
        switch self {
        case .qinglong: return 0x12352c
        case .zhuque: return 0x3d1a10
        case .qilin: return 0x3a2a08
        case .baihu: return 0x23262b
        case .neon: return 0xe8f6ff
        case .aurora: return 0xe4fff6
        case .cyber: return 0xf5f0e8
        case .comic: return 0x1a1a1a       // 漫画黑字
        }
    }

    /// 次级文字（--muted）
    public var mutedHex: UInt {
        switch self {
        case .qinglong: return 0x3d6459
        case .zhuque: return 0x7c4a38
        case .qilin: return 0x7a5a1e
        case .baihu: return 0x4c5058
        case .neon: return 0x8fa3bf
        case .aurora: return 0x86b3a8
        case .cyber: return 0xa89e90
        case .comic: return 0x4a4a4a
        }
    }

    /// 弱文字（--faint）
    public var faintHex: UInt {
        switch self {
        case .qinglong: return 0x6d9188
        case .zhuque: return 0xa5705e
        case .qilin: return 0xa8834a
        case .baihu: return 0x9a9da4
        case .neon: return 0x5a6e8a
        case .aurora: return 0x557f79
        case .cyber: return 0x6e665c
        case .comic: return 0x777777
        }
    }

    /// 图腾插画资源名（网页版 /static/vendor/myth/{key}.webp）
    public var imageName: String { "myth_\(rawValue)" }

    /// 预览渐变四色（网页版 openMythPage 的 grad）
    public var previewHexes: [UInt] {
        switch self {
        case .qinglong: return [0xeef7f3, 0x9ed8c8, 0x0d9488, 0xb8860b]
        case .zhuque: return [0xfdf3ec, 0xf5b891, 0xdc2626, 0xd97706]
        case .qilin: return [0xfdf6e6, 0xf0d896, 0xb8860b, 0x7a5a06]
        case .baihu: return [0xf4f8fd, 0xc3d2e6, 0x5b6b83, 0x2b3949]
        case .neon: return [0x070b14, 0x0a0e27, 0x00e5ff, 0xff2e97]
        case .aurora: return [0x08161c, 0x0b2a2a, 0x34d8a0, 0x4fa8ff]
        case .cyber: return [0x0d0f14, 0x1a1d24, 0xff5a1f, 0xffb020]
        case .comic: return [0xfff6cc, 0xffe066, 0xe63329, 0x1a1a1a]
        }
    }
}

/// App 本地设置（防误触、语音命令开关、车型外观、圈子资料）
public struct AppSettings: Codable, Equatable, Sendable {
    public var confirmGateCommands: Set<String>
    public var siriEnabledCommands: Set<String>
    /// Siri / 快捷指令总开关（重新设计后：一个总闸替代逐条开关）
    public var siriMasterEnabled: Bool
    public var carModelStyle: CarModelStyle
    public var clubNick: String
    public var clubAvatar: String
    /// 桌面小组件的 5 个控车按钮（CarCommand.rawValue，按槽位顺序）
    public var widgetCommands: [String]
    /// 首页「快捷控车」4 个按钮的顺序（CarCommand.rawValue，自定义布局）
    public var quickCommands: [String]
    /// 首页「更多控车」指令的顺序
    public var moreCommands: [String]
    /// 首页「更多功能」磁贴的顺序（MoreTool.rawValue）
    public var moreTools: [String]
    /// 被隐藏（屏蔽）的项：不在主界面显示。键为对应 rawValue，三类互不相通。
    public var hiddenQuickCommands: Set<String>
    public var hiddenMoreCommands: Set<String>
    public var hiddenTools: Set<String>
    /// 油箱总容量（升），用于油量百分比/进度条
    public var tankCapacityL: Double
    /// 控车页 3D 车模总开关（逸动PLUS 2022 官方车模；关闭后显示 2D 车图）。
    /// 默认开启；若设备上 3D 渲染异常，可在此一键回退。
    public var car3DEnabled: Bool
    /// 界面整体缩放比例（#7 界面大小）：1.0 = 原始大小，<1 等比缩小以一页显示更多
    public var uiScale: Double
    /// 车辆异常持续提醒（门未锁/窗未关等持续 10 分钟后本地通知）。默认关闭，用户主动开启
    public var vehicleAlertEnabled: Bool
    /// 1.10.0 桌面小组件防误触总开关（默认关，关闭时小组件仍是一键直接执行）。
    /// 开启后，小组件上的高危指令（开锁/闭锁/一键闭锁/点火/熄火）需在 8 秒内
    /// 再点一次同一按钮才真正下发；第一次点按只写待确认状态并提示「再点一次确认」。
    public var widgetGuardEnabled: Bool
    /// 1.14.2 车况贴片紧凑：更新时间齐平到空调温度行，压缩贴片高度（默认开）
    public var compactStatusCard: Bool
    /// 1.14.3 按键独立化：被拆成独立液态玻璃个体的指令（CarCommand.rawValue 集合）。
    /// 集合内的按键各自一块玻璃，集合外的保持贴片化；默认全部拆开。
    public var detachedCommands: Set<String>
    /// 1.14.2 主页显示空调「新版/官方」切换（默认关，改到「我的」里选）
    public var showACModeOnHome: Bool
    /// 1.34.0 触控震动反馈总开关（默认开，「我的」里可关）
    public var hapticsEnabled: Bool
    /// 1.34.0 触控震动强度：0.35 轻 / 0.70 标准 / 1.00 强
    public var hapticsIntensity: Double
    /// 1.35.0 语音播报总开关（默认开，「我的」里可一键静音全部播报）
    public var voiceEnabled: Bool
    /// 1.35.0 开屏首次汇报语音（默认开，关掉后仍显示文字气泡）
    public var openingVoiceEnabled: Bool
    /// 1.35.0 控车指令语音播报（默认开，含执行中/成功/失败）
    public var commandVoiceEnabled: Bool
    /// 1.35.0 其他提示语音（默认开，含刷新车况、车牌、车皮、卡密等）
    public var otherVoiceEnabled: Bool
    /// 1.35.0 春节装扮手动预览（默认关，仅用于节前在真机查看春节小羊；自动换装仍严格按除夕~初七）
    public var springPreviewEnabled: Bool

    /// 某指令是否已拆为独立玻璃个体
    public func isCommandDetached(_ command: CarCommand) -> Bool {
        detachedCommands.contains(command.rawValue)
    }

    private enum CodingKeys: String, CodingKey {
        case confirmGateCommands, siriEnabledCommands, siriMasterEnabled,
             carModelStyle, clubNick, clubAvatar, widgetCommands,
             quickCommands, moreCommands, moreTools,
             hiddenQuickCommands, hiddenMoreCommands, hiddenTools,
             tankCapacityL, car3DEnabled, uiScale, vehicleAlertEnabled,
             widgetGuardEnabled, compactStatusCard, detachedCommands,
             showACModeOnHome, hapticsEnabled, hapticsIntensity,
             voiceEnabled, openingVoiceEnabled, commandVoiceEnabled, otherVoiceEnabled,
             springPreviewEnabled
    }

    public init(confirmGateCommands: Set<String>,
                siriEnabledCommands: Set<String>,
                siriMasterEnabled: Bool = true,
                carModelStyle: CarModelStyle,
                clubNick: String,
                clubAvatar: String,
                widgetCommands: [String] = CarModelStyle.defaultWidgetCommands,
                quickCommands: [String] = CarCommand.primaryCommands.map { $0.rawValue },
                moreCommands: [String] = CarCommand.extraCommands.map { $0.rawValue },
                moreTools: [String] = MoreTool.defaultOrder.map { $0.rawValue },
                hiddenQuickCommands: Set<String> = [],
                hiddenMoreCommands: Set<String> = [],
                hiddenTools: Set<String> = [],
                tankCapacityL: Double = 50,
                car3DEnabled: Bool = true,
                uiScale: Double = 1.0,
                vehicleAlertEnabled: Bool = false,
                widgetGuardEnabled: Bool = false,
                compactStatusCard: Bool = true,
                detachedCommands: Set<String>? = nil,
                showACModeOnHome: Bool = false,
                hapticsEnabled: Bool = true,
                hapticsIntensity: Double = 0.70,
                voiceEnabled: Bool = true,
                openingVoiceEnabled: Bool = true,
                commandVoiceEnabled: Bool = true,
                otherVoiceEnabled: Bool = true,
                springPreviewEnabled: Bool = false) {
        self.confirmGateCommands = confirmGateCommands
        self.siriEnabledCommands = siriEnabledCommands
        self.siriMasterEnabled = siriMasterEnabled
        self.carModelStyle = carModelStyle
        self.clubNick = clubNick
        self.clubAvatar = clubAvatar
        self.widgetCommands = widgetCommands
        self.quickCommands = quickCommands
        self.moreCommands = moreCommands
        self.moreTools = moreTools
        self.hiddenQuickCommands = hiddenQuickCommands
        self.hiddenMoreCommands = hiddenMoreCommands
        self.hiddenTools = hiddenTools
        self.tankCapacityL = tankCapacityL
        self.car3DEnabled = car3DEnabled
        self.uiScale = uiScale
        self.vehicleAlertEnabled = vehicleAlertEnabled
        self.widgetGuardEnabled = widgetGuardEnabled
        self.compactStatusCard = compactStatusCard
        self.detachedCommands = detachedCommands ?? Set(CarCommand.allCases.map { $0.rawValue })
        self.showACModeOnHome = showACModeOnHome
        self.hapticsEnabled = hapticsEnabled
        self.hapticsIntensity = hapticsIntensity
        self.voiceEnabled = voiceEnabled
        self.openingVoiceEnabled = openingVoiceEnabled
        self.commandVoiceEnabled = commandVoiceEnabled
        self.otherVoiceEnabled = otherVoiceEnabled
        self.springPreviewEnabled = springPreviewEnabled
    }

    /// 旧数据兼容解码：新增字段缺省时给默认值，避免老用户设置丢失
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        confirmGateCommands = try container.decodeIfPresent(Set<String>.self, forKey: .confirmGateCommands) ?? []
        siriEnabledCommands = try container.decodeIfPresent(Set<String>.self, forKey: .siriEnabledCommands)
            ?? Set(CarCommand.allCases.map { $0.rawValue })
        siriMasterEnabled = try container.decodeIfPresent(Bool.self, forKey: .siriMasterEnabled) ?? true
        // 车型按 String 解码 + 旧值迁移：1.5.1 删除了 12 个「车模库」独立车型 case，
        // 老用户若存过 c211/c281/c589/s311 等旧值，迁移到对应的现有车型，避免解码失败丢整套设置
        let styleRaw = try container.decodeIfPresent(String.self, forKey: .carModelStyle) ?? ""
        let migratedStyles = ["c211": CarModelStyle.yidong, "c281": .univ,
                              "c589": .yidong3, "s311": .cs75]
        carModelStyle = CarModelStyle(rawValue: styleRaw) ?? migratedStyles[styleRaw] ?? .yidong
        clubNick = try container.decodeIfPresent(String.self, forKey: .clubNick) ?? ""
        clubAvatar = try container.decodeIfPresent(String.self, forKey: .clubAvatar) ?? ""
        widgetCommands = try container.decodeIfPresent([String].self, forKey: .widgetCommands)
            ?? CarModelStyle.defaultWidgetCommands
        quickCommands = try container.decodeIfPresent([String].self, forKey: .quickCommands)
            ?? CarCommand.primaryCommands.map { $0.rawValue }
        moreCommands = try container.decodeIfPresent([String].self, forKey: .moreCommands)
            ?? CarCommand.extraCommands.map { $0.rawValue }
        moreTools = try container.decodeIfPresent([String].self, forKey: .moreTools)
            ?? MoreTool.defaultOrder.map { $0.rawValue }
        hiddenQuickCommands = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenQuickCommands) ?? []
        hiddenMoreCommands = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenMoreCommands) ?? []
        hiddenTools = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenTools) ?? []
        tankCapacityL = try container.decodeIfPresent(Double.self, forKey: .tankCapacityL) ?? 50
        car3DEnabled = try container.decodeIfPresent(Bool.self, forKey: .car3DEnabled) ?? true
        uiScale = try container.decodeIfPresent(Double.self, forKey: .uiScale) ?? 1.0
        vehicleAlertEnabled = try container.decodeIfPresent(Bool.self, forKey: .vehicleAlertEnabled) ?? false
        widgetGuardEnabled = try container.decodeIfPresent(Bool.self, forKey: .widgetGuardEnabled) ?? false
        // 1.14.3 布局开关：老用户升级后默认启用新布局（紧凑贴片 + 全部按键独立玻璃 + 隐藏主页空调切换）
        compactStatusCard = try container.decodeIfPresent(Bool.self, forKey: .compactStatusCard) ?? true
        detachedCommands = try container.decodeIfPresent(Set<String>.self, forKey: .detachedCommands)
            ?? Set(CarCommand.allCases.map { $0.rawValue })
        showACModeOnHome = try container.decodeIfPresent(Bool.self, forKey: .showACModeOnHome) ?? false
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        hapticsIntensity = try container.decodeIfPresent(Double.self, forKey: .hapticsIntensity) ?? 0.70
        voiceEnabled = try container.decodeIfPresent(Bool.self, forKey: .voiceEnabled) ?? true
        openingVoiceEnabled = try container.decodeIfPresent(Bool.self, forKey: .openingVoiceEnabled) ?? true
        commandVoiceEnabled = try container.decodeIfPresent(Bool.self, forKey: .commandVoiceEnabled) ?? true
        otherVoiceEnabled = try container.decodeIfPresent(Bool.self, forKey: .otherVoiceEnabled) ?? true
        springPreviewEnabled = try container.decodeIfPresent(Bool.self, forKey: .springPreviewEnabled) ?? false
    }

    // MARK: 自定义顺序的解析（含补齐/过滤非法值，保证渲染永远有内容）

    /// 快捷控车按钮（按自定义顺序，缺省/非法回收为默认集合）
    /// 1.10.0 迁移：老版本持久化的快捷栏只有 4 个命令，升级后自动把
    ///「一键闭锁」插到「开锁 / 闭锁」之间；用户主动隐藏过则不强行加回。
    public var orderedQuickCommands: [CarCommand] {
        let parsed = quickCommands.compactMap { CarCommand(rawValue: $0) }
        var unique = parsed.reduce(into: [CarCommand]()) { result, cmd in
            if !result.contains(cmd) { result.append(cmd) }
        }
        if unique.isEmpty { return CarCommand.primaryCommands }
        if !unique.contains(.oneKeyLock),
           !hiddenQuickCommands.contains(CarCommand.oneKeyLock.rawValue) {
            let insertAt = unique.firstIndex(of: .lockDoor) ?? unique.count
            unique.insert(.oneKeyLock, at: insertAt)
        }
        return unique
    }

    /// 更多控车指令（按自定义顺序）
    public var orderedMoreCommands: [CarCommand] {
        let parsed = moreCommands.compactMap { CarCommand(rawValue: $0) }
        let unique = parsed.reduce(into: [CarCommand]()) { result, cmd in
            if !result.contains(cmd) { result.append(cmd) }
        }
        return unique.isEmpty ? CarCommand.extraCommands : unique
    }

    /// 更多功能磁贴（按自定义顺序，只保留可见项）
    public var orderedMoreTools: [MoreTool] {
        let parsed = moreTools.compactMap { MoreTool(rawValue: $0) }
        let unique = parsed.reduce(into: [MoreTool]()) { result, tool in
            if !result.contains(tool) { result.append(tool) }
        }
        // 补齐缺失项（新增磁贴后老用户也能看到）
        var merged = unique
        for tool in MoreTool.defaultOrder where !merged.contains(tool) {
            merged.append(tool)
        }
        return merged
    }

    /// 快捷控车按钮（已剔除被隐藏项，仅用于主界面渲染）
    public var visibleQuickCommands: [CarCommand] {
        orderedQuickCommands.filter { !hiddenQuickCommands.contains($0.rawValue) }
    }

    /// 更多控车指令（已剔除被隐藏项，仅用于主界面渲染）
    public var visibleMoreCommands: [CarCommand] {
        orderedMoreCommands.filter { !hiddenMoreCommands.contains($0.rawValue) }
    }

    /// 更多功能磁贴（已剔除被隐藏项，仅用于主界面渲染）
    public var visibleMoreTools: [MoreTool] {
        orderedMoreTools.filter { !hiddenTools.contains($0.rawValue) }
    }

    public static let `default` = AppSettings(
        confirmGateCommands: ["UnLockDoor", "LockDoor", "OpenEngine", "CloseEngine"],
        siriEnabledCommands: Set(CarCommand.allCases.map { $0.rawValue }),
        siriMasterEnabled: true,
        carModelStyle: .yidong,
        clubNick: "",
        clubAvatar: ""
    )

    public func needsConfirm(command: CarCommand) -> Bool {
        // 1.7.0 一键闭锁是 LockDoor + CloseWindow 的组合：网页版
        // confirmGateNeed('LockDoor') || confirmGateNeed('CloseWindow')，
        // 两条任一需要确认就先弹一次确认，避免拆开后漏掉防误触。
        if command == .oneKeyLock {
            return confirmGateCommands.contains(CarCommand.lockDoor.rawValue)
                || confirmGateCommands.contains(CarCommand.closeWindow.rawValue)
        }
        return confirmGateCommands.contains(command.rawValue)
    }

    public func siriAllows(command: CarCommand) -> Bool {
        siriMasterEnabled && siriEnabledCommands.contains(command.rawValue)
    }

    public mutating func toggleConfirm(command: CarCommand) {
        if confirmGateCommands.contains(command.rawValue) {
            confirmGateCommands.remove(command.rawValue)
        } else {
            confirmGateCommands.insert(command.rawValue)
        }
    }

    public mutating func toggleSiri(command: CarCommand) {
        if siriEnabledCommands.contains(command.rawValue) {
            siriEnabledCommands.remove(command.rawValue)
        } else {
            siriEnabledCommands.insert(command.rawValue)
        }
    }

    // MARK: 屏蔽（隐藏）开关：被隐藏项不在主界面显示

    public mutating func toggleHiddenQuick(command: CarCommand) {
        if hiddenQuickCommands.contains(command.rawValue) {
            hiddenQuickCommands.remove(command.rawValue)
        } else {
            hiddenQuickCommands.insert(command.rawValue)
        }
    }

    public mutating func toggleHiddenMore(command: CarCommand) {
        if hiddenMoreCommands.contains(command.rawValue) {
            hiddenMoreCommands.remove(command.rawValue)
        } else {
            hiddenMoreCommands.insert(command.rawValue)
        }
    }

    public mutating func toggleHiddenTool(tool: MoreTool) {
        if hiddenTools.contains(tool.rawValue) {
            hiddenTools.remove(tool.rawValue)
        } else {
            hiddenTools.insert(tool.rawValue)
        }
    }

    /// 一键恢复全部显示（清除所有隐藏项，配合「恢复默认」使用）
    public mutating func showAllFeatures() {
        hiddenQuickCommands.removeAll()
        hiddenMoreCommands.removeAll()
        hiddenTools.removeAll()
    }
}

// MARK: - 车况快照（供小组件离线展示）

public struct StatusSnapshot: Codable, Equatable, Sendable {
    public var carName: String
    public var remainingRangeKm: Double?
    public var fuelLeftLiters: Double?
    public var totalOdometerKm: Double?
    public var batteryVoltage: Double?
    public var vehicleTempC: Double?
    public var acTempC: Double?
    public var doorUnlocked: Bool
    public var windowOpen: Bool
    public var sunroofOpen: Bool
    public var engineRunning: Bool
    public var tirePressures: [Double?]
    public var updatedAt: Date
    /// 小组件按钮配置（随快照共享：重签环境下独立通道可能失效，快照通道已验证可用）
    public var widgetCommands: [String]?

    public init(carName: String, status: CarStatus, widgetCommands: [String]? = nil) {
        self.carName = carName
        self.remainingRangeKm = status.remainingRangeKm
        self.fuelLeftLiters = status.fuelLeftLiters
        self.totalOdometerKm = status.totalOdometerKm
        self.batteryVoltage = status.batteryVoltage
        self.vehicleTempC = status.vehicleTempC
        self.acTempC = status.acTempC
        self.doorUnlocked = status.doorUnlocked
        self.windowOpen = status.windowOpen
        self.sunroofOpen = status.sunroofOpen
        self.engineRunning = status.engineRunning
        self.tirePressures = status.tirePressures.map { $0.valueKPa }
        self.updatedAt = Date()
        self.widgetCommands = widgetCommands
    }

    public init(carName: String, widgetCommands: [String]? = nil) {
        self.carName = carName
        // 注意：Bool 是非可选类型，不会自动置 nil，必须显式初始化，
        // 否则报 "return from initializer without initializing all stored properties"
        self.remainingRangeKm = nil
        self.fuelLeftLiters = nil
        self.totalOdometerKm = nil
        self.batteryVoltage = nil
        self.vehicleTempC = nil
        self.acTempC = nil
        self.doorUnlocked = false
        self.windowOpen = false
        self.sunroofOpen = false
        self.engineRunning = false
        self.tirePressures = [nil, nil, nil, nil]
        self.updatedAt = .distantPast
        self.widgetCommands = widgetCommands
    }

    public var summaryText: String {
        var flags = CarStateFlags()
        flags.doorUnlocked = doorUnlocked
        flags.windowOpen = windowOpen
        flags.sunroofOpen = sunroofOpen
        flags.engineRunning = engineRunning
        return flags.summaryText
    }

    public var level: String {
        var flags = CarStateFlags()
        flags.doorUnlocked = doorUnlocked
        flags.windowOpen = windowOpen
        flags.sunroofOpen = sunroofOpen
        flags.engineRunning = engineRunning
        return flags.level
    }

    public var isStale: Bool {
        updatedAt.timeIntervalSinceNow < -6 * 3600
    }
}

// MARK: - 共享存储（App Group UserDefaults）

public enum SharedStore {

    private enum Key {
        static let credentials = "carremote.credentials"
        static let settings = "carremote.settings"
        static let statusSnapshot = "carremote.statusSnapshot"
        static let fuelRecords = "carremote.fuelRecords"
        static let maintenanceRecords = "carremote.maintenanceRecords"
        static let acMode = "carremote.acMode"
        static let acChannel = "carremote.acChannel"
        static let appTheme = "carremote.appTheme"
        static let sakuraEnabled = "carremote.sakuraEnabled"
        static let acActivationExpire = "carremote.acActivationExpire"
        static let acOpenRefreshToken = "carremote.acOpenRefreshToken"
        static let acLastTemp = "carremote.acLastTemp"
        static let acLastWind = "carremote.acLastWind"
        static let cachedCarId = "carremote.cachedCarId"
        static let cachedCarIdPhone = "carremote.cachedCarIdPhone"
        static let serverBaseURL = "carremote.serverBaseURL"
        static let mythTheme = "carremote.mythTheme"
        static let customCarName = "carremote.customCarName"
        static let customWallpaper = "carremote.customWallpaper"
        /// 1.30.0 壁纸模式：preset / image / video（视频壁纸为独立沙盒文件）
        static let wallpaperMode = "carremote.wallpaperMode"
        /// 1.30.0 视频壁纸贴片透明度档位：solid / semi / transparent
        static let tileOpacityMode = "carremote.tileOpacityMode"
        /// 1.30.0 小羊气泡最近 3 条 key（与安卓 mascot_tips / recent_keys 对齐）
        static let mascotRecentTipKeys = "carremote.mascotRecentTipKeys"
        /// 1.19.0 个性车皮：车身膜 / 轮毂 / 刹车钳
        static let carWrap = "carremote.carWrap"
        static let wheelStyle = "carremote.wheelStyle"
        static let caliperColor = "carremote.caliperColor"
        static let vehicleAlertSince = "carremote.vehicleAlertSince"
        static let vehicleAlertReasons = "carremote.vehicleAlertReasons"
        /// 1.17.0：手机 GPS 兜底轨迹（车联网无 points 时使用）
        static let gpsTracks = "carremote.gpsTracks"
        /// 1.18.0：后台 GPS 原始采样池（带时间戳/车速，按点火-熄火窗口裁剪出轨迹）
        static let gpsSamples = "carremote.gpsSamples"
        /// 1.18.0：后台行车轨迹记录总开关
        static let gpsTrackEnabled = "carremote.gpsTrackEnabled"
        /// 1.10.0 小组件防误触开关（独立轻量键，供小组件在免签环境也能读到）
        static let widgetGuard = "carremote.widgetGuardEnabled"
    }

    /// 1.11.1：正式版车型自动识别开关（车架号 seriesCode 自动切车模）。
    /// 用 standard 存储，与 CAKOCHE 的 cakoche.modelAuto 互不干扰。
    private static let modelAutoKey = "carremote.modelAuto"
    public static var modelAuto: Bool {
        get { UserDefaults.standard.object(forKey: modelAutoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: modelAutoKey) }
    }

    /// v3.3.1：已移除本地车模与「云端/本地」切换入口，统一云端三维车模。
    /// 保留属性仅作旧存档兼容，读写恒为 true。
    public static var cloudCar3D: Bool {
        get { true }
        set { _ = newValue }
    }

    /// 1.16.1：天气效果预览（真机查看全部天气用）。
    /// "auto" = 跟随手机实时天气（默认）；其余为 clear/cloudy/overcast/fog/rain/snow。
    private static let weatherPreviewKey = "carremote.weatherPreview"
    public static var weatherPreview: String {
        get { UserDefaults.standard.string(forKey: weatherPreviewKey) ?? "auto" }
        set {
            UserDefaults.standard.set(newValue, forKey: weatherPreviewKey)
            NotificationCenter.default.post(name: didChangeWeatherPreview, object: newValue)
        }
    }
    public static let didChangeWeatherPreview = Notification.Name("carremote.didChangeWeatherPreview")

    /// 正式版自动识别切换车型外观时发出（object 为 CarModelStyle），供设置页刷新选中态。
    public static let didAutoModelStyle = Notification.Name("carremote.didAutoModelStyle")

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: APIConfig.appGroupIdentifier)
    }

    /// 全部候选共享存储：工程默认组 + 重签描述文件动态发现的组。
    /// 读取时按顺序试到命中；写入时全部落笔（无权限的组静默失败，无害）。
    private static var allDefaults: [UserDefaults] {
        ResignCompat.candidateAppGroups().compactMap { UserDefaults(suiteName: $0) }
    }

    // MARK: 凭据（Keychain 为主，App Group 兜底——小组件在两种环境下都能读到）

    public static func loadCredentials() -> Credentials? {
        if let json = KeychainStore.get(Key.credentials),
           let data = json.data(using: .utf8),
           let creds = try? JSONDecoder().decode(Credentials.self, from: data) {
            return creds
        }
        for d in allDefaults {
            if let data = d.data(forKey: Key.credentials),
               let creds = try? JSONDecoder().decode(Credentials.self, from: data) {
                return creds
            }
        }
        // 第三通道：App Group 容器目录文件（个别重签环境下 UserDefaults 失效时兜底）
        if let data = containerFileData(Key.credentials),
           let creds = try? JSONDecoder().decode(Credentials.self, from: data) {
            return creds
        }
        // 第四通道：本机沙盒（巨魔 / 未签名环境无 App Group、无钥匙串权限时的唯一可用通道）
        if let data = localFileData(Key.credentials),
           let creds = try? JSONDecoder().decode(Credentials.self, from: data) {
            return creds
        }
        return nil
    }

    public static func saveCredentials(_ credentials: Credentials?) {
        if let credentials,
           let data = try? JSONEncoder().encode(credentials),
           let json = String(data: data, encoding: .utf8) {
            KeychainStore.set(json, forKey: Key.credentials)
        } else {
            KeychainStore.remove(Key.credentials)
        }
        // 兜底副本 1：App Group UserDefaults（全部候选组都写，重签环境哪个有权限哪个生效）
        if let credentials, let data = try? JSONEncoder().encode(credentials) {
            allDefaults.forEach { $0.set(data, forKey: Key.credentials) }
        } else {
            allDefaults.forEach { $0.removeObject(forKey: Key.credentials) }
        }
        // 兜底副本 2：App Group 容器目录文件
        if let credentials, let data = try? JSONEncoder().encode(credentials) {
            writeContainerFile(data, forKey: Key.credentials)
        } else {
            writeContainerFile(nil, forKey: Key.credentials)
        }
        // 兜底副本 3：本机沙盒（巨魔 / 未签名安装唯一可持久化的通道）
        if let credentials, let data = try? JSONEncoder().encode(credentials) {
            writeLocalFile(data, forKey: Key.credentials)
        } else {
            writeLocalFile(nil, forKey: Key.credentials)
        }
    }

    /// App Group 容器目录文件读写（UserDefaults 读不到时的第二兜底）。
    /// 遍历全部候选组：默认组 + 重签描述文件发现的组（读：命中即回；写：全写）。
    private static func containerURLs() -> [URL] {
        ResignCompat.candidateAppGroups().compactMap {
            FileManager.default
                .containerURL(forSecurityApplicationGroupIdentifier: $0)?
                .appendingPathComponent("carremote_shared", isDirectory: true)
        }
    }

    private static func writeContainerFile(_ data: Data?, forKey key: String) {
        for dir in containerURLs() {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(key + ".bin")
            if let data {
                try? data.write(to: url)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func containerFileData(_ key: String) -> Data? {
        for dir in containerURLs() {
            let url = dir.appendingPathComponent(key + ".bin")
            if let data = try? Data(contentsOf: url) { return data }
        }
        return nil
    }

    // MARK: 本机沙盒兜底（1.36.0，巨魔 / 未签名 IPA 的最后一道通道）

    /// 巨魔（TrollStore）等未签名安装环境下：没有 App Group、没有钥匙串访问组，
    /// `containerURL(forSecurityApplicationGroupIdentifier:)` 也返回 nil，
    /// 上面的共享通道全部失效 → 每次冷启动 credentials 读不到被踢回登录页、
    /// 设置与车况快照也存不下。App 自己的 Application Support 目录任何签名
    /// 环境都可读写，作为本进程持久化的最后兜底。
    private static var localStoreDir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("CarRemoteLocal", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func localFileURL(_ key: String) -> URL? {
        localStoreDir?.appendingPathComponent(key + ".bin")
    }

    private static func writeLocalFile(_ data: Data?, forKey key: String) {
        guard let url = localFileURL(key) else { return }
        if let data {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func localFileData(_ key: String) -> Data? {
        guard let url = localFileURL(key), let data = try? Data(contentsOf: url) else { return nil }
        return data
    }

    /// 本机沙盒存储是否可读写（诊断用）
    public static func localStoreWritable() -> Bool {
        let probe = "carremote.local.probe"
        writeLocalFile(Data("1".utf8), forKey: probe)
        let ok = localFileData(probe) != nil
        writeLocalFile(nil, forKey: probe)
        return ok
    }

    // MARK: 控车诊断日志（1.36.0：定位巨魔 / iOS 15 等环境下控车链路断在哪一步）

    private static let controlLogKey = "carremote.control.log"

    /// 追加一条控车链路记录（最多保留最近 60 条）。只记命令与结果，不记 PIN/令牌。
    public static func appendControlLog(_ line: String) {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        let entry = "[\(df.string(from: Date()))] \(line)"
        var lines = (String(data: localFileData(controlLogKey) ?? Data(), encoding: .utf8) ?? "")
            .split(separator: "\n").map(String.init)
        lines.append(entry)
        if lines.count > 60 { lines = Array(lines.suffix(60)) }
        writeLocalFile(Data(lines.joined(separator: "\n").utf8), forKey: controlLogKey)
    }

    /// 最近控车记录文本（设置 → 小组件/控车诊断页展示）
    public static func controlLogText() -> String {
        let text = String(data: localFileData(controlLogKey) ?? Data(), encoding: .utf8) ?? ""
        return text.isEmpty ? "（暂无控车记录）" : text
    }

    /// 凭据三条通道的诊断（小组件「未登录」界面与 App 设置页显示，远程定位数据通道断点）。
    /// 重签环境下附带动发现的签名组信息，便于确认重签平台是否开通了 App Group。
    public static func credentialsDiagnostics() -> String {
        let kc = KeychainStore.get(Key.credentials) != nil
        let dg = allDefaults.contains { $0.data(forKey: Key.credentials) != nil }
        let cf = containerFileData(Key.credentials) != nil
        let lc = localFileData(Key.credentials) != nil
        let info = ResignCompat.resignInfo()
        var extra = ""
        if info.profileFound {
            let groups = info.appGroups
            if groups.isEmpty {
                extra = " · 重签未含App组"
            } else if !groups.contains(APIConfig.appGroupIdentifier) {
                extra = " · 签名组\(groups.count)个:" + groups.prefix(2).joined(separator: ",")
            }
        }
        return "诊断 钥匙串\(kc ? "✓" : "✗") 共享存储\(dg ? "✓" : "✗") 容器文件\(cf ? "✓" : "✗") 本机存储\(lc ? "✓" : "✗")\(extra)"
    }

    /// 小组件数据通道完整诊断报告（App 设置页「小组件诊断」展示）。
    /// 区分两层问题：
    /// 1. 权限层——重签描述文件里有没有声明 App Group / 钥匙串组（决定通道能不能用）；
    /// 2. 数据层——凭据现在能不能读到（决定小组件显示什么）。
    public static func widgetChannelReport() -> String {
        var lines: [String] = []
        let info = ResignCompat.resignInfo()

        // 1) 签名环境
        if info.profileFound {
            lines.append("签名环境：重签描述文件 ✓ 已解析")
        } else {
            lines.append("签名环境：未发现描述文件（App Store 正式包）")
        }

        // 2) App Group 权限（以描述文件声明为准——未声明的组跨进程必然不通）
        if info.profileFound {
            if info.appGroups.isEmpty {
                lines.append("App Group：✗ 重签时未声明（共享存储/容器文件通道失效）")
            } else {
                for g in info.appGroups {
                    let tag = (g == APIConfig.appGroupIdentifier) ? "（工程默认）" : "（重签分配）"
                    lines.append("App Group：✓ \(g)\(tag)")
                }
                if !info.appGroups.contains(APIConfig.appGroupIdentifier) {
                    lines.append("提示：默认组被替换，已自动改用重签组读写 ✓")
                }
            }
            // 3) 钥匙串组
            if info.keychainGroups.isEmpty {
                lines.append("钥匙串组：✗ 重签时未声明（跨进程钥匙串失效，退回各自独立钥匙串）")
            } else {
                for g in info.keychainGroups {
                    lines.append("钥匙串组：✓ \(g)")
                }
            }
        }

        // 4) 钥匙串写入能力（进程内可实测）
        let probe = "carremote.diag.\(UUID().uuidString)"
        KeychainStore.set("1", forKey: probe)
        let kcOK = KeychainStore.get(probe) != nil
        KeychainStore.remove(probe)
        lines.append("钥匙串写入：\(kcOK ? "✓" : "✗")")
        lines.append("本机存储：\(localStoreWritable() ? "✓ 可读写（巨魔/未签名环境的兜底通道）" : "✗")")

        // 5) 凭据可读性（数据层）
        let creds = loadCredentials() != nil
        lines.append("登录凭据：\(creds ? "✓ 可读取" : "✗ 读不到")")
        let snap = loadStatusSnapshot() != nil
        lines.append("车况快照：\(snap ? "✓ 可读取" : "✗ 暂无（App 刷新车况后写入）")")
        return lines.joined(separator: "\n")
    }

    // MARK: 设置（App Group 为主，Keychain/容器文件镜像兜底——小组件读按钮配置用）

    // 1.28.9：进程内内存缓存（控件台每帧 body 重算不再反复读 UserDefaults + JSONDecoder；
    // 所有写入都走 saveSettings，Widget 为独立进程仍读 App Group 磁盘）。
    private static var memSettings: AppSettings?

    public static func loadSettings() -> AppSettings {
        if let memSettings { return memSettings }
        for d in allDefaults {
            if let data = d.data(forKey: Key.settings),
               let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
                memSettings = settings
                return settings
            }
        }
        if let data = containerFileData(Key.settings),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            memSettings = settings
            return settings
        }
        if let data = localFileData(Key.settings),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            memSettings = settings
            return settings
        }
        if let json = KeychainStore.get(Key.settings),
           let data = json.data(using: .utf8),
           let settings = try? JSONDecoder().decode(AppSettings.self, from: data) {
            memSettings = settings
            return settings
        }
        return .default
    }

    public static func saveSettings(_ settings: AppSettings) {
        memSettings = settings
        guard let data = try? JSONEncoder().encode(settings) else { return }
        allDefaults.forEach { $0.set(data, forKey: Key.settings) }
        writeContainerFile(data, forKey: Key.settings)
        writeLocalFile(data, forKey: Key.settings)
        if let json = String(data: data, encoding: .utf8) {
            KeychainStore.set(json, forKey: Key.settings)
        }
    }

    // MARK: 车况快照（App Group 为主，Keychain/容器文件镜像兜底——重签环境下 App Group 可能失效）

    public static func loadStatusSnapshot() -> StatusSnapshot? {
        for d in allDefaults {
            if let data = d.data(forKey: Key.statusSnapshot),
               let snapshot = try? JSONDecoder().decode(StatusSnapshot.self, from: data) {
                return snapshot
            }
        }
        if let data = containerFileData(Key.statusSnapshot),
           let snapshot = try? JSONDecoder().decode(StatusSnapshot.self, from: data) {
            return snapshot
        }
        if let data = localFileData(Key.statusSnapshot),
           let snapshot = try? JSONDecoder().decode(StatusSnapshot.self, from: data) {
            return snapshot
        }
        if let json = KeychainStore.get(Key.statusSnapshot),
           let data = json.data(using: .utf8),
           let snapshot = try? JSONDecoder().decode(StatusSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    public static func saveStatusSnapshot(_ snapshot: StatusSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        allDefaults.forEach { $0.set(data, forKey: Key.statusSnapshot) }
        writeContainerFile(data, forKey: Key.statusSnapshot)
        writeLocalFile(data, forKey: Key.statusSnapshot)
        if let json = String(data: data, encoding: .utf8) {
            KeychainStore.set(json, forKey: Key.statusSnapshot)
        }
    }

    /// 退出登录时清空快照（小组件展示「未登录」）
    public static func clearStatusSnapshot() {
        allDefaults.forEach { $0.removeObject(forKey: Key.statusSnapshot) }
        writeContainerFile(nil, forKey: Key.statusSnapshot)
        writeLocalFile(nil, forKey: Key.statusSnapshot)
        KeychainStore.remove(Key.statusSnapshot)
    }

    // MARK: 油耗记录（本地，与网页版 localStorage 方案对应）

    public static func loadFuelRecords() -> [FuelRecord] {
        guard let data = defaults?.data(forKey: Key.fuelRecords) else { return [] }
        let records = (try? JSONDecoder().decode([FuelRecord].self, from: data)) ?? []
        return records.sorted { $0.odometerKm < $1.odometerKm }
    }

    public static func saveFuelRecords(_ records: [FuelRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults?.set(data, forKey: Key.fuelRecords)
    }

    // MARK: 空调模式 / 主题（独立键存放，避免影响 AppSettings 解码兼容）

    /// 空调控制模式（新版开放平台 / 官方版直连）。
    ///
    /// 1.11.0：改为多通道读写。小组件是独立进程，全能签 / 巨魔重签环境下
    /// App Group 组名会变，原先只写单一 `defaults` 时小组件读不到用户在
    /// 「设置 → 新版空调」里选的模式，会退回默认 .new 导致选了官方版却走新版。
    /// 与 loadServerBaseURL / loadACOpenRefreshToken 同套路：读取遍历候选组，
    /// 写入全部落笔（无权限的组静默失败，无害）。
    public static func loadACMode() -> ACMode {
        for d in allDefaults {
            if let raw = d.string(forKey: Key.acMode),
               let mode = ACMode(rawValue: raw) { return mode }
        }
        return .new
    }

    public static func saveACMode(_ mode: ACMode) {
        for d in allDefaults { d.set(mode.rawValue, forKey: Key.acMode) }
    }

    /// 空调居中弹窗选择的通道（官方直连 / 开放免扫码 / 新版调温度）。
    /// 与 acMode 一样遍历候选组，保证重签 / 小组件环境也能读到。
    /// 默认 `.native`（原生 v1 调温度通道，唯一能真正下发温度）。
    public static func loadACChannel() -> ACChannel {
        for d in allDefaults {
            if let raw = d.string(forKey: Key.acChannel),
               let channel = ACChannel(rawValue: raw) { return channel }
        }
        return .native
    }

    public static func saveACChannel(_ channel: ACChannel) {
        for d in allDefaults { d.set(channel.rawValue, forKey: Key.acChannel) }
    }

    /// 空调开通到期时间（刷新 token 剩余有效期换算，用于「剩余 X 天」展示）
    public static func loadACActivationExpire() -> Date? {
        defaults?.object(forKey: Key.acActivationExpire) as? Date
    }

    public static func saveACActivationExpire(_ date: Date?) {
        defaults?.set(date, forKey: Key.acActivationExpire)
    }

    /// 自定义服务器地址（换域名时站主在设置里手填，免发版）。空 = 用默认地址。
    /// 小组件进程拉车况也要用，故走多组遍历（重签环境组名可能变化）。
    public static func loadServerBaseURL() -> String? {
        let t = allDefaults.compactMap { $0.string(forKey: Key.serverBaseURL) }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // 规范化：补协议、去末尾斜杠，避免拼 URL 出错
        var url = trimmed
        if !url.hasPrefix("http://") && !url.hasPrefix("https://") {
            url = "https://" + url
        }
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }

    public static func saveServerBaseURL(_ url: String?) {
        let value = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        allDefaults.forEach { $0.set(value, forKey: Key.serverBaseURL) }
    }

    /// 开放平台最新 refresh_token（oauth 每次刷新都会轮换，必须存回本地，
    /// 下次优先用最新的，否则长安会返回降级 token：scope 只剩 car_info/user）
    public static func loadACOpenRefreshToken() -> String? {
        let t = allDefaults.compactMap { $0.string(forKey: Key.acOpenRefreshToken) }
            .first { !$0.isEmpty } ?? ""
        return t.isEmpty ? nil : t
    }

    public static func saveACOpenRefreshToken(_ token: String?) {
        let value = token ?? ""
        allDefaults.forEach { $0.set(value, forKey: Key.acOpenRefreshToken) }
    }

    /// 上次开空调选择的温度（网页版 localStorage ac_last_temp，16~32 有效）。
    /// 1.11.0：同样改多通道，让小组件的新版空调能沿用用户上次设定的温度。
    public static func loadACLastTemp() -> Int? {
        for d in allDefaults {
            let t = d.integer(forKey: Key.acLastTemp)
            if (16...32).contains(t) { return t }
        }
        return nil
    }

    public static func saveACLastTemp(_ temp: Int?) {
        for d in allDefaults {
            if let temp, (16...32).contains(temp) {
                d.set(temp, forKey: Key.acLastTemp)
            } else {
                d.removeObject(forKey: Key.acLastTemp)
            }
        }
    }

    /// 上次开空调选择的风量（1~5 档），官方 App 原生通道用。
    public static func loadACLastWind() -> Int? {
        for d in allDefaults {
            let w = d.integer(forKey: Key.acLastWind)
            if (1...5).contains(w) { return w }
        }
        return nil
    }

    public static func saveACLastWind(_ wind: Int?) {
        for d in allDefaults {
            if let wind, (1...5).contains(wind) {
                d.set(wind, forKey: Key.acLastWind)
            } else {
                d.removeObject(forKey: Key.acLastWind)
            }
        }
    }

    /// 缓存车辆 ID（1.15.1 加速：控车时优先用缓存 carId，省去每次拉车辆列表）。
    /// 与手机号绑定，换账号时不复用，避免串号。
    public static func loadCachedCarId(for phone: String) -> String? {
        for d in allDefaults {
            guard let s = d.string(forKey: Key.cachedCarId), !s.isEmpty else { continue }
            let bound = d.string(forKey: Key.cachedCarIdPhone) ?? ""
            if bound.isEmpty || bound == phone { return s }
        }
        return nil
    }

    public static func saveCachedCarId(_ carId: String?, phone: String) {
        for d in allDefaults {
            if let carId, !carId.isEmpty {
                d.set(carId, forKey: Key.cachedCarId)
                d.set(phone, forKey: Key.cachedCarIdPhone)
            } else {
                d.removeObject(forKey: Key.cachedCarId)
                d.removeObject(forKey: Key.cachedCarIdPhone)
            }
        }
    }

    /// 用户自定义车辆名称（左上角 DIY，空串表示跟随官网原名）
    public static func loadCustomCarName() -> String {
        defaults?.string(forKey: Key.customCarName) ?? ""
    }

    public static func saveCustomCarName(_ name: String) {
        defaults?.set(name, forKey: Key.customCarName)
    }

    /// 自定义壁纸（用户从相册上传的图片 Data；nil = 未设置，走默认背景）。
    /// 大图走容器文件，App Group UserDefaults 镜像一份供小组件读取。
    public static func loadCustomWallpaper() -> Data? {
        if let data = containerFileData(Key.customWallpaper) { return data }
        if let data = allDefaults.compactMap({ $0.data(forKey: Key.customWallpaper) }).first(where: { !$0.isEmpty }) {
            return data
        }
        return defaults?.data(forKey: Key.customWallpaper)
    }

    public static func saveCustomWallpaper(_ data: Data?) {
        writeContainerFile(data, forKey: Key.customWallpaper)
        allDefaults.forEach { $0.set(data, forKey: Key.customWallpaper) }
        // 1.18.2：通知已挂载的 WebConsoleBackground 即时重读壁纸。
        // 此前只在 init 里读一次到 @State，选完图存好了但当前显示的背景不刷新，
        // 用户表现为「壁纸用不了」（要杀进程重进才生效）。
        NotificationCenter.default.post(name: didChangeCustomWallpaper, object: nil)
    }
    /// 自定义壁纸变化（新增/移除）后发出，供所有 WebConsoleBackground 实例重读。
    public static let didChangeCustomWallpaper = Notification.Name("carremote.didChangeCustomWallpaper")

    // MARK: - 1.30.0 动态视频壁纸与贴片透明度

    /// 壁纸模式：preset（内置）/ image（自定义图片）/ video（动态视频）
    /// 从老版本迁移：若存在 customWallpaper 且未写过本键，视为 image。
    public static func loadWallpaperMode() -> String {
        if let v = allDefaults.compactMap({ $0.string(forKey: Key.wallpaperMode) }).first,
           ["preset", "image", "video"].contains(v) {
            return v
        }
        return loadCustomWallpaper() != nil ? "image" : "preset"
    }

    public static func saveWallpaperMode(_ mode: String) {
        let clean = ["preset", "image", "video"].contains(mode) ? mode : "preset"
        allDefaults.forEach { $0.set(clean, forKey: Key.wallpaperMode) }
        NotificationCenter.default.post(name: didChangeWallpaperMode, object: clean)
    }

    public static let didChangeWallpaperMode = Notification.Name("carremote.didChangeWallpaperMode")

    /// 贴片透明度档位：solid=1.0 / semi=0.141 / transparent=0.031（与安卓 255/36/8 对齐）
    public static func loadTileOpacityMode() -> String {
        let v = allDefaults.compactMap({ $0.string(forKey: Key.tileOpacityMode) }).first ?? "semi"
        return ["solid", "semi", "transparent"].contains(v) ? v : "semi"
    }

    public static func saveTileOpacityMode(_ mode: String) {
        let clean = ["solid", "semi", "transparent"].contains(mode) ? mode : "semi"
        allDefaults.forEach { $0.set(clean, forKey: Key.tileOpacityMode) }
        NotificationCenter.default.post(name: didChangeTileOpacity, object: clean)
    }

    public static let didChangeTileOpacity = Notification.Name("carremote.didChangeTileOpacity")

    /// 视频壁纸沙盒路径：Documents/wallpapers/custom.mp4
    /// 不转码、流式复制；相册原视频删除或移动后壁纸不失效。
    public static var videoWallpaperURL: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return docs.appendingPathComponent("wallpapers/custom.mp4")
    }

    /// 保存视频壁纸，返回是否成功。上限 80MB，超限保留原壁纸。
    @discardableResult
    public static func saveVideoWallpaper(from source: URL) -> Bool {
        guard let dest = videoWallpaperURL else { return false }
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: source.path),
              let size = attrs[FileAttributeKey.size] as? NSNumber, size.int64Value <= 80 * 1024 * 1024 else {
            return false
        }
        do {
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            // loadFileRepresentation 给出的是临时文件，复制而非移动，避免系统清理临时目录后失效
            try fm.copyItem(at: source, to: dest)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var target = dest
            try target.setResourceValues(values)
            saveWallpaperMode("video")
            return true
        } catch {
            try? fm.removeItem(at: dest)
            return false
        }
    }

    public static func deleteVideoWallpaper() {
        if let url = videoWallpaperURL {
            try? FileManager.default.removeItem(at: url)
        }
        if loadWallpaperMode() == "video" {
            saveWallpaperMode("preset")
        }
    }

    /// 视频壁纸缩略图（首帧）
    public static func videoWallpaperThumbnail() -> UIImage? {
        guard let url = videoWallpaperURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        guard let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// 小羊气泡最近 3 条提示 key（持久化，避开重复）
    public static func loadMascotRecentTipKeys() -> [String] {
        let raw = allDefaults.compactMap({ $0.string(forKey: Key.mascotRecentTipKeys) }).first ?? ""
        return Array(raw.split(separator: "|").map(String.init).filter { !$0.isEmpty }.suffix(3))
    }

    public static func saveMascotRecentTipKeys(_ keys: [String]) {
        let clean = Array(keys.suffix(3))
        allDefaults.forEach { $0.set(clean.joined(separator: "|"), forKey: Key.mascotRecentTipKeys) }
    }

    /// 1.20.0 小组件/车况卡用车模渲染图（带当前车皮）。
    /// 主 App 离屏渲染后写入 App Group 容器；Widget 扩展从中读取。
    /// 存 PNG data 到共享容器 + 同步记录签名的车皮/车型，读端据此判断是否需要回退原图。
    private static let widgetCarImageKey = "widget_car_render"
    private static let widgetCarMetaKey = "widget_car_render_meta"

    /// 写入带车皮的车模渲染图（PNG）。meta 记录"车型+车皮+轮毂+卡钳"，读端比对避免展示过期图。
    public static func saveWidgetCarImage(_ png: Data, carStyle: String, wrap: String,
                                          wheel: String, caliper: String) {
        writeContainerFile(png, forKey: widgetCarImageKey)
        let meta = "\(carStyle)|\(wrap)|\(wheel)|\(caliper)"
        writeContainerFile(meta.data(using: .utf8), forKey: widgetCarMetaKey)
        // UserDefaults 通道也写一份，部分重签环境容器不可用但 defaults 可用
        allDefaults.forEach { d in
            d.set(png, forKey: widgetCarImageKey)
            d.set(meta, forKey: widgetCarMetaKey)
        }
    }

    /// 读取带车皮的车模渲染图。若期望的车型/车皮与缓存 meta 不符则返回 nil（读端回退原图）。
    public static func loadWidgetCarImage(carStyle: String, wrap: String,
                                          wheel: String, caliper: String) -> Data? {
        let expect = "\(carStyle)|\(wrap)|\(wheel)|\(caliper)"
        // meta：容器文件是 Data，UserDefaults 是 String，分开解码后合并
        var meta: String?
        if let d = containerFileData(widgetCarMetaKey) {
            meta = String(data: d, encoding: .utf8)
        }
        if meta == nil {
            meta = allDefaults.compactMap({ $0.string(forKey: widgetCarMetaKey) }).first
        }
        guard meta == expect else { return nil }
        return containerFileData(widgetCarImageKey)
            ?? allDefaults.compactMap({ $0.data(forKey: widgetCarImageKey) }).first
    }

    // MARK: - 1.19.0 个性车皮（车身改色膜 / 轮毂 / 刹车钳）
    /// 车皮 id："factory"=原厂；经典赛道 10 款 + 个性潮流 10 款，共 20 款整车主题涂装。
    /// 存在 CarCore 框架，本地 RealityKit 与云端 three.js 都读同一个值，保证两端一致。
    // 1.28.9：车皮/轮毂/卡钳内存缓存（避免车模舞台每帧 body 重算时遍历多组 UserDefaults）
    private static var memCarWrap: String?
    private static var memWheelStyle: String?
    private static var memCaliperColor: String?

    public static func loadCarWrap() -> String {
        if let memCarWrap { return memCarWrap }
        let v = allDefaults.compactMap({ $0.string(forKey: Key.carWrap) }).first(where: { !$0.isEmpty })
            ?? "factory"
        memCarWrap = v
        return v
    }
    public static func saveCarWrap(_ id: String) {
        memCarWrap = id
        allDefaults.forEach { $0.set(id, forKey: Key.carWrap) }
        NotificationCenter.default.post(name: didChangeCarWrap, object: nil)
    }
    /// 轮毂颜色 id："factory" / "gunmetal" / "glossblack" / "gold" / "silver" / "bronze"
    public static func loadWheelStyle() -> String {
        if let memWheelStyle { return memWheelStyle }
        let v = allDefaults.compactMap({ $0.string(forKey: Key.wheelStyle) }).first(where: { !$0.isEmpty })
            ?? "factory"
        memWheelStyle = v
        return v
    }
    public static func saveWheelStyle(_ id: String) {
        memWheelStyle = id
        allDefaults.forEach { $0.set(id, forKey: Key.wheelStyle) }
        NotificationCenter.default.post(name: didChangeCarWrap, object: nil)
    }
    /// 刹车钳颜色（含贴花显示开关）："factory"/"red"/"yellow"/"blue"/"green"/"orange"
    public static func loadCaliperColor() -> String {
        if let memCaliperColor { return memCaliperColor }
        let v = allDefaults.compactMap({ $0.string(forKey: Key.caliperColor) }).first(where: { !$0.isEmpty })
            ?? "factory"
        memCaliperColor = v
        return v
    }
    public static func saveCaliperColor(_ id: String) {
        memCaliperColor = id
        allDefaults.forEach { $0.set(id, forKey: Key.caliperColor) }
        NotificationCenter.default.post(name: didChangeCarWrap, object: nil)
    }
    /// 车皮/轮毂/刹车钳任一变化后发出，车模舞台重读并重建车模。
    public static let didChangeCarWrap = Notification.Name("carremote.didChangeCarWrap")
    /// 1.21：请求首页真实车模截图存 App Group 供桌面小组件读取（回前台时发）。
    public static let didRequestWidgetCarCapture = Notification.Name("carremote.didRequestWidgetCarCapture")

    public static func loadAppTheme() -> AppTheme {
        // 多组遍历（重签环境下默认组可能失效，对齐其它设置的读取方式）
        guard let raw = allDefaults.compactMap({ $0.string(forKey: Key.appTheme) }).first(where: { !$0.isEmpty }),
              let theme = AppTheme(rawValue: raw) else { return .light }
        return theme
    }

    public static func saveAppTheme(_ theme: AppTheme) {
        allDefaults.forEach { $0.set(theme.rawValue, forKey: Key.appTheme) }
    }

    // MARK: 小组件防误触开关（1.10.0：跨进程共享 + 免签环境兜底）

    /// 独立轻量键：主 App 写、小组件读，返回 nil 表示「从未写入」（老版本用户按默认关处理）。
    ///
    /// 不只读 `AppSettings` 的原因：免签 / 巨魔等无共享权限环境下，整套设置数据
    /// 可能读不到，而这是一个安全开关，必须尽量可达。这里与 `saveSettings` 一样
    /// 走多通道（App Group UserDefaults + 共享容器文件 + Keychain），
    /// 再补一份主 App 本进程的 `UserDefaults.standard`。
    /// 小组件侧在共享通道全断时，还会退回自己沙盒里缓存的上一次开关值。
    public static func loadWidgetGuardEnabledRaw() -> Bool? {
        for d in allDefaults where d.object(forKey: Key.widgetGuard) != nil {
            return d.bool(forKey: Key.widgetGuard)
        }
        if let data = containerFileData(Key.widgetGuard),
           let raw = String(data: data, encoding: .utf8) {
            return raw == "1"
        }
        if let raw = KeychainStore.get(Key.widgetGuard) {
            return raw == "1"
        }
        if UserDefaults.standard.object(forKey: Key.widgetGuard) != nil {
            return UserDefaults.standard.bool(forKey: Key.widgetGuard)
        }
        return nil
    }

    public static func saveWidgetGuardEnabled(_ enabled: Bool) {
        let raw = enabled ? "1" : "0"
        allDefaults.forEach { $0.set(enabled, forKey: Key.widgetGuard) }
        writeContainerFile(raw.data(using: .utf8), forKey: Key.widgetGuard)
        KeychainStore.set(raw, forKey: Key.widgetGuard)
        UserDefaults.standard.set(enabled, forKey: Key.widgetGuard)
    }

    /// 樱花飘落背景开关（默认开，兼容旧行为）
    public static func loadSakuraEnabled() -> Bool {
        guard let raw = defaults?.object(forKey: Key.sakuraEnabled) as? Bool else { return true }
        return raw
    }

    public static func saveSakuraEnabled(_ enabled: Bool) {
        defaults?.set(enabled, forKey: Key.sakuraEnabled)
    }

    /// 当前神兽主题（nil = 经典默认；网页版 localStorage myth_theme）
    public static func loadMythTheme() -> MythTheme? {
        guard let raw = defaults?.string(forKey: Key.mythTheme),
              let theme = MythTheme(rawValue: raw) else { return nil }
        return theme
    }

    public static func saveMythTheme(_ theme: MythTheme?) {
        defaults?.set(theme?.rawValue, forKey: Key.mythTheme)
    }

    // MARK: 维保记录（本地）

    public static func loadMaintenanceRecords() -> [MaintenanceRecord] {
        guard let data = defaults?.data(forKey: Key.maintenanceRecords) else { return [] }
        let records = (try? JSONDecoder().decode([MaintenanceRecord].self, from: data)) ?? []
        return records.sorted { $0.date > $1.date }
    }

    public static func saveMaintenanceRecords(_ records: [MaintenanceRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults?.set(data, forKey: Key.maintenanceRecords)
    }

    // MARK: 车辆异常持续提醒（本轮新增）

    /// 本轮异常的起始时间；nil = 当前无未解除的异常（或未武装提醒）
    public static func loadVehicleAlertSince() -> Date? {
        for d in allDefaults {
            if let date = d.object(forKey: Key.vehicleAlertSince) as? Date { return date }
        }
        return nil
    }

    public static func saveVehicleAlertSince(_ date: Date?) {
        allDefaults.forEach {
            if let date { $0.set(date, forKey: Key.vehicleAlertSince) }
            else { $0.removeObject(forKey: Key.vehicleAlertSince) }
        }
    }

    public static func saveVehicleAlertReasons(_ reasons: [String]) {
        allDefaults.forEach { $0.set(reasons, forKey: Key.vehicleAlertReasons) }
    }

    public static func loadVehicleAlertReasons() -> [String] {
        for d in allDefaults {
            if let arr = d.stringArray(forKey: Key.vehicleAlertReasons) { return arr }
        }
        return []
    }

    // MARK: 1.17.0 手机 GPS 兜底轨迹

    /// 一次手机 GPS 记录行程（点火→熄火，或手动开始→结束）
    public struct GpsTrack: Codable, Sendable, Equatable, Identifiable {
        public var id: String { startTime }
        public let startTime: String
        public let endTime: String
        public let startAddress: String
        public let endAddress: String
        public let points: [TrackPoint]
        public let mileageKm: Double?
        public init(startTime: String, endTime: String, startAddress: String, endAddress: String,
                    points: [TrackPoint], mileageKm: Double?) {
            self.startTime = startTime
            self.endTime = endTime
            self.startAddress = startAddress
            self.endAddress = endAddress
            self.points = points
            self.mileageKm = mileageKm
        }
    }

    public static func loadGpsTracks() -> [GpsTrack] {
        for d in allDefaults {
            if let data = d.data(forKey: Key.gpsTracks),
               let arr = try? JSONDecoder().decode([GpsTrack].self, from: data) {
                return arr
            }
        }
        return []
    }

    public static func saveGpsTracks(_ tracks: [GpsTrack]) {
        guard let data = try? JSONEncoder().encode(tracks) else { return }
        allDefaults.forEach { $0.set(data, forKey: Key.gpsTracks) }
    }

    public static func appendGpsTrack(_ track: GpsTrack) {
        var all = loadGpsTracks()
        all.append(track)
        // 只保留最近 30 条，避免无限增长
        if all.count > 30 { all = Array(all.suffix(30)) }
        saveGpsTracks(all)
    }

    // MARK: 1.18.0 后台 GPS 原始采样池
    // 手机常驻采样，只留时速 > 10km/h 的点；按车联网行程的点火/熄火时间窗口
    // 裁剪出每段真实轨迹，绕过服务端 code:7「此车型不支持行车轨迹」。

    /// 一个带时间戳的 GPS 原始采样点
    public struct GpsSample: Codable, Sendable, Equatable {
        public let latitude: Double
        public let longitude: Double
        /// 毫秒时间戳（采样时刻）
        public let timeMs: Int64
        /// 采样瞬时车速 km/h
        public let speedKmh: Double
        public init(latitude: Double, longitude: Double, timeMs: Int64, speedKmh: Double) {
            self.latitude = latitude
            self.longitude = longitude
            self.timeMs = timeMs
            self.speedKmh = speedKmh
        }
        public var isValid: Bool {
            latitude.isFinite && longitude.isFinite &&
            abs(latitude) <= 90 && abs(longitude) <= 180 &&
            (abs(latitude) > 0.0001 || abs(longitude) > 0.0001)
        }
    }

    /// 采样池最多保留的时长（30 天，与「我的行程」一致）
    private static let gpsSampleTTL: TimeInterval = 30 * 24 * 3600

    public static func loadGpsSamples() -> [GpsSample] {
        for d in allDefaults {
            if let data = d.data(forKey: Key.gpsSamples),
               let arr = try? JSONDecoder().decode([GpsSample].self, from: data) {
                return arr
            }
        }
        return []
    }

    public static func saveGpsSamples(_ samples: [GpsSample]) {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        allDefaults.forEach { $0.set(data, forKey: Key.gpsSamples) }
    }

    /// 追加采样点，并按 TTL 清理过期点（避免无限增长）。
    public static func appendGpsSamples(_ newSamples: [GpsSample]) {
        guard !newSamples.isEmpty else { return }
        var all = loadGpsSamples()
        all.append(contentsOf: newSamples)
        let cutoff = Int64(Date().addingTimeInterval(-gpsSampleTTL).timeIntervalSince1970 * 1000)
        all = all.filter { $0.timeMs >= cutoff && $0.isValid }
        saveGpsSamples(all)
    }

    /// 清空采样池（设置页手动清理用）
    public static func clearGpsSamples() {
        allDefaults.forEach { $0.removeObject(forKey: Key.gpsSamples) }
    }

    /// 后台行车轨迹记录总开关（默认开）
    public static func loadGpsTrackEnabled() -> Bool {
        for d in allDefaults {
            if d.object(forKey: Key.gpsTrackEnabled) != nil {
                return d.bool(forKey: Key.gpsTrackEnabled)
            }
        }
        return true
    }

    public static func saveGpsTrackEnabled(_ enabled: Bool) {
        allDefaults.forEach { $0.set(enabled, forKey: Key.gpsTrackEnabled) }
    }

    /// 按车联网行程的起止时间（yyyy-MM-dd HH:mm:ss）裁剪采样池，
    /// 返回该时间段内时速 > 阈值、且已去抖的轨迹点。
    /// - Parameters:
    ///   - startTime: 点火时间字符串
    ///   - endTime: 熄火时间字符串
    ///   - threshold: 最低车速 km/h（默认 10，过滤逛商场等静止时段）
    ///   - padSeconds: 时间窗口前后各放宽的秒数（抵消车联网时间与手机时钟的小偏差）
    public static func gpsTrackPoints(startTime: String, endTime: String,
                                      threshold: Double = 10,
                                      padSeconds: TimeInterval = 90) -> [TrackPoint] {
        // 兼容 "yyyy-MM-dd HH:mm:ss" 与 ISO "yyyy-MM-ddTHH:mm:ss"
        let parse: (String) -> Date? = { text in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm"] {
                f.dateFormat = fmt
                if let d = f.date(from: text) { return d }
            }
            // 毫秒/秒时间戳字符串
            if let ms = Int64(text), ms > 1_000_000_000 {
                let secs = ms > 10_000_000_000 ? Double(ms) / 1000 : Double(ms)
                return Date(timeIntervalSince1970: secs)
            }
            return nil
        }
        guard let s = parse(startTime), let e = parse(endTime), e > s else { return [] }
        let from = s.addingTimeInterval(-padSeconds).timeIntervalSince1970 * 1000
        let to = e.addingTimeInterval(padSeconds).timeIntervalSince1970 * 1000
        let samples = loadGpsSamples()
            .filter { $0.timeMs >= Int64(from) && $0.timeMs <= Int64(to) && $0.speedKmh >= threshold }
            .sorted { $0.timeMs < $1.timeMs }
        // 1.18.1：CLLocation 返回 WGS-84，高德底图是 GCJ-02，国内相差约 500 米。
        // 地址地理编码(MKLocalSearch)的结果是否转换争议大(1.17.4 已撤销)，但本地 GPS
        // 原始采样点是确定的 WGS-84，必须转成 GCJ-02 才能画到高德上，否则整体偏移。
        return samples.map {
            let (lat, lon) = wgs84ToGCJ02(lat: $0.latitude, lon: $0.longitude)
            return TrackPoint(latitude: lat, longitude: lon,
                              timeMs: $0.timeMs, speed: $0.speedKmh)
        }
    }

    // MARK: - WGS-84 → GCJ-02（标准算法，火星坐标偏移）
    private static let gcjA = 6378245.0
    private static let gcjEE = 0.00669342162296594323
    private static let gcjPi = 3.14159265358979323846

    private static func outOfChina(lat: Double, lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }
    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var r = -100.0 + 2.0*x + 3.0*y + 0.2*y*y + 0.1*x*y + 0.2*sqrt(abs(x))
        r += (20.0*sin(6.0*x*gcjPi) + 20.0*sin(2.0*x*gcjPi)) * 2.0/3.0
        r += (20.0*sin(y*gcjPi) + 40.0*sin(y/3.0*gcjPi)) * 2.0/3.0
        r += (160.0*sin(y/12.0*gcjPi) + 320*sin(y*gcjPi/30.0)) * 2.0/3.0
        return r
    }
    private static func transformLon(_ x: Double, _ y: Double) -> Double {
        var r = 300.0 + x + 2.0*y + 0.1*x*x + 0.1*x*y + 0.1*sqrt(abs(x))
        r += (20.0*sin(6.0*x*gcjPi) + 20.0*sin(2.0*x*gcjPi)) * 2.0/3.0
        r += (20.0*sin(x*gcjPi) + 40.0*sin(x/3.0*gcjPi)) * 2.0/3.0
        r += (150.0*sin(x/12.0*gcjPi) + 300.0*sin(x/30.0*gcjPi)) * 2.0/3.0
        return r
    }
    private static func wgs84ToGCJ02(lat: Double, lon: Double) -> (Double, Double) {
        guard !outOfChina(lat: lat, lon: lon) else { return (lat, lon) }
        var dLat = transformLat(lon - 105.0, lat - 35.0)
        var dLon = transformLon(lon - 105.0, lat - 35.0)
        let radLat = lat / 180.0 * gcjPi
        var magic = sin(radLat)
        magic = 1 - gcjEE * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((gcjA * (1 - gcjEE)) / (magic * sqrtMagic) * gcjPi)
        dLon = (dLon * 180.0) / (gcjA / sqrtMagic * cos(radLat) * gcjPi)
        return (lat + dLat, lon + dLon)
    }

}
