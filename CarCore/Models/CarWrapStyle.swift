import Foundation
import UIKit

/// 1.22 个性车皮：原厂 + 10 款卡通个性涂装 + 轮毂 + 刹车钳。
/// 定义放 CarCore，本地 RealityKit 车模、云端 three.js 车模、SwiftUI 选择页共用同一份，
/// 保证 14 款车型两端渲染一致。
/// 1.22：应用户要求移除赛道 10 款 / 动漫痛车 10 款，只保留最初 10 款卡通个性皮。
public enum CarWrapStyle {

    /// 一款车身改色膜。textureName 对应 App Bundle / 云端 textures/wraps/ 下的同名 png。
    /// 1.28：在线车皮通过 remotePath 指定仓库内贴图路径，由 CarWrapCatalogService 下载缓存。
    public struct Wrap: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let subtitle: String
        public let textureName: String
        /// 该膜的色调（贴图为灰度/图案，乘此色）；nil = 用贴图原色
        public let tintHex: UInt32?
        /// 分组：2=卡通个性（保留兼容字段值，选择页已不再按此分组显示）
        public let group: Int
        /// 在线车皮贴图在仓库中的相对路径；nil = 内置包内车皮
        public let remotePath: String?
        /// 在线车皮版本号（用于刷新缓存 / 快照 key）；内置为空
        public let version: String
        public init(id: String, name: String, subtitle: String, textureName: String,
                    tintHex: UInt32? = nil, group: Int = 2,
                    remotePath: String? = nil, version: String = "") {
            self.id = id; self.name = name; self.subtitle = subtitle
            self.textureName = textureName; self.tintHex = tintHex; self.group = group
            self.remotePath = remotePath; self.version = version
        }
        /// 是否云端下发车皮（无需更新安装包）
        public var isOnline: Bool { remotePath != nil }
    }

    /// 1.28：在线车皮清单更新通知
    public static let didChangeOnlineCatalog = Notification.Name("carremote.didChangeOnlineCatalog")

    private static let onlineLock = NSLock()
    private static var _onlineWraps: [Wrap] = []
    /// 云端下发的追加车皮（由 CarWrapCatalogService 在主线程更新，读侧线程安全）
    public static var onlineWraps: [Wrap] {
        get { onlineLock.lock(); defer { onlineLock.unlock() }; return _onlineWraps }
        set { onlineLock.lock(); _onlineWraps = newValue; onlineLock.unlock() }
    }

    /// 原厂 + 10 款个性潮流涂装 + 1.28.1 新增 9 款金属漆（原厂 + 20 款内置）
    public static let trendy: [Wrap] = [
        Wrap(id: "factory", name: "原厂车漆", subtitle: "恢复车辆出厂颜色", textureName: "", group: 2),
        Wrap(id: "purple_cartoon", name: "紫粉卡通", subtitle: "紫色车身+可爱卡通，甜美个性", textureName: "purple_cartoon", group: 2),
        Wrap(id: "anime_sky", name: "二次元晴空", subtitle: "蓝天白云+彩虹，清新治愈", textureName: "anime_sky", group: 2),
        Wrap(id: "snowflake", name: "蓝白雪花", subtitle: "蓝色车身+雪花，冬日清爽", textureName: "snowflake", group: 2),
        Wrap(id: "green_sport", name: "墨绿运动", subtitle: "墨绿车身+运动拉花，战斗范", textureName: "green_sport", group: 2),
        Wrap(id: "red_gold", name: "黑红金纹", subtitle: "黑红拉花+金纹，霸气豪华", textureName: "red_gold", group: 2),
        Wrap(id: "cream_heart", name: "米色爱心", subtitle: "米色车身+彩色爱心，温柔可爱", textureName: "cream_heart", group: 2),
        Wrap(id: "bumblebee", name: "大黄蜂赛车", subtitle: "黄色车身+黑色赛车条纹", textureName: "bumblebee", group: 2),
        Wrap(id: "flame_red", name: "烈焰红", subtitle: "红色车身+火焰纹，张扬炽热", textureName: "flame_red", group: 2),
        Wrap(id: "galaxy2", name: "星空银河", subtitle: "深蓝星云+繁星，夜晚发光", textureName: "galaxy2", group: 2),
        Wrap(id: "circuit2", name: "赛博电路", subtitle: "黑底青绿电路，科技感拉满", textureName: "circuit2", group: 2),
        Wrap(id: "indian_gray", name: "印第安斯灰", subtitle: "冷调石墨金属灰，深邃不泛白", textureName: "indian_gray", group: 2),
        // 1.28.1：新增 9 款金属漆（scripts/gen_wraps.py 生成，云母闪感质感）
        Wrap(id: "midnight_purple", name: "午夜紫", subtitle: "深邃紫罗兰金属漆，神秘优雅", textureName: "midnight_purple", group: 2),
        Wrap(id: "abyss_blue", name: "深海蓝", subtitle: "深海蓝金属漆，沉静高级", textureName: "abyss_blue", group: 2),
        Wrap(id: "obsidian_black", name: "曜石黑", subtitle: "纯黑金属漆，亮面反光质感", textureName: "obsidian_black", group: 2),
        Wrap(id: "candy_red", name: "糖果红", subtitle: "糖果红车漆，亮眼出街", textureName: "candy_red", group: 2),
        Wrap(id: "titanium_gray", name: "钛银灰", subtitle: "冷调钛金属灰，低调奢华", textureName: "titanium_gray", group: 2),
        Wrap(id: "emerald_green", name: "祖母绿", subtitle: "祖母绿金属漆，复古贵气", textureName: "emerald_green", group: 2),
        Wrap(id: "sunset_orange", name: "落日橙", subtitle: "落日橙渐变金属漆，热力十足", textureName: "sunset_orange", group: 2),
        Wrap(id: "rose_gold", name: "玫瑰金", subtitle: "玫瑰金珠光漆，温柔轻奢", textureName: "rose_gold", group: 2),
        Wrap(id: "teal_frost", name: "极地青", subtitle: "极地青金属漆，清冷通透", textureName: "teal_frost", group: 2),
    ]

    /// 全部涂装 = 内置 21 款 + 云端在线追加款（1.28 起动态合并）
    public static var all: [Wrap] { trendy + onlineWraps }

    public static func wrap(for id: String) -> Wrap? { all.first { $0.id == id } }

    /// 1.28：在线车皮 id 统一以 online_ 开头，冷启动尚未拉到清单时也不把
    /// 用户已选中的在线车皮打回原厂。
    public static func isOnlineID(_ id: String) -> Bool { id.hasPrefix("online_") }

    /// 1.22：曾选过现已移除的赛道/痛车皮 → 回退原厂，避免本地/云端残留错乱贴图。
    /// 1.28：放行在线车皮 id（清单加载前后都不回退）。
    public static func safeWrapID(_ id: String) -> String {
        (wrap(for: id) == nil && !isOnlineID(id)) ? "factory" : id
    }

    /// 轮毂配色：tint 为 RGB（线性乘到灰度轮毂贴图）。
    public struct Wheel: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let tint: UIColor?
        public init(id: String, name: String, tint: UIColor?) {
            self.id = id; self.name = name; self.tint = tint
        }
    }
    public static let wheels: [Wheel] = [
        Wheel(id: "factory", name: "原厂", tint: nil),
        Wheel(id: "gunmetal", name: "枪灰", tint: UIColor(red: 0.28, green: 0.30, blue: 0.33, alpha: 1)),
        Wheel(id: "glossblack", name: "亮黑", tint: UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1)),
        Wheel(id: "silver", name: "银翼", tint: UIColor(red: 0.78, green: 0.80, blue: 0.83, alpha: 1)),
        Wheel(id: "gold", name: "香槟金", tint: UIColor(red: 0.72, green: 0.58, blue: 0.28, alpha: 1)),
        Wheel(id: "bronze", name: "古铜", tint: UIColor(red: 0.42, green: 0.28, blue: 0.16, alpha: 1)),
    ]

    /// 刹车钳配色。模型没有独立卡钳网格（画在轮毂贴图里），
    /// 这里用「轮毂内侧叠加卡钳贴花」实现，颜色可独立换。
    public struct Caliper: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let hex: UInt32
        public init(id: String, name: String, hex: UInt32) {
            self.id = id; self.name = name; self.hex = hex
        }
    }
    public static let calipers: [Caliper] = [
        Caliper(id: "factory", name: "原厂", hex: 0x000000),
        Caliper(id: "red", name: "赛道红", hex: 0xE11B24),
        Caliper(id: "yellow", name: "竞技黄", hex: 0xF5C518),
        Caliper(id: "blue", name: "深海蓝", hex: 0x1E63E9),
        Caliper(id: "green", name: "荧光绿", hex: 0x39D353),
        Caliper(id: "orange", name: "熔岩橙", hex: 0xFF6A13),
    ]
}
