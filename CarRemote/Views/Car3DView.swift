//
//  Car3DView.swift
//  长安控车 — 3D 车模组件（RealityKit）
//
//  适配车型：逸动PLUS 2022（内部代号 C211，官方 3D 车模，来自长安智慧云控 App 安装包）
//
//  渲染管线（1.1.3 起由 SceneKit 重写而来）：
//    - 资产由 glb 离线转换而来：EadoPlus2022.rk.json（材质/部件/分组/动画目标位/归一化参数）
//      + EadoPlus2022.rk.bin（Float32 顶点/法线/UV + UInt32 索引）+ tex/*.png（9 张内嵌贴图）。
//    - 运行时按功能分组烘焙几何（顶点已烘焙到「最近功能分组原点」的局部空间），
//      用 MeshDescriptor + MeshResource.generate 重建网格，PhysicallyBasedMaterial 还原 PBR。
//    - 用 Apple 原生 RealityKit（非弃用框架），在 iOS 15+ 全员可用，
//      规避 iOS 26/27 上 SceneKit(SCNView) 创建即崩溃的问题（录屏实证）。
//
//  功能（与旧版 1:1 对齐）：
//    - 四门开/关（官方 75° 铰链旋转，绕节点局部 Y 轴，枢轴=节点原点）
//    - 后备箱开/关（官方 70° 绕局部 X 轴）
//    - 天窗开/关（官方后滑 + 7.1° 翻转）
//    - 四门车窗随车门升降（官方下行动画，含 3° 微倾）
//    - 门把手弹出/收回（官方 10° 翻转，解锁时联动）
//    - 灯光控制：前灯/DRL/示宽/尾灯/刹车灯（官方 LOn 自发光网格显隐）
//    - 车轮持续转动
//    - 轨道相机：滑动旋转 / 捏合缩放 / 重置视角（由外层 SwiftUI 手势驱动）
//
//  用法（SwiftUI）：
//    struct Car3DRepresentable: UIViewRepresentable {
//        func makeUIView(context: Context) -> Car3DView { Car3DView() }
//        func updateUIView(_ v: Car3DView, context: Context) { }
//    }
//

import UIKit
import RealityKit
import Combine
import CarCore

// MARK: - 可控部件

public enum CarPart: String, CaseIterable {
    case doorFrontLeft  = "左前门"
    case doorFrontRight = "右前门"
    case doorRearLeft   = "左后门"
    case doorRearRight  = "右后门"
    case trunk          = "后备箱"
    case hood           = "机盖"
    case sunroof        = "天窗"
    case chargePort     = "充电口"
}

public enum WheelPosition: String, CaseIterable {
    case frontLeft, frontRight, rearLeft, rearRight
}

// MARK: - 资产清单（由 glb2rk.py 生成，结构与 Python 端严格对齐）

private struct RKNormalization: Codable {
    let scale: Double
    let center: [Double]
    let minY: Double
    let length: Double
}

private struct RKMaterialDef: Codable {
    let name: String
    let texture: String?
    let baseColorSRGB: [Double]
    let metallic: Double
    let roughness: Double
    let emissiveSRGB: [Double]?
    let blend: Bool
    let doubleSided: Bool
}

private struct RKPartDef: Codable {
    let name: String
    let group: String
    let material: Int
    let vertexCount: Int
    let indexCount: Int
    let positionOffset: Int
    let normalOffset: Int?
    let uvOffset: Int?
    let indexOffset: Int
    let hasNormal: Bool
    let hasUV: Bool
    let isLight: Bool
}

private struct RKGroupDef: Codable {
    let position: [Double]
    let parent: String?
    let kind: String
    let key: String?
    let openPosition: [Double]?
    let openTiltDeg: Double?
    let wheelKey: String?
}

private struct RKManifest: Codable {
    let format: String
    let uvFlipV: Bool
    let normalization: RKNormalization
    let materials: [RKMaterialDef]
    let geometryFile: String
    let parts: [RKPartDef]
    let groups: [String: RKGroupDef]
    let lightGroups: [String: [String]]
    let stats: [String: Int]
}

// 灯光分组（对应 C211 官方 LOn 自发光网格命名）
public enum LightGroup: String, CaseIterable {
    case headlight
    case taillight
    case brake
    case doorLight
}

// MARK: - 构建产物（后台解析完成后由主线程挂入场景）

public struct RKCarModel {
    let root: Entity
    let partEntities: [CarPart: Entity]          // 门/尾门/天窗的父实体（旋转枢轴所在）
    let windowEntities: [CarPart: Entity]        // 车窗组实体（门子节点）
    let handleEntities: [CarPart: Entity]        // 把手组实体（门子节点）
    let wheelEntities: [WheelPosition: Entity]   // 后轮左右共用同一实体
    let uniqueWheels: [Entity]                   // 去重后的车轮实体（用于转动）
    let lightEntities: [LightGroup: [Entity]]
    let doorTilt: [CarPart: Float]               // 弧度：±75°(门) / 70°(尾门)
    let sunroofRest: SIMD3<Float>
    let sunroofOpen: SIMD3<Float>
    let sunroofTilt: Float
    let windowRest: [CarPart: SIMD3<Float>]      // 门局部坐标系下的关闭位
    let windowOpen: [CarPart: SIMD3<Float>]      // 门局部坐标系下的开启位
    let windowTilt: [CarPart: Float]
    let handleTilt: [CarPart: Float]
    /// 车模世界坐标包围盒（min/max），用于把相机注视点对准车体几何中心。
    /// 注意：仅用于「对准中心」，**不参与任何尺寸/取景约束** ——
    /// 车模大小完全由固定相机距离 + FOV 决定（见 applyOrbitCamera）。
    let boundsMin: SIMD3<Float>
    let boundsMax: SIMD3<Float>
    /// 取景代表点：把全部顶点按「方位角 × 高度」分格后每格取半径最大的一个，
    /// 共 96×8 = 768 个点。用于 `fittedRadius` 闭式求解「当前角度下整车完整入画
    /// 所需的最小相机距离」，避免逐帧遍历 12 万顶点。
    let fitPoints: [SIMD3<Float>]
    /// 座舱几何根（GLB `Int_P` 子树：座椅/仪表台/方向盘等内饰）。
    /// 1.6.0 起常驻显示：车外视角透过车窗/打开的车门本就应看到座椅与地板，
    /// 隐藏它会让车身变成空壳、底盘直接漏出壁纸背景。
    /// 外/内视角差异只由相机位置决定，不再互斥显隐几何。
    let interiorRoot: Entity
    /// 外观几何根（车身/门窗/车轮/尾门/门内板/A柱内衬），车内外均常驻显示。
    let exteriorRoot: Entity
    /// 座舱几何中心（车模局部空间），相机切入座舱时的注视点。
    let interiorCenter: SIMD3<Float>
    /// 座舱半径（中心到最远内饰顶点），保留给外部兼容读取。
    let interiorRadius: Float
    /// 车内第一视角相机眼位（世界坐标）。由 GLB `Tex_Trumpet_Int`
    /// 方向盘锚点推导：坐在前排、略高于方向盘、朝车头看。
    let interiorEye: SIMD3<Float>
    /// 车内第一视角注视点（仪表台 → 前挡风玻璃方向）。
    let interiorLookAt: SIMD3<Float>
}

// MARK: - 车模视图

public final class Car3DView: UIView {

    // MARK: 公开状态

    public private(set) var partAngles: [CarPart: Float] = [:]
    public private(set) var isWheelsSpinning = false
    public var lowerWindowsWithDoors = true
    public private(set) var isUnlocked = false
    public private(set) var availableParts: Set<CarPart> = []
    public private(set) var hasWindows = false
    /// 模型是否带可点亮的灯光件（Eado 官方模有；外购单 mesh 模没有）
    public private(set) var hasLights = false
    /// 模型是否带可转动的车轮件
    public private(set) var hasWheels = false

    /// 轨道方位角（弧度；0 = 车头正对屏幕右前方，增大 = 车身左转）
    public private(set) var orbitAzimuth: Float = Car3DView.defaultAzimuth
    /// 轨道仰角（弧度，钳制 0.03~1.15）
    public private(set) var orbitElevation: Float = Car3DView.defaultElevation
    /// 轨道半径（场景单位，钳制 1.4~10；默认值以车模占屏与 2D 车图一致为准）
    public private(set) var orbitRadius: Float = Car3DView.defaultRadius
    /// 轨道注视点（车身中部）
    public private(set) var orbitTarget = SIMD3<Float>(0, 0.36, 0)
    /// 是否按当前角度自动取景（保证整车完整入画）。
    /// 旋转时保持开启；用户捏合缩放后关闭，双击「重置视角」时恢复。
    public private(set) var autoFrame = true

    // MARK: 1.22 驶入动画 + 拖拽惯性（对齐云端 OrbitControls 观感）
    /// 离屏小组件渲染用：为 true 时 attach 不播驶入动画（截图要固定角度，不能被引擎覆盖）。
    public var suppressAutoPresentation = false
    /// 1.24：全屏开屏落位参数（主页车模舞台在屏幕坐标中的 frame）。
    /// 设置后相机按舞台宽高比与位置取景，使车停稳后与主页车模区重合。
    public var introStageRect: CGRect? = nil
    /// 驶入动画进行中：相机从远处 easeOut 推进到展示位，用户一上手拖拽立刻打断。
    private var driveInDisplayLink: CADisplayLink?
    private var driveInStart: CFTimeInterval = 0
    private var driveInDuration: Double = 1.35
    /// 驶入起始/终止轨道参数
    private var driveInFromAz: Float = 0
    private var driveInToAz: Float = 0
    private var driveInFromRadius: Float = 0
    private var driveInToRadius: Float = 0
    private var isDriveInActive = false
    /// 拖拽惯性：角速度（弧度/秒），松手后按阻尼衰减，模拟云端 damping。
    private var inertiaAzVelocity: Float = 0
    private var inertiaElVelocity: Float = 0
    private var inertiaDisplayLink: CADisplayLink?
    private var inertiaLastTime: CFTimeInterval = 0

    /// 视角模式：车外（默认）/ 车内（座舱视角）。
    public enum ViewMode: Equatable {
        case exterior
        case interior
    }
    /// 当前视角模式（车内视角切换车内/车外）
    public private(set) var viewMode: ViewMode = .exterior

    // 座舱几何分组与相机切入参数（模型挂载后填充）
    private var interiorRoot: Entity?
    private var exteriorRoot: Entity?
    private var interiorCenter = SIMD3<Float>(0, 0.5, 0)
    private var interiorRadius: Float = 0.8
    /// 车内第一视角（由车模方向盘锚点推导，见 RKCarModel）
    private var interiorEye = SIMD3<Float>(0, 1.10, -0.15)
    private var interiorLookAt = SIMD3<Float>(0, 0.92, 1.65)

    #if CAKOCHE
    private static let defaultAzimuth: Float = .pi / 2   // CAKOCHE 维持正侧面（车头朝左）
    #else
    // 1.18.3：对齐云端 three.js CAM_DIR(0.68,0.08,0.71) → azimuth≈0.243π。
    private static let defaultAzimuth: Float = .pi * 0.243
    #endif
    // 1.18.3：对齐云端初始仰角（asin(0.08/|dir|)≈0.081），两边展示角度一致。
    private static let defaultElevation: Float = 0.081
    /// 垂直视场角（度）。RealityKit 的 `fieldOfViewInDegrees` 按垂直方向应用，
    /// 水平视野由视口宽高比推导 —— fittedRadius 的 tanH/tanV 必须与此一致。
    private static let defaultFOV: Float = 38
    /// 车内第一视角用广角（72°），把仪表台 / 中控 / A 柱 / 前挡风一起收进画面，
    /// 视觉上等同「镜头推进放大」。车外展示仍用 38°。
    private static let interiorFOV: Float = 72
    // 初始相机距离：与 1.1.3-b102 一致（2.4 → 2.12 是 1.1.4「车模稍微放大一点」那次的调整）。
    // 这是用户认可的「之前那种大小」，不再为了「整车完整入画」而调整。
    private static let defaultRadius: Float = 2.12
    /// 自动取景的安全余量（车模四角留 5% 呼吸边，补偿代表点稀疏化误差）。
    /// 96×8 分格 + 5% 余量已在 320/350/375/393/430 五种视口宽度、全 360° 验证 0 裁切。
    // 1.18.3：与云端同步稍微放大一点（1.05→1.0，车模占屏更饱满）。
    private static let fitMargin: Float = 1.0
    /// 自动取景的半径下限：防止正视车头时为了填满屏幕把相机塞进车模里
    private static let fitMinRadius: Float = 1.6

    // MARK: 私有

    /// 取景代表点（模型挂载后填充；见 RKCarModel.fitPoints）
    private var fitPoints: [SIMD3<Float>] = []
    private var arView: ARView!
    private var arViewConstraints: [NSLayoutConstraint] = []
    private var cameraEntity: PerspectiveCamera?
    private var sceneAnchor: AnchorEntity?
    private var carRoot: Entity?
    /// 车模世界包围盒；模型挂载后更新（仅用于对准注视点，不约束尺寸）
    private var modelBoundsMin = SIMD3<Float>(repeating: 0)
    private var modelBoundsMax = SIMD3<Float>(repeating: 0)
    private var partEntities: [CarPart: Entity] = [:]
    private var windowEntities: [CarPart: Entity] = [:]
    private var handleEntities: [CarPart: Entity] = [:]
    private var wheelEntities: [WheelPosition: Entity] = [:]
    private var uniqueWheels: [Entity] = []
    private var lightEntities: [LightGroup: [Entity]] = [:]
    private var doorTilt: [CarPart: Float] = [:]
    private var sunroofRest: SIMD3<Float> = .zero
    private var sunroofOpen: SIMD3<Float> = .zero
    private var sunroofTilt: Float = 0
    private var windowRest: [CarPart: SIMD3<Float>] = [:]
    private var windowOpen: [CarPart: SIMD3<Float>] = [:]
    private var windowTilt: [CarPart: Float] = [:]
    private var handleTilt: [CarPart: Float] = [:]
    private var wheelRPM: Float = 4
    private var wheelCancellable: Cancellable?

    /// 1.18.3：车模旋转手势。didMoveToWindow 时用它让外层 ScrollView 的 pan
    /// require(toFail:)，形成「滑动框」——在车模上拖动只转车模、不带动整页滚动。
    weak var carPan: UIPanGestureRecognizer?
    private var didInstallScrollGuard = false

    /// [Double] → SIMD3<Float>（逐元素构造，避免数组初始化歧义）
    private static func v3(_ a: [Double]) -> SIMD3<Float> {
        SIMD3<Float>(Float(a[0]), Float(a[1]), Float(a[2]))
    }

    /// 贴图资源 URL：先按裸名在 bundle 根查找，失败再回退到各贴图子目录
    /// （XcodeGen 打包时资源目录层级可能被扁平化，也可能被保留成子目录，两种都要兜住）。
    private static let textureSubdirectories = ["tex"]

    private static func textureURL(named texName: String) -> URL? {
        let base = (texName as NSString).deletingPathExtension
        let ext = (texName as NSString).pathExtension
        if let u = Bundle.main.url(forResource: base, withExtension: ext) { return u }
        for sub in textureSubdirectories {
            if let u = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: sub) {
                return u
            }
        }
        return nil
    }

    /// 分组名 → CarPart（门/尾门/天窗，用于触控点映射与部件注册）
    private static let partToCarPart: [String: CarPart] = [
        "doorFL": .doorFrontLeft, "doorFR": .doorFrontRight,
        "doorBL": .doorRearLeft, "doorBR": .doorRearRight,
        "trunk": .trunk, "sunroof": .sunroof
    ]
    private static let windowGroupToPart: [String: CarPart] = [
        "windowFL": .doorFrontLeft, "windowFR": .doorFrontRight,
        "windowBL": .doorRearLeft, "windowBR": .doorRearRight
    ]
    private static let handleGroupToPart: [String: CarPart] = [
        "handleFL": .doorFrontLeft, "handleFR": .doorFrontRight,
        "handleBL": .doorRearLeft, "handleBR": .doorRearRight
    ]

    // MARK: 初始化

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupARView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupARView()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        // 1.8.0：视图已被移除后不再重算相机，避免废弃 ARView 继续占渲染循环。
        guard !isRetired else { return }
        // 1.1.4-b109：自动取景的闭式解依赖视口宽高比，因此尺寸变化（旋转屏幕 /
        // 首帧 bounds 就绪）时必须重算相机距离，否则会按旧宽高比取景导致裁切。
        // 座舱第一视角是固定机位，不能被轨道相机的取景重算覆盖。
        if bounds.width > 0, cameraEntity != nil, viewMode == .exterior {
            applyOrbitCamera()
        }
    }

    private func setupARView() {
        backgroundColor = .clear
        arView = ARView(frame: .zero, cameraMode: .nonAR)
        arView.backgroundColor = .clear
        arView.environment.background = .color(.clear)
        addSubview(arView)
        arView.translatesAutoresizingMaskIntoConstraints = false
        // 1.14.0：保存约束引用——滚动冻结会把 ARView 摘出层级，恢复时重新激活
        arViewConstraints = [
            arView.leadingAnchor.constraint(equalTo: leadingAnchor),
            arView.trailingAnchor.constraint(equalTo: trailingAnchor),
            arView.topAnchor.constraint(equalTo: topAnchor),
            arView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]
        NSLayoutConstraint.activate(arViewConstraints)
        // 新版 RealityKit（iOS 26 SDK）Scene 已移除 addChild，
        // 内容需挂到 AnchorEntity 后通过 scene.addAnchor 加入场景。
        let anchor = AnchorEntity()
        arView.scene.addAnchor(anchor)
        sceneAnchor = anchor
        setupCamera()
        setupLighting()
        setupStudioEnvironment()
    }

    private func setupCamera() {
        let camera = PerspectiveCamera()
        // FOV 38°：与 1.1.3 / 1.1.4-b102 一致，保持「之前那种旋转姿态」的观感。
        // 车模尺寸只由「固定相机距离」决定，不做任何取景/边界修正。
        camera.camera = PerspectiveCameraComponent(near: 0.05, far: 100,
                                                  fieldOfViewInDegrees: Self.defaultFOV)
        sceneAnchor?.addChild(camera)
        cameraEntity = camera
        applyOrbitCamera()
    }

    private func setupLighting() {
        // 主方向光：给车漆/金属件立体感（强度取中性，避免白车漆过曝）
        let key = DirectionalLight()
        key.light.intensity = 1600
        key.light.color = .white
        key.position = SIMD3<Float>(4, 6, 5)
        key.look(at: SIMD3<Float>(0, 0.3, 0), from: SIMD3<Float>(4, 6, 5), relativeTo: nil)
        sceneAnchor?.addChild(key)
        // 冷色补光压暗部
        let fill = DirectionalLight()
        fill.light.intensity = 500
        fill.light.color = UIColor(red: 0.82, green: 0.88, blue: 1.0, alpha: 1.0)
        fill.position = SIMD3<Float>(-5, 3, -4)
        fill.look(at: SIMD3<Float>(0, 0.3, 0), from: SIMD3<Float>(-5, 3, -4), relativeTo: nil)
        sceneAnchor?.addChild(fill)
        // 轮廓光：勾出车顶/肩线，避免车模在浅色卡片背景上"融掉"
        let rim = DirectionalLight()
        rim.light.intensity = 900
        rim.light.color = UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 1.0)
        rim.position = SIMD3<Float>(0, 5, -6)
        rim.look(at: SIMD3<Float>(0, 0.4, 0), from: SIMD3<Float>(0, 5, -6), relativeTo: nil)
        sceneAnchor?.addChild(rim)
        // 地面反光（弱）：模拟展厅地面反射，避免车底死黑
        let bounce = DirectionalLight()
        bounce.light.intensity = 220
        bounce.light.color = UIColor(red: 0.92, green: 0.94, blue: 1.0, alpha: 1.0)
        bounce.position = SIMD3<Float>(0, -3, 2)
        bounce.look(at: SIMD3<Float>(0, 0.2, 0), from: SIMD3<Float>(0, -3, 2), relativeTo: nil)
        sceneAnchor?.addChild(bounce)
    }

    // MARK: 展厅环境光（IBL）

    /// 生成一张「摄影棚」等距柱状环境图（上亮下暗 + 顶部柔光箱），
    /// 交给 RealityKit 作为 IBL：车漆与镀铬件会出现真实的环境反射，
    /// 这是实车 3D 车模「好看」的关键（否则只有两盏平行光，金属面发黑发平）。
    private static func makeStudioEquirectangular() -> CGImage? {
        let width = 256, height = 128
        let cs = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let v = Double(y) / Double(height - 1)      // 0 = 顶部
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)
                // 上半部天空：由亮到中灰；下半部地面：偏暗冷灰
                let top: Double = 1.0
                let horizon: Double = 0.62
                let bottom: Double = 0.20
                let base: Double
                if v < 0.5 {
                    let t = v / 0.5
                    base = top + (horizon - top) * pow(t, 0.8)
                } else {
                    let t = (v - 0.5) / 0.5
                    base = horizon + (bottom - horizon) * t
                }
                // 顶部偏后方一块柔光箱（给车顶一条长高光）
                let boxU = abs(u - 0.5)
                let boxV = abs(v - 0.16)
                var boost = 0.0
                if boxU < 0.16 && boxV < 0.10 {
                    boost = (1.0 - boxU / 0.16) * (1.0 - boxV / 0.10) * 0.55
                }
                let val = min(1.0, base + boost)
                let i = (y * width + x) * 4
                pixels[i] = UInt8(val * 255)
                pixels[i + 1] = UInt8(val * 253)
                pixels[i + 2] = UInt8(min(1.0, val * 1.02) * 255)
                pixels[i + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// 是否具备可用的环境光（IBL）。
    /// EnvironmentResource 的代码生成入口仅 iOS 18+ 稳定可用；
    /// iOS 15–17 拿不到环境贴图，金属件必须降级处理，否则渲染成黑块。
    private static var hasImageBasedLight: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    private func setupStudioEnvironment() {
        guard let cg = Self.makeStudioEquirectangular() else { return }
        // EnvironmentResource 是 @MainActor 类型，放到主线程任务里生成并挂载。
        // 版本说明：
        //   · 老的静态 generate 接口已在新版 SDK 中被移除，不能再引用；
        //   · init(equirectangular:withName:) 仅 iOS 18+ 可用（本 App 部署目标 iOS 15）；
        //   · init(equirectangular:options:) 仅 iOS 27+ 可用。
        // 因此按可用性分支：iOS 18+ 走新初始化器拿到影棚 IBL；
        // iOS 15–17 无稳定代码生成 IBL 的 API，退化为「强化灯位 + 清漆层」方案
        //（见 setupLighting / makeMaterial），视觉上同样有影棚级高光。
        Task { @MainActor in
            // 1.8.0：视图可能已在异步生成期间被销毁，不再给废弃 ARView 挂环境贴图。
            guard !isRetired else { return }
            if #available(iOS 18.0, *) {
                if let res = try? await EnvironmentResource(equirectangular: cg, withName: "studio") {
                    arView.environment.lighting.resource = res
                    // 适度提升 IBL 强度：让车漆/镀铬件出现清晰的环境反射高光
                    arView.environment.lighting.intensityExponent = 0.8
                }
            }
        }
    }

    // MARK: 轨道相机

    /// 主页展示模式（对齐「我的爱车」主页）：缓慢自转展示，
    /// 用户拖拽/捏合时暂停，闲置 5 秒后自动恢复
    public var isShowcase = false
    private var showcaseCancellable: Cancellable?
    private var lastUserOrbitTime: CFTimeInterval = 0
    /// 1.12.1：自转相机重算节流累加器（见 enableShowcase 的 Update 订阅）
    private var showcaseAccum: Double = 0
    /// 1.8.0：视图已被 UIViewRepresentable.dismantleUIView 标记移除。
    /// 后台 GLB 解析完成时据此丢弃结果，避免把模型挂到废弃的 ARView 上。
    private(set) var isRetired = false

    /// 开启展示模式；可指定初始方位角（GLB 官方模用斜前 45° 对齐「我的爱车」主页）
    /// 1.11.8：用户要求车模像网页版那样缓慢旋转展示，正式版恢复自转；
    /// 用户拖拽/捏合时暂停 5 秒后自动继续。CAKOCHE 行为不变。
    public func enableShowcase(initialAzimuth: Float? = nil) {
        isShowcase = true
        if let a = initialAzimuth {
            orbitAzimuth = a
            applyOrbitCamera()
        }
        if showcaseCancellable == nil {
            showcaseCancellable = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] ev in
                guard let self, self.isShowcase, self.viewMode == .exterior else { return }
                guard !self.renderSuspended else { return }   // 1.13.1：滚动暂停期间不累积角度
                guard CACurrentMediaTime() - self.lastUserOrbitTime > 5 else { return }
                // 1.12.1：角度按真实 deltaTime 累加（转速恒定，29 秒/圈），
                // 但 applyOrbitCamera 里的 fittedRadius 要遍历取景点两遍，
                // 逐帧重算是滑动卡顿的来源之一。节流到约 12fps 更新相机，
                // 视觉上依旧顺滑，主线程占用大幅下降。
                self.orbitAzimuth += Float(ev.deltaTime) * 0.22
                self.showcaseAccum += ev.deltaTime
                if self.showcaseAccum >= 1.0 / 12.0 {
                    self.showcaseAccum = 0
                    self.applyOrbitCamera()
                }
            }
        }
    }

    /// 用户手动旋转/缩放 → 暂停展示自转 5 秒
    private func noteUserOrbitInteraction() {
        if isShowcase { lastUserOrbitTime = CACurrentMediaTime() }
    }

    /// 1.13.1：控车页滚动期间暂停渲染，根治「只有控车页滑起来掉帧」。
    /// 只挂起渲染 session 与逐帧订阅，画面定格在最后一帧；滚动结束后恢复，
    /// 视角/state 全部保留，画质与内容完全不变。
    private var renderSuspended = false
    /// 1.14.0：滚动冻结期盖在 ARView 上的静态快照（车模定格，观感自然）
    private var frozenSnapshot: UIImageView?

    public func setRenderingSuspended(_ suspended: Bool) {
        guard !isRetired, suspended != renderSuspended else { return }
        renderSuspended = suspended
        if suspended {
            // 1.14.0 根治：session.pause() 对 nonAR ARView 无效，Metal 渲染照跑。
            // 用预缓存的静态快照盖住，再把 ARView 从视图层级摘除——
            // 视图脱离 window 后 RealityKit 才会真正停止逐帧渲染，滚动不再掉帧。
            if let snap = frozenSnapshot {
                snap.frame = bounds
                snap.isHidden = false
                bringSubviewToFront(snap)
            }
            if frozenSnapshot != nil {
                arView.removeFromSuperview()   // 脱离 window → Metal 渲染循环停止
            }
            arView.session.pause()
        } else {
            // 重新挂回 ARView，隐藏快照，恢复渲染与相机（视角/state 全部保留）。
            if arView.superview == nil {
                addSubview(arView)
                sendSubviewToBack(arView)
                NSLayoutConstraint.activate(arViewConstraints)
            }
            frozenSnapshot?.isHidden = true
            if let config = arView.session.configuration {
                arView.session.run(config)
            }
            if bounds.width > 0, cameraEntity != nil, viewMode == .exterior {
                applyOrbitCamera()
            }
            // 恢复渲染后刷新快照，使下一次冻结叮到的是当前角度
            refreshFrozenSnapshot()
        }
    }

    public func setOrbit(azimuth: Float? = nil, elevation: Float? = nil, radius: Float? = nil) {
        noteUserOrbitInteraction()
        if let azimuth = azimuth { orbitAzimuth = azimuth }
        // 1.18.3：俯仰范围对齐云端 viewer.js（极角锁 π/2-0.6 ~ π/2+0.03
        // → 仰角约 [-0.03, 0.60]），能看一点车顶但绝不翻到车底。
        if let elevation = elevation { orbitElevation = min(max(elevation, -0.03), 0.60) }
        if let radius = radius {
            orbitRadius = min(max(radius, 1.2), 12)
            // 外部显式指定半径 → 视为手动取景，关闭自动适配
            autoFrame = false
        }
        applyOrbitCamera()
    }

    /// 用户手势缩放：传入倍率（>1 放大、<1 缩小），直接作用在固定相机距离上。
    /// 缩放视为手动取景（autoFrame = false），不再随旋转角度自动适配，
    /// 直到用户双击「重置视角」恢复自动取景。
    public func zoom(by factor: Float) {
        guard factor > 0.01, factor < 100 else { return }
        noteUserOrbitInteraction()
        orbitRadius = min(max(orbitRadius / factor, 1.2), 12)
        autoFrame = false
        applyOrbitCamera()
    }

    public func resetCamera() {
        noteUserOrbitInteraction()
        orbitAzimuth = Self.defaultAzimuth
        orbitElevation = Self.defaultElevation
        orbitRadius = Self.defaultRadius
        autoFrame = true
        applyOrbitCamera()
    }

    /// 切换车外 / 车内（座舱）视角。
    ///
    /// 1.5.0 重写：早期版本把 `exteriorRoot` 整棵隐藏、只留 `Int_P` 内饰散件，
    /// 相机仍按「整车轨道」停在车厢外 1.6 单位并随展示自转绕圈 —— 结果就是
    /// 从车门斜看进去的一堆零件，车窗位置透出壁纸，完全不是座舱。
    ///
    /// 正确做法：**保留完整车身**（A 柱 / 车顶 / 天窗 / 车门框 / 挡风玻璃都在外观组），
    /// 同时开启内饰，把相机直接放到前排眼位朝车头看（第一视角），并停掉轨道自转。
    /// 车漆/玻璃从内侧看背面被剔除，前挡风自然透出座舱背景，观感与真实车内一致。
    public func setViewMode(_ mode: ViewMode, animated: Bool = true) {
        guard mode != viewMode else { return }
        viewMode = mode
        noteUserOrbitInteraction()
        switch mode {
        case .interior:
            exteriorRoot?.isEnabled = true
            interiorRoot?.isEnabled = true
            autoFrame = false
            setCameraFOV(Self.interiorFOV)
            applyInteriorCamera(animated: animated)
        case .exterior:
            // 1.6.0：内饰常驻，不再隐藏。车外视角透过车窗能看到座椅与地板，
            // 打开车门也不会露出空壳/壁纸背景。
            interiorRoot?.isEnabled = true
            exteriorRoot?.isEnabled = true
            orbitTarget = (modelBoundsMin + modelBoundsMax) / 2
            orbitElevation = Self.defaultElevation
            orbitAzimuth = Self.defaultAzimuth
            orbitRadius = Self.defaultRadius
            autoFrame = true
            setCameraFOV(Self.defaultFOV)
            if animated {
                animateCameraTo(azimuth: orbitAzimuth, elevation: orbitElevation,
                                radius: nil, duration: 0.6)
            } else {
                applyOrbitCamera()
            }
        }
    }

    /// 修改透视相机 FOV（RealityKit 的 component 是值类型，需整体写回）。
    private func setCameraFOV(_ degrees: Float) {
        guard let camera = cameraEntity else { return }
        var comp = camera.camera
        comp.fieldOfViewInDegrees = degrees
        camera.camera = comp
    }

    /// 把相机固定到前排眼位，朝仪表台 / 前挡风玻璃方向看。
    /// 不走轨道相机，也不受 autoFrame 影响；`move(to:)` 做 0.55s 镜头推进转场。
    private func applyInteriorCamera(animated: Bool) {
        guard let camera = cameraEntity else { return }
        let eye = interiorEye, look = interiorLookAt
        guard animated else {
            camera.look(at: look, from: eye, relativeTo: nil)
            return
        }
        let tmp = Entity()
        tmp.look(at: look, from: eye, relativeTo: nil)
        camera.move(to: tmp.transform, relativeTo: nil,
                    duration: 0.55, timingFunction: .easeInOut)
    }

    /// 「我的爱车」同款俯视图：0.8s 缓动把相机切到车顶正上方（方位角保持不变）。
    /// 仰角取 87° 而非 90°，避免正好处于轨道相机万向节奇异点。
    public func setTopView(animated: Bool = true) {
        animateCameraTo(elevation: 1.518, duration: animated ? 0.8 : 0)
    }

    /// 相机目标位补间：计算目标轨道位（含自动取景闭式解），再用 RealityKit
    /// move(to:timingFunction:) 做缓动过渡。轨道状态字段同步更新，
    /// 保证动画结束后用户的拖拽/捏合从当前位置无跳变地继续。
    private func animateCameraTo(azimuth: Float? = nil, elevation: Float? = nil,
                                 radius: Float? = nil, duration: Double) {
        guard let camera = cameraEntity else { return }
        if let a = azimuth { orbitAzimuth = a }
        if let e = elevation { orbitElevation = e }
        if let r = radius {
            orbitRadius = min(max(r, 1.2), 12)
            autoFrame = false
        } else {
            autoFrame = true
        }
        let radius = autoFrame ? fittedRadius() : orbitRadius
        orbitRadius = radius
        let ce = cos(orbitElevation)
        let target = orbitTarget
        let pos = SIMD3<Float>(
            target.x + radius * ce * sin(orbitAzimuth),
            target.y + radius * sin(orbitElevation),
            target.z + radius * ce * cos(orbitAzimuth)
        )
        guard duration > 0 else {
            camera.look(at: target, from: pos, relativeTo: nil)
            return
        }
        // 用临时实体求出目标朝向（look 语义与 applyOrbitCamera 完全一致），再做缓动
        let tmp = Entity()
        tmp.look(at: target, from: pos, relativeTo: nil)
        camera.move(to: tmp.transform, relativeTo: nil, duration: duration, timingFunction: .easeInOut)
    }

    /// 当前旋转角度下「整车完整入画」所需的最小相机距离（闭式解）。
    ///
    /// 推导：相机位于 `target + r * dir`，朝向 `-dir`。对任意顶点 p，令
    /// `rel = p - target`，`dir = (ce·sin az, se, ce·cos az)`，
    /// `right = (cos az, 0, -sin az)`，`up = (-se·sin az, ce, -se·cos az)`（相机基），则
    /// 该点沿视线的深度 `d = r - rel·dir`，屏幕坐标 `x = rel·right / (d·tanH)`、
    /// `y = rel·up / (d·tanV)`。完整入画要求
    /// `d ≥ max(|rel·right|/tanH, |rel·up|/tanV)`，即
    /// **`r ≥ rel·dir + max(|rel·right|/tanH, |rel·up|/tanV)`**。
    /// 对所有代表点取最大值即为最小可行半径。
    ///
    /// 1.1.4-b109：这是「空气墙」（ARView 视口边界）的根治方案 ——
    /// 之前用固定半径 2.12，旋转到正对车头/车尾时车模下部超出视口 20~28% 被裁掉。
    private func fittedRadius() -> Float {
        guard !fitPoints.isEmpty else { return Self.defaultRadius }
        // 视口宽高比：舞台高 200pt，宽为设备宽减去左右 padding（20+20）。
        // bounds 尚未就绪时按常见 iPhone 宽度兜底。
        let w: Float = bounds.width > 0 ? Float(bounds.width) : 350
        let h: Float = bounds.height > 0 ? Float(bounds.height) : 200
        // 1.24：intro 模式按「主页舞台」宽高比取景，再按全屏/舞台高度比放大距离，
        // 保证车模在全屏画布上的像素尺寸与主页车模区一致。
        let intro = introStageRect
        let fitW: Float = (intro.map { $0.width > 0 ? Float($0.width) : w }) ?? w
        let fitH: Float = (intro.map { $0.height > 0 ? Float($0.height) : h }) ?? h
        let aspect = max(fitW / max(fitH, 1), 0.5)
        let tanV = tan(Self.defaultFOV * 0.5 * .pi / 180)
        let tanH = tanV * aspect

        let az = orbitAzimuth, se = sin(orbitElevation), ce = cos(orbitElevation)
        let dir = SIMD3<Float>(ce * sin(az), se, ce * cos(az))
        let right = SIMD3<Float>(cos(az), 0, -sin(az))
        let up = SIMD3<Float>(-se * sin(az), ce, -se * cos(az))
        let target = orbitTarget
        let near: Float = 0.05

        var need: Float = 0
        for p in fitPoints {
            let rel = p - target
            let a = rel.x * dir.x + rel.y * dir.y + rel.z * dir.z
            let b = abs(rel.x * right.x + rel.y * right.y + rel.z * right.z)
            let c = abs(rel.x * up.x + rel.y * up.y + rel.z * up.z)
            // 水平 / 垂直两个方向各自要求的深度，取更大者
            let d = max(b / tanH, c / tanV)
            need = max(need, a + d)
        }
        // 还要保证所有点都在相机前方（深度 > near）
        var maxA: Float = -.greatestFiniteMagnitude
        for p in fitPoints {
            let rel = p - target
            maxA = max(maxA, rel.x * dir.x + rel.y * dir.y + rel.z * dir.z)
        }
        need = max(need, maxA + near + 0.02)
        let baseR = min(max(need * Self.fitMargin, Self.fitMinRadius), 12)
        if let intro = introStageRect, intro.height > 0 {
            // 全屏高度 / 舞台高度：放大距离抵消更大的画布，保持车模像素尺寸不变
            return baseR * Float(UIScreen.main.bounds.height / intro.height)
        }
        return baseR
    }

    private func applyOrbitCamera() {
        // 座舱第一视角是固定机位，任何轨道取景重算都不得覆盖它。
        guard viewMode == .exterior else { return }
        guard let camera = cameraEntity else { return }
        // 1.1.4-b109：旋转时按当前角度闭式求解最小可行半径，保证整车完整入画。
        let radius = autoFrame ? fittedRadius() : orbitRadius
        orbitRadius = radius
        let ce = cos(orbitElevation)
        var target = orbitTarget
        if let intro = introStageRect, intro.height > 0 {
            let sh = CGFloat(max(UIScreen.main.bounds.height, 1))
            let yFrac = Float((intro.origin.y + intro.height * 0.5) / sh)
            let visH = 2 * radius * tan(Self.defaultFOV * 0.5 * .pi / 180)
            let se = sin(orbitElevation)
            let up = SIMD3<Float>(-se * sin(orbitAzimuth), ce, -se * cos(orbitAzimuth))
            target += up * ((yFrac - 0.5) * visH)
        }
        let pos = SIMD3<Float>(
            target.x + radius * ce * sin(orbitAzimuth),
            target.y + radius * sin(orbitElevation),
            target.z + radius * ce * cos(orbitAzimuth)
        )
        camera.look(at: target, from: pos, relativeTo: nil)
    }

    // MARK: 1.22 驶入动画（启动 / 换车型触发）
    /// 车模从远处沿弧线 easeOut 推进到展示位，观感对齐云端 viewer.js 的 driveIn。
    /// 用 CADisplayLink 逐帧改轨道相机；用户一上手拖拽立即打断，不抢手势。
    public func playDriveInIfNeeded(animated: Bool = true) {
        guard !isRetired, !suppressAutoPresentation, viewMode == .exterior, cameraEntity != nil else { return }
        cancelDriveIn()
        cancelInertia()
        let finalAz = Self.defaultAzimuth
        let finalR = fittedRadius()
        autoFrame = false
        if !animated {
            orbitAzimuth = finalAz
            orbitElevation = Self.defaultElevation
            orbitRadius = finalR
            autoFrame = true
            applyOrbitCamera()
            return
        }
        driveInFromAz = finalAz - 0.35          // 从侧前方入画（对齐云端 -0.30 rad）
        driveInToAz = finalAz
        let maxR: Float = introStageRect == nil ? 12 : 40
        driveInFromRadius = min(finalR * (introStageRect == nil ? 2.3 : 1.9), maxR)
        driveInToRadius = finalR
        driveInDuration = 1.65
        driveInStart = CACurrentMediaTime()
        isDriveInActive = true
        orbitAzimuth = driveInFromAz
        orbitElevation = Self.defaultElevation
        orbitRadius = driveInFromRadius
        applyOrbitCamera()
        let link = CADisplayLink(target: self, selector: #selector(stepDriveIn))
        link.add(to: .main, forMode: .common)
        driveInDisplayLink = link
    }

    @objc private func stepDriveIn() {
        guard isDriveInActive, !isRetired else { cancelDriveIn(); return }
        let t = min(1, (CACurrentMediaTime() - driveInStart) / driveInDuration)
        let e = Float(1 - pow(1 - t, 3))          // easeOutCubic：快进慢停
        orbitAzimuth = driveInFromAz + (driveInToAz - driveInFromAz) * e
        orbitRadius = driveInFromRadius + (driveInToRadius - driveInFromRadius) * e
        applyOrbitCamera()
        if t >= 1 {
            cancelDriveIn()
            orbitAzimuth = driveInToAz
            orbitRadius = driveInToRadius
            autoFrame = true
            applyOrbitCamera()
            refreshFrozenSnapshot()
        }
    }

    func cancelDriveIn() {
        driveInDisplayLink?.invalidate()
        driveInDisplayLink = nil
        isDriveInActive = false
    }

    // MARK: 1.22 拖拽惯性（对齐云端 OrbitControls damping）
    /// 用户拖拽松手时把速度交给这里，按指数阻尼衰减，模拟云端丝滑惯手感。
    func notePanVelocity(az: Float, el: Float) {
        inertiaAzVelocity = az
        inertiaElVelocity = el
    }

    func startInertia() {
        guard !isRetired, viewMode == .exterior else { return }
        guard abs(inertiaAzVelocity) > 0.05 || abs(inertiaElVelocity) > 0.05 else {
            cancelInertia(); return
        }
        inertiaLastTime = CACurrentMediaTime()
        inertiaDisplayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(stepInertia))
        link.add(to: .main, forMode: .common)
        inertiaDisplayLink = link
    }

    @objc private func stepInertia() {
        guard !isRetired, !renderSuspended else { cancelInertia(); return }
        let now = CACurrentMediaTime()
        let dt = min(max(now - inertiaLastTime, 0), 0.05)
        inertiaLastTime = now
        orbitAzimuth += inertiaAzVelocity * Float(dt)
        orbitElevation = min(max(orbitElevation + inertiaElVelocity * Float(dt), -0.03), 0.60)
        applyOrbitCamera()
        let decay = exp(-6.5 * dt)               // ~0.5s 衰减到 4%
        inertiaAzVelocity *= Float(decay)
        inertiaElVelocity *= Float(decay)
        if abs(inertiaAzVelocity) < 0.02 && abs(inertiaElVelocity) < 0.02 {
            cancelInertia()
        }
    }

    func cancelInertia() {
        inertiaDisplayLink?.invalidate()
        inertiaDisplayLink = nil
        inertiaAzVelocity = 0
        inertiaElVelocity = 0
    }

    /// 用户开始拖拽：立刻打断驶入与惯性，避免和手势抢相机。
    func interruptAutoMotion() {
        cancelDriveIn()
        cancelInertia()
        noteUserOrbitInteraction()
    }

    // MARK: 模型加载（后台解析 → 主线程挂载）

    /// 在后台线程调用：解析 .rk.json/.rk.bin、构建全部实体与材质，返回已组装的车模。
    /// 不接触任何视图/场景状态，可在任意队列安全调用。
    /// - Parameter name: 资源名（不带扩展名，对应 EadoPlus2022.rk.json / .rk.bin）
    public static func buildCarModel(named name: String) -> RKCarModel? {
        // 1.5.0 起：「我的爱车」GLB 官方车模（c281/c589/s311 等，model3DName 带 .glb 后缀）
        // 走零依赖 GLB 解析器，产出与 .rk 管线同结构且带门窗/尾门/天窗/车轮联动的车模。
        if name.hasSuffix(".glb") {
            return GLBCarModelLoader.load(named: String(name.dropLast(4)))
        }
        // .rk 官方全件模（EadoPlus2022 / EadoPlus2022Gray）：
        // 只要求清单存在：几何文件由 manifest.geometryFile 指定，
        // 配色变体（如灰色逸动 EadoPlus2022Gray）复用同一份 .rk.bin，
        // 因此这里不能按 name 强制要求 "<name>.rk.bin" 存在（否则灰色款加载失败）。
        guard let jsonURL = Bundle.main.url(forResource: "\(name).rk", withExtension: "json") else {
            return nil
        }
        do {
            let jsonData = try Data(contentsOf: jsonURL)
            let manifest = try JSONDecoder().decode(RKManifest.self, from: jsonData)
            let geoName = manifest.geometryFile.isEmpty ? "\(name).rk.bin" : manifest.geometryFile
            guard let binURL = Bundle.main.url(forResource: (geoName as NSString).deletingPathExtension,
                                               withExtension: (geoName as NSString).pathExtension) else {
                return nil
            }
            let binData = try Data(contentsOf: binURL)
            return try buildFromManifest(manifest, binData: binData)
        } catch {
            return nil
        }
    }

    private static func buildFromManifest(_ manifest: RKManifest, binData: Data) throws -> RKCarModel {
        // 预加载贴图（按文件名缓存）。XcodeGen 通常会把 Resources 扁平化进 bundle 根，
        // 但为稳妥，先按裸名查找，失败再回退到 tex/ 子目录。
        var textures: [String: TextureResource] = [:]
        for mat in manifest.materials {
            if let texName = mat.texture, textures[texName] == nil {
                if let url = Self.textureURL(named: texName) {
                    textures[texName] = try? TextureResource.load(contentsOf: url)
                }
            }
        }

        let carRoot = Entity()
        carRoot.name = "carRoot"
        var groupEntities: [String: Entity] = [:]
        var partEntities: [CarPart: Entity] = [:]
        var windowEntities: [CarPart: Entity] = [:]
        var handleEntities: [CarPart: Entity] = [:]
        var wheelEntities: [WheelPosition: Entity] = [:]
        var lightEntities: [LightGroup: [Entity]] = [:]
        var doorTilt: [CarPart: Float] = [:]
        var windowRest: [CarPart: SIMD3<Float>] = [:]
        var windowOpen: [CarPart: SIMD3<Float>] = [:]
        var windowTilt: [CarPart: Float] = [:]
        var handleTilt: [CarPart: Float] = [:]

        func groupEntity(_ name: String) -> Entity {
            if let e = groupEntities[name] { return e }
            let g = manifest.groups[name]!
            let e = Entity()
            e.name = name
            if let parent = g.parent {
                let pe = groupEntity(parent)          // 递归确保父组已创建
                // 子组（车窗/把手）顶点相对「自身组 position」烘焙，
                // 实体须放在该偏移上，否则玻璃/把手会错位到车门板上
                e.position = Self.v3(g.position)
                pe.addChild(e)
            } else {
                e.position = Self.v3(g.position)
                carRoot.addChild(e)
            }
            groupEntities[name] = e
            return e
        }

        // glb 自带的假地面阴影面片（C211_Tex_Shadow，tex_4 半透明贴图）在
        // RealityKit 下渲染成发白面片，且与本 App 纯净卡片背景不搭：
        // 直接不渲染，车模悬浮于干净背景上。
        let skippedMaterials: Set<String> = ["C211_Tex_Shadow"]
        for part in manifest.parts {
            if skippedMaterials.contains(manifest.materials[part.material].name) { continue }
            let ge = groupEntity(part.group)
            let model = try buildModelEntity(part: part, manifest: manifest, data: binData, textures: textures)
            ge.addChild(model)

            if let cp = partToCarPart[part.group] {
                partEntities[cp] = ge
            }
            if let cp = windowGroupToPart[part.group] {
                windowEntities[cp] = ge
            }
            if let cp = handleGroupToPart[part.group] {
                handleEntities[cp] = ge
            }
            if part.isLight {
                // 所有自发光灯件默认隐藏，只有归入「可点亮分组」的才在对应状态下显示。
                // 未分组件（如门迎宾灯 Light_*_LOn_Door_*、DRL）默认不显示，
                // 否则会在车身两侧常驻两块多余灯光（1.1.4 实机反馈）。
                model.isEnabled = false
                if let lg = lightGroupFor(name: part.name) {
                    lightEntities[lg, default: []].append(model)
                }
            }
        }

        // 世界几何数据（自动取景用）：顶点坐标 + 所属组（含父链）的 position 偏移
        // 组层级：车门 / 尾门 / 天车 / 车轮 / 车窗 / 把手；车窗与把手是车门的子节点，
        // 其实体挂在父组下，因此世界偏移需要沿 parent 链累加。
        func groupWorldOffset(_ name: String) -> SIMD3<Float> {
            var sum = SIMD3<Float>(repeating: 0)
            var cur: String? = name
            var guardCount = 0
            while let g = cur, guardCount < 8 {
                guardCount += 1
                guard let def = manifest.groups[g] else { break }
                let p = def.position
                sum += SIMD3<Float>(Float(p[0]), Float(p[1]), Float(p[2]))
                cur = def.parent
            }
            return sum
        }
        var boundsMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var boundsMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        // 取景代表点：按「方位角(96 格) × 高度(8 层)」分格，每格保留半径最大的顶点。
        // 这样任意旋转角度下都能用 768 个点闭式求解最小可行相机距离（见 fittedRadius）。
        let fitBuckets = 96, fitLayers = 8
        var fitBest = [Float](repeating: -1, count: fitBuckets * fitLayers)
        var fitReps = [SIMD3<Float>](repeating: .zero, count: fitBuckets * fitLayers)
        // 遍历全部顶点求世界包围盒（仅用于把相机注视点对准车体几何中心）
        for part in manifest.parts {
            if skippedMaterials.contains(manifest.materials[part.material].name) { continue }
            let off = groupWorldOffset(part.group)
            let vc = part.vertexCount
            let base = part.positionOffset
            for i in 0..<vc {
                let o = base + i * 12
                guard o + 12 <= binData.count else { break }
                let x = Float(bitPattern: UInt32(binData[o]) | (UInt32(binData[o+1]) << 8)
                    | (UInt32(binData[o+2]) << 16) | (UInt32(binData[o+3]) << 24))
                let y = Float(bitPattern: UInt32(binData[o+4]) | (UInt32(binData[o+5]) << 8)
                    | (UInt32(binData[o+6]) << 16) | (UInt32(binData[o+7]) << 24))
                let z = Float(bitPattern: UInt32(binData[o+8]) | (UInt32(binData[o+9]) << 8)
                    | (UInt32(binData[o+10]) << 16) | (UInt32(binData[o+11]) << 24))
                let wx = x + off.x, wy = y + off.y, wz = z + off.z
                boundsMin.x = min(boundsMin.x, wx); boundsMax.x = max(boundsMax.x, wx)
                boundsMin.y = min(boundsMin.y, wy); boundsMax.y = max(boundsMax.y, wy)
                boundsMin.z = min(boundsMin.z, wz); boundsMax.z = max(boundsMax.z, wz)
            }
        }
        // 用已求得的包围盒中心重算代表点（第二遍，只做分格，不做包围盒）
        let fitCenter = (boundsMin + boundsMax) / 2
        let ySpan = max(boundsMax.y - boundsMin.y, 1e-5)
        for part in manifest.parts {
            if skippedMaterials.contains(manifest.materials[part.material].name) { continue }
            let off = groupWorldOffset(part.group)
            let vc = part.vertexCount
            let base = part.positionOffset
            for i in 0..<vc {
                let o = base + i * 12
                guard o + 12 <= binData.count else { break }
                let x = Float(bitPattern: UInt32(binData[o]) | (UInt32(binData[o+1]) << 8)
                    | (UInt32(binData[o+2]) << 16) | (UInt32(binData[o+3]) << 24))
                let y = Float(bitPattern: UInt32(binData[o+4]) | (UInt32(binData[o+5]) << 8)
                    | (UInt32(binData[o+6]) << 16) | (UInt32(binData[o+7]) << 24))
                let z = Float(bitPattern: UInt32(binData[o+8]) | (UInt32(binData[o+9]) << 8)
                    | (UInt32(binData[o+10]) << 16) | (UInt32(binData[o+11]) << 24))
                let p = SIMD3<Float>(x + off.x, y + off.y, z + off.z)
                let rel = p - fitCenter
                let azf = atan2(rel.x, rel.z)
                var bi = Int((azf + .pi) / (2 * .pi) * Float(fitBuckets))
                bi = min(max(bi, 0), fitBuckets - 1)
                var li = Int((p.y - boundsMin.y) / ySpan * Float(fitLayers))
                li = min(max(li, 0), fitLayers - 1)
                let k = bi * fitLayers + li
                let r2 = rel.x * rel.x + rel.y * rel.y + rel.z * rel.z
                if r2 > fitBest[k] { fitBest[k] = r2; fitReps[k] = p }
            }
        }
        var fitPoints: [SIMD3<Float>] = []
        fitPoints.reserveCapacity(fitBuckets * fitLayers)
        for k in 0..<(fitBuckets * fitLayers) where fitBest[k] >= 0 {
            fitPoints.append(fitReps[k])
        }

        // 动画参数
        for (gname, g) in manifest.groups {
            if let cp = partToCarPart[gname], cp != .trunk, cp != .sunroof {
                doorTilt[cp] = Float(g.openTiltDeg ?? 0) * (.pi / 180)
            }
        }
        if let g = manifest.groups["trunk"] {
            doorTilt[.trunk] = Float(g.openTiltDeg ?? 0) * (.pi / 180)
        }
        var sunroofRest: SIMD3<Float> = .zero
        var sunroofOpen: SIMD3<Float> = .zero
        var sunroofTilt: Float = 0
        if let g = manifest.groups["sunroof"] {
            sunroofRest = Self.v3(g.position)
            sunroofOpen = Self.v3(g.openPosition ?? g.position)
            sunroofTilt = Float(g.openTiltDeg ?? 0) * (.pi / 180)
        }
        for (gname, cp) in windowGroupToPart {
            if let g = manifest.groups[gname] {
                windowRest[cp] = Self.v3(g.position)
                windowOpen[cp] = Self.v3(g.openPosition ?? g.position)
                windowTilt[cp] = Float(g.openTiltDeg ?? 0) * (.pi / 180)
            }
        }
        for (gname, cp) in handleGroupToPart {
            if let g = manifest.groups[gname] {
                handleTilt[cp] = Float(g.openTiltDeg ?? 0) * (.pi / 180)
            }
        }
        for (gname, wp) in [("wheelFL", WheelPosition.frontLeft), ("wheelFR", WheelPosition.frontRight),
                            ("wheelBL", WheelPosition.rearLeft), ("wheelBR", WheelPosition.rearRight),
                            ("wheelB", WheelPosition.rearLeft), ("wheelB", WheelPosition.rearRight)] {
            if let ge = groupEntities[gname] {
                wheelEntities[wp] = ge
            }
        }
        var seenWheels = Set<ObjectIdentifier>()
        var uniqueWheels: [Entity] = []
        for w in wheelEntities.values {
            let id = ObjectIdentifier(w)
            if seenWheels.insert(id).inserted { uniqueWheels.append(w) }
        }

        // 旧版 .rk 全件模无独立座舱几何：座舱根用空实体兜底，
        // 车内视角（若有入口）将显示空白，外观模式仍正常显示整车。
        let interiorFallback = Entity()
        interiorFallback.name = "interiorRoot_fallback"
        interiorFallback.isEnabled = false
        let extCenter = (boundsMin + boundsMax) / 2
        let extRadius = max(0.5 * simd_length(boundsMax - boundsMin), 0.5)
        return RKCarModel(root: carRoot, partEntities: partEntities, windowEntities: windowEntities,
                          handleEntities: handleEntities, wheelEntities: wheelEntities,
                          uniqueWheels: uniqueWheels, lightEntities: lightEntities,
                          doorTilt: doorTilt, sunroofRest: sunroofRest, sunroofOpen: sunroofOpen,
                          sunroofTilt: sunroofTilt, windowRest: windowRest, windowOpen: windowOpen,
                          windowTilt: windowTilt, handleTilt: handleTilt,
                          boundsMin: boundsMin, boundsMax: boundsMax,
                          fitPoints: fitPoints,
                          interiorRoot: interiorFallback, exteriorRoot: carRoot,
                          interiorCenter: extCenter, interiorRadius: extRadius,
                          interiorEye: SIMD3<Float>(0, extCenter.y + 0.25, extCenter.z - 0.6),
                          interiorLookAt: SIMD3<Float>(0, extCenter.y + 0.1, extCenter.z + 1.2))
    }

    private static func buildModelEntity(part: RKPartDef, manifest: RKManifest, data: Data,
                                         textures: [String: TextureResource]) throws -> ModelEntity {
        let vc = part.vertexCount
        let ic = part.indexCount

        let posFloats = data.subdata(in: part.positionOffset..<(part.positionOffset + vc * 3 * 4))
            .withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(vc)
        for i in 0..<vc { positions.append(SIMD3<Float>(posFloats[i*3], posFloats[i*3+1], posFloats[i*3+2])) }

        var normals: [SIMD3<Float>]?
        if let no = part.normalOffset {
            let nFloats = data.subdata(in: no..<(no + vc * 3 * 4)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            normals = []
            normals!.reserveCapacity(vc)
            for i in 0..<vc { normals!.append(SIMD3<Float>(nFloats[i*3], nFloats[i*3+1], nFloats[i*3+2])) }
        }
        var uvs: [SIMD2<Float>]?
        if let uo = part.uvOffset {
            let uFloats = data.subdata(in: uo..<(uo + vc * 2 * 4)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            uvs = []
            uvs!.reserveCapacity(vc)
            for i in 0..<vc { uvs!.append(SIMD2<Float>(uFloats[i*2], uFloats[i*2+1])) }
        }
        let indices = data.subdata(in: part.indexOffset..<(part.indexOffset + ic * 4))
            .withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }

        var descriptor = MeshDescriptor(name: part.name)
        descriptor.positions = MeshBuffers.Positions(positions)
        if let normals { descriptor.normals = MeshBuffers.Normals(normals) }
        if let uvs { descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs) }
        descriptor.primitives = .triangles(indices)
        descriptor.materials = .allFaces(0)
        let mesh = try MeshResource.generate(from: [descriptor])

        let mat = makeMaterial(manifest.materials[part.material], textures: textures)
        return ModelEntity(mesh: mesh, materials: [mat])
    }

    private static func makeMaterial(_ def: RKMaterialDef, textures: [String: TextureResource]) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        let c = def.baseColorSRGB
        let lowerName = def.name.lowercased()
        let isGlass = lowerName.contains("glass") || lowerName.contains("window")

        // 1.14.6 漫画主题：车模卡通化——车漆平涂漫画红、去金属/清漆、高粗糙度的赛璐璐质感。
        // 玻璃仍保留半透明（否则整车变实心红块），轮胎/内饰保留原色以维持可辨识度。
        let comic = SharedStore.loadMythTheme()?.isComic == true
        if comic {
            let isPaintLike = lowerName.contains("carpaint") || lowerName.contains("car_paint")
                || lowerName.contains("cp_m") || lowerName.contains("black_ref")
            var baseAlpha: CGFloat = c.count > 3 ? c[3] : 1
            if def.blend, def.texture == nil { baseAlpha = isGlass ? 0.72 : 0.4 }
            if isPaintLike {
                // 车漆：漫画红/黄撞色平涂（用素材 index 交替，制造双色块面感）
                let comicTint: UIColor = lowerName.contains("black_ref")
                    ? UIColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1)   // 黑描边块
                    : UIColor(red: 0.90, green: 0.20, blue: 0.16, alpha: 1)    // 漫画红
                m.baseColor = .init(tint: comicTint.withAlphaComponent(baseAlpha))
                m.metallic = .init(floatLiteral: 0)
                m.roughness = .init(floatLiteral: 0.85)
                m.clearcoat = 0.0
            } else {
                m.baseColor = .init(tint: UIColor(red: CGFloat(c[0]), green: CGFloat(c[1]),
                                                  blue: CGFloat(c[2]), alpha: baseAlpha))
                m.metallic = .init(floatLiteral: 0)
                m.roughness = .init(floatLiteral: 0.9)
            }
            if let e = def.emissiveSRGB, !e.isEmpty {
                m.emissiveColor = .init(color: UIColor(red: CGFloat(e[0]), green: CGFloat(e[1]),
                                                       blue: CGFloat(e[2]), alpha: 1))
                m.emissiveIntensity = 1.2
            }
            if let tn = def.texture, let tex = textures[tn], !isPaintLike {
                m.baseColor.texture = .init(tex)
            }
            if def.blend { m.blending = .transparent(opacity: 1.0) }
            if def.doubleSided { m.faceCulling = .none }
            return m
        }
        // 无贴图的透明件（车窗玻璃 / 灯罩玻璃）给固定半透明，呈现玻璃质感
        // 玻璃件用更高不透明度（0.72），压暗后的基色才能读成「深色玻璃」而不是「透明片」
        var baseAlpha: CGFloat = 1
        if def.blend && def.texture == nil {
            baseAlpha = isGlass ? 0.72 : 0.4
        } else if c.count > 3 {
            baseAlpha = c[3]
        }
        let tint = UIColor(red: CGFloat(c[0]), green: CGFloat(c[1]), blue: CGFloat(c[2]),
                          alpha: baseAlpha)
        m.baseColor = .init(tint: tint)
        m.metallic = .init(floatLiteral: Float(def.metallic))
        m.roughness = .init(floatLiteral: Float(def.roughness))
        // 金属度钳制：无环境光（IBL）时，metallic≈1 的金属件没有可反射的光源，
        // 会直接渲染成黑块（轮毂、饰条、logo 全部发黑）。
        // iOS 18+ 通过 EnvironmentResource 挂载程序化影棚环境图后无需降级；
        // iOS 15–17 无 IBL 时把金属度压到 0.25 并同步提高粗糙度，
        // 让金属件退回「漫反射高光」表现，不再出现黑块。
        if !Self.hasImageBasedLight, def.metallic > 0.3 {
            m.metallic = .init(floatLiteral: 0.25)
            m.roughness = .init(floatLiteral: min(1.0, Float(def.roughness) * 1.4 + 0.12))
        }
        // 车漆清漆层（clearcoat）：官方展厅模的实车质感来自这一层，
        // 没有它金属/车漆面会显得「塑料」，加一层薄清漆立刻有影棚级高光。
        // 覆盖范围：车漆主件（carpaint / car_paint）、官方模的 CP 车漆层、
        // 以及 UNI-K 的 black_ref 车门大面（与车漆同色的覆盖件），
        // 否则同一台车上会出现「车身发亮、门板发塑料」的不一致。
        let isPaintLike = lowerName.contains("carpaint")
            || lowerName.contains("car_paint")
            || lowerName.contains("cp_m")
            || lowerName.contains("black_ref")
        if isPaintLike {
            m.clearcoat = 0.9
            m.clearcoatRoughness = 0.06
        }
        if let e = def.emissiveSRGB, !e.isEmpty {
            let ec = UIColor(red: CGFloat(e[0]), green: CGFloat(e[1]), blue: CGFloat(e[2]),
                            alpha: CGFloat(e.count > 3 ? e[3] : 1))
            m.emissiveColor = .init(color: ec)
            m.emissiveIntensity = 1.6
        }
        if let tn = def.texture, let tex = textures[tn] {
            m.baseColor.texture = .init(tex)
        }
        // 玻璃/灯罩等半透明件：无论是否带贴图，都启用透明混合，
        // 否则 baseColor 的 alpha 会被默认不透明混合忽略，玻璃变成实心。
        if def.blend {
            m.blending = .transparent(opacity: 1.0)
        }
        if def.doubleSided { m.faceCulling = .none }
        return m
    }

    private static func lightGroupFor(name: String) -> LightGroup? {
        // 1.1.4 实机反馈：逸动车身两侧各有一块多余灯光 —— 来源是门迎宾灯
        // （Light_L_LOn_Door_FL / Light_R_LOn_Door_FR）。官方展厅模的迎宾灯只在
        // 解锁瞬间闪一下，常亮非常违和，因此这里**不再**给 doorLight 组任何灯件，
        // 车门/门把手的状态由开合动画与弹起表现。
        // 仅主大灯进入 headlight 组；DRL / 左右示宽(LOn_Ext) 也不点亮，
        // 否则车身两侧会出现多余光带。
        if name.contains("HL_LOn") { return .headlight }
        if name.contains("DRL_LOn") { return .headlight }   // 日行灯随大灯一起点亮
        if name.contains("TL_LOn") { return .taillight }
        if name.contains("BL_LOn") { return .brake }
        return nil
    }

    /// 主线程挂载已构建的车模，索引部件、应用初始状态。
    @discardableResult
    public func attach(_ build: RKCarModel) -> Bool {
        clearModel()
        carRoot = build.root
        partEntities = build.partEntities
        windowEntities = build.windowEntities
        handleEntities = build.handleEntities
        wheelEntities = build.wheelEntities
        uniqueWheels = build.uniqueWheels
        lightEntities = build.lightEntities
        doorTilt = build.doorTilt
        sunroofRest = build.sunroofRest
        sunroofOpen = build.sunroofOpen
        sunroofTilt = build.sunroofTilt
        windowRest = build.windowRest
        windowOpen = build.windowOpen
        windowTilt = build.windowTilt
        handleTilt = build.handleTilt
        sceneAnchor?.addChild(build.root)
        availableParts = Set(partEntities.keys)
        hasWindows = !windowEntities.isEmpty
        hasLights = !lightEntities.isEmpty
        hasWheels = !uniqueWheels.isEmpty
        applyLockState(animated: false)
        applyLightState(animated: false)
        // 记录包围盒，并把注视点移到车模几何中心（仅用于对准，不约束车模尺寸）
        //
        // 1.1.4-b108：逸动PLUS 车模的 `Light_HL_LOn_Ext`（左前大灯）在**原始资产**里
        // 是一个「灯光光锥」特效网格（源 DAE 的 node matrix scale=2.013 / z偏移=3.94 为异常值），
        // 144 个顶点被拉伸到车头前方 1.7m 处（z=2.7692）。它有两个害处：
        //   ① 把包围盒车长从真实的 2.20 虚高到 3.88（+66%），注视点被推到 z=0.83；
        //   ② 修正 z 之后它塌成一片横跨车宽的**垂直薄片**，正视图下就是那面
        //      「切割车身的世界墙」（材质半透明发光，视觉上横切车头前部）。
        // 该特效网格已在**资产层**（.rk.bin / .rk.json）整体移除，
        // 此处读到的包围盒即为真实车体尺寸（z ∈ [-1.10, 1.10]，中心 z=0）。
        modelBoundsMin = build.boundsMin
        modelBoundsMax = build.boundsMax
        orbitTarget = (build.boundsMin + build.boundsMax) / 2
        // 1.1.4-b109：取景代表点就位，随后 applyOrbitCamera 按当前角度闭式求解半径，
        // 保证旋转到任何方位角车模都完整入画（消除视口这道「空气墙」）。
        fitPoints = build.fitPoints
        // 座舱分组与车内视角参数就位
        interiorRoot = build.interiorRoot
        exteriorRoot = build.exteriorRoot
        interiorCenter = build.interiorCenter
        interiorRadius = build.interiorRadius
        interiorEye = build.interiorEye
        interiorLookAt = build.interiorLookAt
        // 1.6.0：内外几何均常驻显示，视角切换只动相机。
        // 旧版把 interiorRoot 默认 isEnabled=false，导致车外看进去是空壳。
        exteriorRoot?.isEnabled = true
        interiorRoot?.isEnabled = true
        viewMode = .exterior
        autoFrame = true
        setCameraFOV(Self.defaultFOV)
        applyOrbitCamera()
        // 1.14.0：模型就位后异步预缓存一张快照，供滚动冻结期顶替渲染
        refreshFrozenSnapshot()
        // 1.22：启动 / 换车型 → 车模从远处驶入停稳（与云端观感一致）
        playDriveInIfNeeded(animated: true)
        return true
    }

    /// 1.14.0：异步截取当前画面缓存为静态视图。iOS 26 SDK 的 snapshot 改为
    /// completion 回调形式，这里在主线程完成后把它盖到 ARView 上（平时隐藏）。
    private func refreshFrozenSnapshot() {
        arView.snapshot(saveToHDR: false) { [weak self] img in
            guard let self, let img else { return }
            DispatchQueue.main.async {
                guard !self.isRetired else { return }
                self.frozenSnapshot?.removeFromSuperview()
                let iv = UIImageView(image: img)
                iv.frame = self.bounds
                iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                iv.contentMode = .scaleAspectFit
                iv.backgroundColor = .clear
                iv.isUserInteractionEnabled = false
                iv.isHidden = true
                self.insertSubview(iv, aboveSubview: self.arView)
                self.frozenSnapshot = iv
            }
        }
    }

    /// 1.20 小组件车模：把当前 ARView 画面截成 PNG（供离屏渲染器存共享容器）。
    public func snapshotForWidget(completion: @escaping (UIImage?) -> Void) {
        arView.snapshot(saveToHDR: false) { img in
            DispatchQueue.main.async { completion(img) }
        }
    }

    /// 1.21 小组件车模（可靠版）：在「真正在 window 上渲染」的车模上调用。
    /// 临时切到固定角度 → 等渲染 → 截图存 App Group → 恢复用户原来的相机。
    /// 离屏 ARView 没有渲染帧，必须复用首页已挂载的车模，这是关键。
    public func captureWidgetSnapshot() {
        guard !isRetired, arView.window != nil else { return }
        // 保存当前相机状态
        let oldAz = orbitAzimuth, oldEl = orbitElevation, oldR = orbitRadius
        let oldAuto = autoFrame
        let oldMode = viewMode
        // 固定角度（对齐旧 2D 小组件图的斜俯视侧视）
        // 设 lastUserOrbitTime 为当前时间 → 自转自动暂停 5 秒，足够完成截图
        lastUserOrbitTime = CACurrentMediaTime()
        if viewMode != .exterior { viewMode = .exterior }
        setOrbit(azimuth: 2.35, elevation: 0.52, radius: 4.6)
        // 等两帧让 Metal 完成渲染再截图
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, !self.isRetired else { return }
            self.arView.snapshot(saveToHDR: false) { [weak self] img in
                guard let self else { return }
                DispatchQueue.main.async {
                    if let img, let png = img.pngData() {
                        let s = SharedStore.loadSettings()
                        SharedStore.saveWidgetCarImage(
                            png,
                            carStyle: s.carModelStyle.rawValue,
                            wrap: SharedStore.loadCarWrap(),
                            wheel: SharedStore.loadWheelStyle(),
                            caliper: SharedStore.loadCaliperColor()
                        )
                    }
                    // 恢复用户原视角
                    self.orbitAzimuth = oldAz
                    self.orbitElevation = oldEl
                    self.orbitRadius = oldR
                    self.autoFrame = oldAuto
                    self.viewMode = oldMode
                    self.applyOrbitCamera()
                }
            }
        }
    }

    public func clearModel() {
        partEntities.removeAll()
        windowEntities.removeAll()
        handleEntities.removeAll()
        wheelEntities.removeAll()
        uniqueWheels.removeAll()
        lightEntities.removeAll()
        doorTilt.removeAll()
        windowRest.removeAll(); windowOpen.removeAll(); windowTilt.removeAll(); handleTilt.removeAll()
        partAngles.removeAll()
        carRoot?.removeFromParent()
        carRoot = nil
        fitPoints = []
        interiorRoot = nil
        exteriorRoot = nil
        viewMode = .exterior
        stopWheels()
        wheelCancellable?.cancel()
        wheelCancellable = nil
    }

    /// 1.8.0：UIViewRepresentable 被销毁时调用，彻底停掉这个 ARView 的
    /// 每帧订阅与渲染 session，并清空场景实体。
    ///
    /// 旧版没有这一步：座舱/车外切换要换 GLB 时，SwiftUI 销毁旧 ARView 并
    /// 新建一个，但旧 ARView 的 `SceneEvents.Update` 订阅仍逐帧回调，
    /// 两个 RealityKit 场景同时争用主线程 → 界面卡死（实机：UNI-V /
    /// 三代逸动 3D 档点座舱卡死，2D 档因没有已运行的 ARView 而正常）。
    public func prepareForRemoval() {
        guard !isRetired else { return }
        isRetired = true
        isShowcase = false
        showcaseCancellable?.cancel()
        showcaseCancellable = nil
        cancelDriveIn()
        cancelInertia()
        arView.session.pause()
        clearModel()
    }

    // MARK: 部件控制

    public func setPart(_ part: CarPart, open: Bool, duration: TimeInterval = 0.35) {
        if part == .sunroof {
            setSunroof(open: open, duration: duration)
            return
        }
        guard let entity = partEntities[part], let tiltDeg = doorTilt[part] else { return }
        let axis: SIMD3<Float> = (part == .trunk) ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
        let angle = open ? Float(tiltDeg) : 0
        animate(entity: entity, axis: axis, angle: angle, duration: duration)
        partAngles[part] = abs(angle)
        if lowerWindowsWithDoors, let win = windowEntities[part] {
            setWindowEntity(win, part: part, open: open, duration: duration)
        }
    }

    /// 真实车况驱动的部件开合：与手动预览不同，车窗升降**不**跟随车门，
    /// 而是完全由车窗状态字段决定（解锁一扇门不代表车窗降下）。
    public func setPartFromStatus(_ part: CarPart, open: Bool, duration: TimeInterval = 0.35) {
        let saved = lowerWindowsWithDoors
        lowerWindowsWithDoors = false
        setPart(part, open: open, duration: duration)
        lowerWindowsWithDoors = saved
    }

    private func animate(entity: Entity, axis: SIMD3<Float>, angle: Float, duration: Double) {
        var t = entity.transform
        t.rotation = simd_quatf(angle: angle, axis: axis)
        entity.move(to: t, relativeTo: entity.parent, duration: duration, timingFunction: .easeInOut)
    }

    public func setWindow(_ part: CarPart, open: Bool, duration: TimeInterval = 0.35) {
        guard let win = windowEntities[part] else { return }
        setWindowEntity(win, part: part, open: open, duration: duration)
    }

    private func setWindowEntity(_ entity: Entity, part: CarPart, open: Bool, duration: Double) {
        guard let rest = windowRest[part], let openPos = windowOpen[part], let tiltDeg = windowTilt[part] else { return }
        // 实体静止位 = 组 position（顶点相对其烘焙）；开窗平移到 openPosition（同为父门组局部坐标）
        let target = open ? openPos : rest
        let tilt = open ? Float(tiltDeg) : 0
        var t = Transform(scale: entity.transform.scale,
                          rotation: simd_quatf(angle: tilt, axis: SIMD3<Float>(0, 0, 1)),
                          translation: target)
        entity.move(to: t, relativeTo: entity.parent, duration: duration, timingFunction: .easeInOut)
    }

    private func setSunroof(open: Bool, duration: Double) {
        guard let entity = partEntities[.sunroof] else { return }
        let target = open ? sunroofOpen : sunroofRest
        let tilt = open ? sunroofTilt : 0
        var t = Transform(scale: entity.transform.scale,
                          rotation: simd_quatf(angle: tilt, axis: SIMD3<Float>(1, 0, 0)),
                          translation: target)
        entity.move(to: t, relativeTo: entity.parent, duration: duration, timingFunction: .easeInOut)
        partAngles[.sunroof] = abs(tilt)
    }

    public func setDoorOpen(_ open: Bool) {
        setPart(.doorFrontLeft, open: open); setPart(.doorFrontRight, open: open)
        setPart(.doorRearLeft, open: open); setPart(.doorRearRight, open: open)
    }
    public func setTrunkOpen(_ open: Bool) { setPart(.trunk, open: open) }
    public func setHoodOpen(_ open: Bool) { setPart(.hood, open: open) }
    public func setSunroofOpen(_ open: Bool) { setPart(.sunroof, open: open) }
    public func setChargePortOpen(_ open: Bool) { setPart(.chargePort, open: open) }

    // MARK: 门把手（解锁弹出）

    public func setHandlesOpen(_ open: Bool, duration: TimeInterval = 0.3) {
        for (part, entity) in handleEntities {
            guard let tiltDeg = handleTilt[part] else { continue }
            let tilt = open ? Float(tiltDeg) : 0
            animate(entity: entity, axis: SIMD3<Float>(0, 1, 0), angle: tilt, duration: duration)
        }
    }

    public func setUnlocked(_ unlocked: Bool, animated: Bool = true) {
        isUnlocked = unlocked
        applyLockState(animated: animated)
    }

    private func applyLockState(animated: Bool) {
        setHandlesOpen(isUnlocked, duration: animated ? 0.3 : 0.001)
    }

    // MARK: 车轮

    public func startWheels(rpm: Float = 4) {
        guard !isWheelsSpinning, !uniqueWheels.isEmpty else { return }
        isWheelsSpinning = true
        wheelRPM = rpm
        if wheelCancellable == nil {
            wheelCancellable = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] ev in
                self?.spinStep(delta: ev.deltaTime)
            }
        }
    }

    public func stopWheels() {
        isWheelsSpinning = false
    }

    private func spinStep(delta: Double) {
        guard isWheelsSpinning, !renderSuspended else { return }
        let angle = Float(delta) * wheelRPM * (2 * Float.pi / 60)
        let q = simd_quatf(angle: angle, axis: SIMD3<Float>(1, 0, 0))
        for e in uniqueWheels {
            e.setOrientation(simd_mul(q, e.orientation), relativeTo: e.parent ?? e)
        }
    }

    // MARK: 灯光控制

    public func setLights(headlight: Bool, taillight: Bool = false, brake: Bool = false) {
        lightEntities[.headlight]?.forEach { $0.isEnabled = headlight }
        lightEntities[.taillight]?.forEach { $0.isEnabled = (taillight || brake) }
        lightEntities[.brake]?.forEach { $0.isEnabled = brake }
        applyDoorLights(on: isUnlocked)
    }

    public func setLights(brakeOn: Bool) {
        setLights(headlight: false, taillight: brakeOn, brake: brakeOn)
    }

    private func applyLightState(animated: Bool) {
        setLights(headlight: false, taillight: false, brake: false)
    }

    private func applyDoorLights(on: Bool) {
        lightEntities[.doorLight]?.forEach { $0.isEnabled = on }
    }

    // MARK: 触控点控车

    /// 由屏幕坐标命中部件：用 ARView.entity(at:) 取最上层实体，向上回溯到所属功能分组。
    public func part(at point: CGPoint) -> CarPart? {
        guard let entity = arView.entity(at: point) else { return nil }
        var current: Entity? = entity
        while let e = current {
            if let p = Self.partToCarPart[e.name] { return p }
            current = e.parent
        }
        return nil
    }

    // MARK: 可访问性

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        isAccessibilityElement = true
        accessibilityLabel = "车辆 3D 模型"
        accessibilityHint = "双指旋转或缩放查看车身；控制按钮可开关车门与后备箱"
        accessibilityTraits = .none
        installScrollGuard()
    }

    /// 1.18.3「滑动框」：让外层 UIScrollView 的 pan 必须等车模 pan 失败后才识别。
    /// 这样在车模区域拖动只旋转车模，页面不再跟着滚；在车模外拖动照常滚页面。
    /// 必须在 didMoveToWindow 里做——makeUIView 阶段视图还没挂进 ScrollView 层级，
    /// 那时向上找不到父 UIScrollView（云端车模之前的半屏/带动问题同源）。
    func installScrollGuard() {
        guard window != nil, !didInstallScrollGuard, let pan = carPan else { return }
        var node: UIView? = superview
        while let cur = node {
            if let scroll = cur as? UIScrollView {
                scroll.panGestureRecognizer.require(toFail: pan)
                didInstallScrollGuard = true
                return
            }
            node = cur.superview
        }
        // 首次 didMoveToWindow 时父链偶尔还没挂全，下一轮 runloop 再兜底一次。
        DispatchQueue.main.async { [weak self] in self?.installScrollGuard() }
    }
}
