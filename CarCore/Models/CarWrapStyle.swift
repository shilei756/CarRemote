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
    /// 1.28.5：是否已成功拉到过云端清单。
    /// 用于区分「清单没拉到（冷启动网络不通）」和「车皮已被下架」两种情况：
    /// 前者保留已选的在线车皮，后者把下架的车皮回退原厂。
    private static var _catalogLoaded = false
    public static var catalogLoaded: Bool {
        get { onlineLock.lock(); defer { onlineLock.unlock() }; return _catalogLoaded }
        set { onlineLock.lock(); _catalogLoaded = newValue; onlineLock.unlock() }
    }

    /// 1.28.6：全部车皮改由云端清单下发，内置只保留「原厂」。
    /// 原厂没有贴图（textureName 为空），冷启动 / 断网时始终可用；
    /// 其余车皮（含原先内置的贴花款）都放在 wraps/tex/ 下由云端下发，
    /// 增、删、改色、改图全部免出包。
    public static let trendy: [Wrap] = [
        Wrap(id: "factory", name: "原厂车漆", subtitle: "恢复车辆出厂颜色", textureName: "", group: 2),
    ]

    /// 全部涂装 = 内置「原厂」+ 云端在线车皮（1.28.6 起车皮全部由云端下发）
    public static var all: [Wrap] { trendy + onlineWraps }

    public static func wrap(for id: String) -> Wrap? { all.first { $0.id == id } }

    /// 1.28.6：车皮全部由云端下发，内置只留原厂。
    /// 在线 id 不再强制 `online_` 前缀（要兼容原先内置的贴花 id），
    /// 判定依据改为「清单里是否存在且带 remotePath」。
    public static func isOnlineID(_ id: String) -> Bool {
        wrap(for: id)?.isOnline ?? false
    }

    /// 1.22：曾选过现已移除的赛道/痛车皮 → 回退原厂，避免本地/云端残留错乱贴图。
    /// 1.28：放行在线车皮 id（清单加载前后都不回退）。
    /// 1.28.6：清单已拉到过时，未知 id 说明车皮已下架 → 回退原厂；
    /// 清单还没拉到（冷启动断网）时保留原 id，避免把已选车皮误打回原厂。
    public static func safeWrapID(_ id: String) -> String {
        if wrap(for: id) != nil { return id }
        if id.isEmpty { return "factory" }
        return catalogLoaded ? "factory" : id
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
