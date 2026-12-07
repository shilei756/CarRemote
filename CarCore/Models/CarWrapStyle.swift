import Foundation
import UIKit

/// 1.21 个性车皮：原厂 + 30 款涂装（10 真实赛道 + 10 动漫痛车 + 10 卡通个性）+ 轮毂 + 刹车钳。
/// 定义放 CarCore，本地 RealityKit 车模、云端 three.js 车模、SwiftUI 选择页共用同一份，
/// 保证 14 款车型两端渲染一致。
public enum CarWrapStyle {

    /// 一款车身改色膜。textureName 对应 App Bundle / 云端 textures/wraps/ 下的同名 png。
    public struct Wrap: Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let subtitle: String
        public let textureName: String
        /// 该膜的色调（贴图为灰度/图案，乘此色）；nil = 用贴图原色
        public let tintHex: UInt32?
        /// 分组：0=真实赛道 1=动漫痛车 2=卡通个性（原厂单独置顶）
        public let group: Int
        public init(id: String, name: String, subtitle: String, textureName: String,
                    tintHex: UInt32? = nil, group: Int = 1) {
            self.id = id; self.name = name; self.subtitle = subtitle
            self.textureName = textureName; self.tintHex = tintHex; self.group = group
        }
    }

    /// 10 款真实赛道涂装（黑引擎盖大拉花 + 号码圈 + 赞助商文字 + 车队徽标）
    public static let classic: [Wrap] = [
        Wrap(id: "porsche_green", name: "红黑赛道·88号", subtitle: "红色车身+黑引擎盖白拉花+88号", textureName: "porsche_green", group: 0),
        Wrap(id: "lemans_blue", name: "白绿赛道·69号", subtitle: "白车身+绿引擎盖+69号，改装车同款", textureName: "lemans_blue", group: 0),
        Wrap(id: "gulf_oil", name: "海湾石油·Gulf", subtitle: "经典蓝橙双腰线，勒芒传奇涂装", textureName: "gulf_oil", group: 0),
        Wrap(id: "nismo", name: "Nismo 竞速", subtitle: "白底红黑斜纹，JDM 战斗风", textureName: "nismo", group: 0),
        Wrap(id: "checker_flag", name: "黑白格·01号", subtitle: "黑白赛车格+号码，终点旗", textureName: "checker_flag", group: 0),
        Wrap(id: "redbull", name: "红牛·Red Bull", subtitle: "深蓝车身+黄红腰线+狮头徽标", textureName: "redbull", group: 0),
        Wrap(id: "martini", name: "马天尼·Martini", subtitle: "银灰车身+蓝红条纹，WRC 经典", textureName: "martini", group: 0),
        Wrap(id: "jps_gold", name: "JPS 黑金", subtitle: "黑金双线，经典 F1 莲花涂装", textureName: "jps_gold", group: 0),
        Wrap(id: "amg_silver", name: "AMG 银箭", subtitle: "银色车身+红黑三色斜纹", textureName: "amg_silver", group: 0),
        Wrap(id: "speed_yellow", name: "竞速绿·GT3", subtitle: "墨绿车身+白色双条+号码", textureName: "speed_yellow", group: 0),
    ]

    /// 10 款动漫痛车彩绘（车门半身角色特写 + 俯视贴纸墙 + 速度线 + 赞助商）
    public static let itasha: [Wrap] = [
        Wrap(id: "itasha_miku", name: "痛车·葱绿歌姬", subtitle: "葱绿双马尾歌姬，车门半身特写", textureName: "itasha_miku", group: 1),
        Wrap(id: "itasha_pink", name: "痛车·粉红赛车", subtitle: "粉发赛车女郎+头盔，战斗姿态", textureName: "itasha_pink", group: 1),
        Wrap(id: "itasha_blue", name: "痛车·蓝色机械", subtitle: "蓝发机娘+白蓝机甲，科技感", textureName: "itasha_blue", group: 1),
        Wrap(id: "itasha_gold", name: "痛车·金色魔法", subtitle: "金发魔法少女+星光，梦幻华丽", textureName: "itasha_gold", group: 1),
        Wrap(id: "itasha_silver", name: "痛车·银发猫耳", subtitle: "银发猫耳女仆+粉蝴蝶结", textureName: "itasha_silver", group: 1),
        Wrap(id: "itasha_purple", name: "痛车·紫发哥特", subtitle: "紫发哥特洛丽塔，神秘优雅", textureName: "itasha_purple", group: 1),
        Wrap(id: "itasha_red", name: "痛车·红发火焰", subtitle: "红发赛车少女+火焰拉花，炽热", textureName: "itasha_red", group: 1),
        Wrap(id: "itasha_orange", name: "痛车·橙发阳光", subtitle: "橙发阳光偶像+黄白涂装", textureName: "itasha_orange", group: 1),
        Wrap(id: "itasha_black", name: "痛车·黑发校服", subtitle: "黑长直校服少女+藏青涂装", textureName: "itasha_black", group: 1),
        Wrap(id: "itasha_teal", name: "痛车·潮青街头", subtitle: "潮青街头少女+街头涂装", textureName: "itasha_teal", group: 1),
    ]

    /// 原厂 + 10 款个性潮流涂装（卡通/星空/自然，对标截图大图案贴花）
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
    ]

    /// 全部涂装（经典在前、潮流在后），兼容旧调用
    public static let all: [Wrap] = classic + itasha + trendy

    public static func wrap(for id: String) -> Wrap? { all.first { $0.id == id } }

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
