//
//  GLBCarModelLoader.swift
//  长安控车 — 「我的爱车」GLB 车模零依赖解析器
//
//  资产来源：从「我的爱车」App（com.kancher.kc2026）与「岁岁长安 v5.17」提取的 14 款长安系 3D 车模
//  （GLB 2.0 格式），已离线预处理：meshopt 压缩已解码还原、动画已剔除、
//  贴图保留 WebP（iOS 14+ ImageIO 原生解码）、顶点保留量化 SHORT/BYTE
//  （本解析器原生反量化），因此单模型体积控制在 2~6MB。
//
//  解析产物：与 Car3DView 现有 .rk 管线同一结构（RKCarModel），且**带完整联动**：
//  官方 *_P 铰链枢轴（Door_FL_P 四门 / LuggageDoor_P 尾门 / Window_T_P 天窗 /
//  Window_*_P 车窗 / Handle_*_P 把手 / Wheel_*_P 车轮）原样保留为部件实体，
//  长按点选、车况联动、车轮滚动全部可用；完整复用轨道相机与挂载系统。
//  车灯：部分车型 GLB 仍残留 LOn 自发光灯网格，CAKOCHE 编译下在解析时
//  统一跳过（见 #if CAKOCHE），车模只保留车身本体、灯呈熄灭质感。
//
//  glTF 规范要点（本文件按此实现）：
//    - 右手坐标系、+Y 向上；RealityKit 同为右手 +Y 向上，无需轴变换
//    - 节点变换：local = T * R * S（matrix 字段为列主序 4×4）
//    - UV 原点在左上（与 Metal/RealityKit 一致，无需翻转 V）
//    - KHR_mesh_quantization：normalized 分量除以 (2^(n-1)-1)（有符号）
//      或 (2^n - 1)（无符号）反量化
//

import Foundation
import RealityKit
import UIKit
import ImageIO
import CarCore

enum GLBCarModelLoader {

    enum GLBError: Error {
        case badMagic, badVersion, missingJSON, badJSON, missingBIN, badGeometry
    }

    // MARK: - 顶层入口（后台线程调用）

    /// 按资源名加载 Bundle 内的 .glb 车模（XcodeGen 打包层级可能扁平化，多路径兜底）。
    ///
    /// 配色变体约定：资源名以 `_gray` 结尾（如 `c211_gray`）→ 复用同文件车模
    /// 并对车漆整体乘一层更深的灰色调（网页版逸动 #C6C6C6 再加深）。
    static func load(named name: String) -> RKCarModel? {
        var res = name
        var tint: SIMD4<Float>? = nil
        if res.hasSuffix("_gray") {
            res = String(res.dropLast(5))
            // 线性空间乘色：0.46 → sRGB ≈ #B0B2B5，比网页版 #C6C6C6 深一档
            tint = SIMD4<Float>(0.46, 0.47, 0.49, 1)
        }
        guard let url = resourceURL(named: res, ext: "glb"),
              let data = try? Data(contentsOf: url) else { return nil }
        // 1.19.0：读取当前车皮/轮毂/刹车钳方案，一并烘焙进材质。
        return build(from: data, tint: tint,
                     wrapId: SharedStore.loadCarWrap(),
                     wheelId: SharedStore.loadWheelStyle(),
                     caliperId: SharedStore.loadCaliperColor())
    }

    static func resourceURL(named name: String, ext: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        for sub in ["3DModel/Gallery", "Gallery", "3DModel"] {
            if let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: sub) {
                return u
            }
        }
        return nil
    }

    /// 1.19.0：在指定子目录（含扁平化根目录）找资源，用于 Wraps 图案纹理。
    static func resourceURL(named name: String, ext: String, subdirectory: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory) { return u }
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        return nil
    }

    // MARK: - 轻量结构

    private struct BufferView {
        let buffer: Int
        let byteOffset: Int
        let byteLength: Int
        let byteStride: Int
    }

    private struct Accessor {
        let bufferView: Int?
        let byteOffset: Int
        let componentType: Int
        let count: Int
        let type: String
        let normalized: Bool
    }

    /// 材质参数（glTF PBR 子集）
    private struct MatParams {
        var name: String = ""
        var baseColor = SIMD4<Float>(1, 1, 1, 1)
        var metallic: Float = 1
        var roughness: Float = 1
        var alphaMode: String = "OPAQUE"
        var doubleSided = false
        var textureIndex: Int?
    }

    // MARK: - GLB 构建主流程

    static func build(from data: Data, tint: SIMD4<Float>? = nil,
                      wrapId: String = "factory",
                      wheelId: String = "factory",
                      caliperId: String = "factory") -> RKCarModel? {
        do {
            let (json, bin) = try parseGLB(data)
            guard let buffers = json["buffers"] as? [[String: Any]],
                  buffers.count >= 1 else { throw GLBError.badGeometry }

            let views = (json["bufferViews"] as? [[String: Any]] ?? []).map { d -> BufferView in
                BufferView(buffer: d["buffer"] as? Int ?? 0,
                           byteOffset: d["byteOffset"] as? Int ?? 0,
                           byteLength: d["byteLength"] as? Int ?? 0,
                           byteStride: d["byteStride"] as? Int ?? 0)
            }
            let accessors = (json["accessors"] as? [[String: Any]] ?? []).map { d -> Accessor in
                Accessor(bufferView: d["bufferView"] as? Int,
                         byteOffset: d["byteOffset"] as? Int ?? 0,
                         componentType: d["componentType"] as? Int ?? 5126,
                         count: d["count"] as? Int ?? 0,
                         type: d["type"] as? String ?? "VEC3",
                         normalized: d["normalized"] as? Bool ?? false)
            }
            let meshes = json["meshes"] as? [[String: Any]] ?? []
            let materialsJSON = json["materials"] as? [[String: Any]] ?? []
            let texturesJSON = json["textures"] as? [[String: Any]] ?? []
            let imagesJSON = json["images"] as? [[String: Any]] ?? []
            let nodesJSON = json["nodes"] as? [[String: Any]] ?? []
            let scenesJSON = json["scenes"] as? [[String: Any]] ?? []

            // ---- 贴图：image 字节 → CGImage → TextureResource（WebP/PNG/JPEG 通吃）----
            // 1.11.3 关键修复：岁岁长安 GLB 的贴图走 `EXT_texture_webp` 扩展，
            // source 藏在 textures[i].extensions.EXT_texture_webp.source 里，
            // 标准 textures[i].source 字段为空。旧代码只读标准字段 → 所有贴图
            // 加载失败 → 轮毂/内饰（baseColor=[1,1,1]）全渲染成纯白、尾灯发灰。
            // 这里优先读扩展 source，回退标准 source，彻底根治贴图丢失。
            var imageTextures: [Int: TextureResource] = [:]
            for (ti, t) in texturesJSON.enumerated() {
                var src: Int? = t["source"] as? Int
                if src == nil,
                   let ext = t["extensions"] as? [String: Any],
                   let webp = ext["EXT_texture_webp"] as? [String: Any] {
                    src = webp["source"] as? Int
                }
                guard let src, src < imagesJSON.count else { continue }
                let img = imagesJSON[src]
                guard let bvi = img["bufferView"] as? Int, bvi < views.count else { continue }
                let v = views[bvi]
                guard v.byteOffset + v.byteLength <= bin.count else { continue }
                let bytes = bin.subdata(in: v.byteOffset..<(v.byteOffset + v.byteLength))
                if let tex = makeTexture(from: bytes) { imageTextures[ti] = tex }
            }

            // ---- 1.19.0 个性车皮：加载选中的整车主题涂装贴图（本地 Bundle）----
            // 车身网格无 UV，纹理靠下面按世界坐标生成的投影 UV 采样；
            // 云端 three.js 用同一张同名 png，两端外观一致。
            // 贴图为「车身展开图」：上半部=俯视(车顶/引擎盖)，下半部=侧视(车门大图案)。
            var wrapTexture: TextureResource? = nil
            if let wrap = CarWrapStyle.wrap(for: wrapId), !wrap.textureName.isEmpty,
               let wurl = resourceURL(named: wrap.textureName, ext: "png", subdirectory: "Wraps") {
                wrapTexture = try? TextureResource.load(contentsOf: wurl)
            }
            // 车身世界坐标参考范围（12 款车模统一：车长沿 Z 轴 ±2.35，车头 +Z）
            // 与云端 viewer.js 的归一化公式一致，保证两端图案落在车门/引擎盖相同位置。
            let wrapZ: (min: Float, span: Float) = (-2.35, 4.70)
            let wrapX: (min: Float, span: Float) = (-1.05, 2.10)
            let wrapY: (min: Float, span: Float) = (-1.50, 4.70)

            // ---- 材质 ----
            var materials: [MatParams] = materialsJSON.map { m -> MatParams in
                var p = MatParams()
                p.name = m["name"] as? String ?? ""
                if let pbr = m["pbrMetallicRoughness"] as? [String: Any] {
                    if let c = pbr["baseColorFactor"] as? [Double], c.count >= 3 {
                        p.baseColor = SIMD4<Float>(Float(c[0]), Float(c[1]), Float(c[2]),
                                                   Float(c.count > 3 ? c[3] : 1))
                    }
                    if let mf = pbr["metallicFactor"] as? Double { p.metallic = Float(mf) }
                    if let rf = pbr["roughnessFactor"] as? Double { p.roughness = Float(rf) }
                    if let bct = pbr["baseColorTexture"] as? [String: Any] {
                        p.textureIndex = bct["index"] as? Int
                    }
                }
                p.alphaMode = m["alphaMode"] as? String ?? "OPAQUE"
                p.doubleSided = m["doubleSided"] as? Bool ?? false
                return p
            }
            // 无 material 字段的 primitive 用默认材质
            if materials.isEmpty { materials = [MatParams()] }

            // ---- 几何：按节点树构建，「我的爱车」官方 *_P 铰链枢轴 → 部件联动 ----
            //
            // 官方模型骨架（5 款同源，已逐款核验）：
            //   Door_FL/FR/BL/BR_P  四门铰链枢轴（绕局部 Y 轴 ±75°）
            //   LuggageDoor_P       尾门枢轴（绕局部 X 轴 +70°）
            //   Window_T_P          天窗枢轴（后滑 + 7.11° 上翻）
            //   Window_FL/FR/BL/BR_P 车窗玻璃枢轴（下行 ~0.14m + ±2.97° 微倾）
            //   Handle_FL/FR/BL/BR_P 门把手枢轴（解锁弹出 ±10.01°）
            //   Wheel_FL/FR/B_P(+Roll_P) 车轮（绕 X 轴滚动）
            //
            // 烘焙策略（与 .rk 管线一致，保证开合动画直接改 rotation 不破坏静止姿态）：
            //   枢轴实体 = 纯平移（铰链世界坐标），几何顶点按「最近枢轴祖先的世界平移」
            //   烘焙到铰链局部空间 —— 顶点世界位 = 局部位 + 铰链平移。
            let carRoot = Entity()
            carRoot.name = "carRoot_glb"

            // 座舱 / 外观分组容器：把 `Int_P` 子树（座椅/仪表台/方向盘等内饰几何）
            // 独立成可显隐的 interiorRoot，外观（车身/门窗/车轮）挂在 exteriorRoot。
            // 两者均位于车根原点，因此网格仍按世界坐标烘焙即可正确入位。
            let exteriorRoot = Entity()
            exteriorRoot.name = "exteriorRoot"
            carRoot.addChild(exteriorRoot)
            let interiorRoot = Entity()
            interiorRoot.name = "interiorRoot"
            // 1.6.0：内饰必须常驻显示。车外视角透过打开的车门/车窗本就应该看到
            // 座椅、地板与仪表台；旧版默认隐藏整棵 Int_P，导致车门打开后是空壳、
            // 底盘直接漏出壁纸背景（用户反馈「漏底盘且没有座椅」）。
            // 内外视角的差异只由相机位置决定，不再靠互斥显隐几何来切换。
            interiorRoot.isEnabled = true
            carRoot.addChild(interiorRoot)

            var worldMatrices = [simd_float4x4](repeating: matrix_identity_float4x4,
                                                count: max(nodesJSON.count, 1))
            /// 节点是否处于 `Int_P` 座舱子树内（DFS 传播）
            var nodeInInterior = [Bool](repeating: false, count: max(nodesJSON.count, 1))
            /// 座舱几何包围盒（用于把相机切入座舱中心）
            var interiorBoundsMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var interiorBoundsMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            var accessorFloatCache: [Int: [Float]] = [:]
            var accessorIndexCache: [Int: [UInt32]] = [:]
            var materialCache: [Int: PhysicallyBasedMaterial] = [:]

            var boundsMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var boundsMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            /// 方向盘锚点：全部官方 GLB 都有 `Tex_Trumpet_Int` 节点，用它推导
            /// 车内第一视角机位，可自动适配轿车 / SUV 不同的坐姿高度。
            var steerMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
            var steerMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
            let fitBuckets = 96, fitLayers = 8
            var fitBest = [Float](repeating: -1, count: fitBuckets * fitLayers)
            var fitReps = [SIMD3<Float>](repeating: .zero, count: fitBuckets * fitLayers)

            func worldMatrix(node: Int, parent: simd_float4x4) -> simd_float4x4 {
                let local = localMatrix(nodesJSON[node])
                let w = parent * local
                worldMatrices[node] = w
                if let children = nodesJSON[node]["children"] as? [Int] {
                    for c in children where c < nodesJSON.count {
                        _ = worldMatrix(node: c, parent: w)
                    }
                }
                return w
            }

            let rootNodes: [Int]
            let sceneIdx = json["scene"] as? Int ?? 0
            if sceneIdx < scenesJSON.count,
               let rn = scenesJSON[sceneIdx]["nodes"] as? [Int] {
                rootNodes = rn
            } else {
                rootNodes = Array(0..<nodesJSON.count)
            }
            for r in rootNodes where r < nodesJSON.count {
                _ = worldMatrix(node: r, parent: matrix_identity_float4x4)
            }

            // ---- 官方枢轴分类 ----
            enum PivotKind { case door, trunk, sunroof, window, handle, wheel }
            struct PivotSpec {
                let kind: PivotKind
                let part: CarPart?
                let wheel: WheelPosition?
                let tiltSign: Float   // 官方开合方向符号（左门− 右门+，尾门/天窗 +）
            }
            func classifyPivot(_ name: String) -> PivotSpec? {
                if name.hasSuffix("_Roll_P") { return nil }   // 滚转子枢轴跟随车轮实体
                switch name {
                case "Door_FL_P":      return PivotSpec(kind: .door, part: .doorFrontLeft, wheel: nil, tiltSign: -1)
                case "Door_FR_P":      return PivotSpec(kind: .door, part: .doorFrontRight, wheel: nil, tiltSign: 1)
                case "Door_BL_P":      return PivotSpec(kind: .door, part: .doorRearLeft, wheel: nil, tiltSign: -1)
                case "Door_BR_P":      return PivotSpec(kind: .door, part: .doorRearRight, wheel: nil, tiltSign: 1)
                case "LuggageDoor_P":  return PivotSpec(kind: .trunk, part: .trunk, wheel: nil, tiltSign: 1)
                case "Window_T_P":     return PivotSpec(kind: .sunroof, part: .sunroof, wheel: nil, tiltSign: 1)
                case "Window_FL_P":    return PivotSpec(kind: .window, part: .doorFrontLeft, wheel: nil, tiltSign: -1)
                case "Window_FR_P":    return PivotSpec(kind: .window, part: .doorFrontRight, wheel: nil, tiltSign: 1)
                case "Window_BL_P":    return PivotSpec(kind: .window, part: .doorRearLeft, wheel: nil, tiltSign: -1)
                case "Window_BR_P":    return PivotSpec(kind: .window, part: .doorRearRight, wheel: nil, tiltSign: 1)
                case "Handle_FL_P":    return PivotSpec(kind: .handle, part: .doorFrontLeft, wheel: nil, tiltSign: -1)
                case "Handle_FR_P":    return PivotSpec(kind: .handle, part: .doorFrontRight, wheel: nil, tiltSign: 1)
                case "Handle_BL_P":    return PivotSpec(kind: .handle, part: .doorRearLeft, wheel: nil, tiltSign: -1)
                case "Handle_BR_P":    return PivotSpec(kind: .handle, part: .doorRearRight, wheel: nil, tiltSign: 1)
                case "Wheel_FL_P":     return PivotSpec(kind: .wheel, part: nil, wheel: .frontLeft, tiltSign: 1)
                case "Wheel_FR_P":     return PivotSpec(kind: .wheel, part: nil, wheel: .frontRight, tiltSign: 1)
                case "Wheel_B_P":      return PivotSpec(kind: .wheel, part: nil, wheel: .rearLeft, tiltSign: 1)  // 后轴合成件
                default: return nil
                }
            }
            // 部件实体命名：part(at:) 沿祖先链查名（doorFL/doorFR/doorBL/doorBR/trunk/sunroof），
            // 车窗/把手/车轮沿用 .rk 管线同款命名（windowFL/handleFL/wheelFL…）
            func entityName(for spec: PivotSpec) -> String {
                let suffix: String
                switch spec.part ?? (spec.wheel == .frontLeft ? .doorFrontLeft :
                                     spec.wheel == .frontRight ? .doorFrontRight : .doorRearLeft) {
                case .doorFrontLeft: suffix = "FL"
                case .doorFrontRight: suffix = "FR"
                case .doorRearLeft: suffix = "BL"
                case .doorRearRight: suffix = "BR"
                default: suffix = "B"
                }
                switch spec.kind {
                case .door: return "door\(suffix)"
                case .trunk: return "trunk"
                case .sunroof: return "sunroof"
                case .window: return "window\(suffix)"
                case .handle: return "handle\(suffix)"
                case .wheel: return "wheel\(suffix)"
                }
            }

            // ---- 单次 DFS：建枢轴实体（纯平移）+ 记录每个网格节点的归属枢轴 ----
            var pivotEntities = [Int: Entity]()
            var pivotFrames = [Int: SIMD3<Float>]()      // 枢轴世界平移（根空间）
            var pivotSpecByNode = [Int: PivotSpec]()
            var ownerPivotOf = [Int: Int]()              // 网格节点 → 最近枢轴祖先
            func dfsBuild(node: Int, nearestPivot: Int?, inInterior: Bool) {
                guard node < nodesJSON.count else { return }
                let name = nodesJSON[node]["name"] as? String ?? ""
                // `Int_P` 起整棵子树为座舱；`Ext_P` 起为外观（显式复位，避免误继承）。
                let regionInterior: Bool
                if name == "Int_P" {
                    regionInterior = true
                } else if name == "Ext_P" {
                    regionInterior = false
                } else {
                    regionInterior = inInterior
                }
                nodeInInterior[node] = regionInterior
                if let spec = classifyPivot(name) {
                    let w = worldMatrices[node]
                    let t = SIMD3<Float>(w.columns.3.x, w.columns.3.y, w.columns.3.z)
                    let e = Entity()
                    if let np = nearestPivot, let pe = pivotEntities[np], let pf = pivotFrames[np] {
                        e.position = t - pf
                        pe.addChild(e)
                    } else {
                        e.position = t
                        // 顶层枢轴（车门/车窗/车轮/尾门）属外观，挂到 exteriorRoot
                        (regionInterior ? interiorRoot : exteriorRoot).addChild(e)
                    }
                    e.name = entityName(for: spec)
                    pivotEntities[node] = e
                    pivotFrames[node] = t
                    pivotSpecByNode[node] = spec
                    if let children = nodesJSON[node]["children"] as? [Int] {
                        for c in children { dfsBuild(node: c, nearestPivot: node, inInterior: regionInterior) }
                    }
                } else {
                    if let np = nearestPivot { ownerPivotOf[node] = np }
                    if let children = nodesJSON[node]["children"] as? [Int] {
                        for c in children { dfsBuild(node: c, nearestPivot: nearestPivot, inInterior: regionInterior) }
                    }
                }
            }
            for r in rootNodes where r < nodesJSON.count {
                dfsBuild(node: r, nearestPivot: nil, inInterior: false)
            }

            // ---- 网格：顶点按归属枢轴烘焙到铰链局部空间 ----
            var primitiveCounter = 0
            var fitRecorded = Set<Int>()
            /// (铰链局部顶点缓存, 链接平移) —— bounds 就绪后统一扫描取景代表点
            var deferredFit: [(verts: [SIMD3<Float>], frame: SIMD3<Float>)] = []
            for (ni, node) in nodesJSON.enumerated() {
                guard let meshIdx = node["mesh"] as? Int, meshIdx < meshes.count else { continue }
                // 1.2.3 起 CAKOCHE 熄灯；1.11.2 正式版跟进：车模统一熄灯，只留车身本体。
                // 官方 GLB 里 `LOn` 网格是「点亮状态」的发光灯面（大灯 HL /
                // 日行灯 DRL / 左右示宽灯 / 尾灯 TL / 刹车灯 BL / 门迎宾灯），
                // 常驻渲染会让车灯和示廓灯一直亮着，且大灯面片被异常拉伸成白色光锥，
                // 正式版此前未过滤（CAKOCHE 已过滤）→ 两版本统一按节点名 / 网格名跳过。
                // 车灯玻璃罩（LightGlass_*）保留，呈熄灭质感。
                let ckNodeName = node["name"] as? String ?? ""
                let ckMeshName = meshes[meshIdx]["name"] as? String ?? ""
                if ckNodeName.contains("LOn") || ckMeshName.contains("LOn") { continue }
                let isSteeringNode = (node["name"] as? String) == "Tex_Trumpet_Int"
                let world = worldMatrices[ni]
                // 归属枢轴的世界平移（根空间）：顶点局部 = 世界位 − 铰链平移
                let frameT: SIMD3<Float>
                if let owner = ownerPivotOf[ni], let f = pivotFrames[owner] {
                    frameT = f
                } else {
                    frameT = .zero
                }
                let parentEntity = ownerPivotOf[ni].flatMap { pivotEntities[$0] }
                    ?? (nodeInInterior[ni] ? interiorRoot : exteriorRoot)

                let prims = meshes[meshIdx]["primitives"] as? [[String: Any]] ?? []
                for prim in prims {
                    guard (prim["mode"] as? Int ?? 4) == 4 else { continue }   // 仅三角形
                    guard let attrs = prim["attributes"] as? [String: Int],
                          let posIdx = attrs["POSITION"], posIdx < accessors.count else { continue }

                    // 顶点
                    let posFlat: [Float]
                    if let cached = accessorFloatCache[posIdx] { posFlat = cached }
                    else {
                        posFlat = readFloats(accessors[posIdx], views: views, bin: bin)
                        accessorFloatCache[posIdx] = posFlat
                    }
                    guard posFlat.count >= (accessors[posIdx].count * 3) else { continue }
                    let vc = accessors[posIdx].count

                    // 索引（无索引则顺序索引）
                    var indices: [UInt32]
                    if let ii = prim["indices"] as? Int, ii < accessors.count {
                        if let cached = accessorIndexCache[ii] { indices = cached }
                        else {
                            indices = readIndices(accessors[ii], views: views, bin: bin)
                            accessorIndexCache[ii] = indices
                        }
                    } else {
                        indices = Array(0..<UInt32(vc))
                    }
                    if indices.count % 3 != 0 { indices.removeLast(indices.count % 3) }
                    indices = indices.filter { Int($0) < vc }
                    guard indices.count >= 3 else { continue }

                    // 烘焙到铰链局部空间（世界位 = 局部位 + 铰链平移）
                    var positions = [SIMD3<Float>](repeating: .zero, count: vc)
                    let col0 = world.columns.0, col1 = world.columns.1
                    let col2 = world.columns.2, col3 = world.columns.3
                    for i in 0..<vc {
                        let x = posFlat[i * 3], y = posFlat[i * 3 + 1], z = posFlat[i * 3 + 2]
                        let lx = col0.x * x + col1.x * y + col2.x * z + col3.x - frameT.x
                        let ly = col0.y * x + col1.y * y + col2.y * z + col3.y - frameT.y
                        let lz = col0.z * x + col1.z * y + col2.z * z + col3.z - frameT.z
                        positions[i] = SIMD3<Float>(lx, ly, lz)
                        let wx = lx + frameT.x, wy = ly + frameT.y, wz = lz + frameT.z
                        boundsMin.x = min(boundsMin.x, wx); boundsMax.x = max(boundsMax.x, wx)
                        boundsMin.y = min(boundsMin.y, wy); boundsMax.y = max(boundsMax.y, wy)
                        boundsMin.z = min(boundsMin.z, wz); boundsMax.z = max(boundsMax.z, wz)
                        if nodeInInterior[ni] {
                            interiorBoundsMin.x = min(interiorBoundsMin.x, wx)
                            interiorBoundsMax.x = max(interiorBoundsMax.x, wx)
                            interiorBoundsMin.y = min(interiorBoundsMin.y, wy)
                            interiorBoundsMax.y = max(interiorBoundsMax.y, wy)
                            interiorBoundsMin.z = min(interiorBoundsMin.z, wz)
                            interiorBoundsMax.z = max(interiorBoundsMax.z, wz)
                        }
                        if isSteeringNode {
                            steerMin.x = min(steerMin.x, wx); steerMax.x = max(steerMax.x, wx)
                            steerMin.y = min(steerMin.y, wy); steerMax.y = max(steerMax.y, wy)
                            steerMin.z = min(steerMin.z, wz); steerMax.z = max(steerMax.z, wz)
                        }
                    }
                    // 取景代表点：同一 POSITION 同一枢轴只缓存一份（铰链局部坐标 + 链接平移），
                    // 待全部包围盒就绪后统一扫描（高度分层依赖完整 bounds）
                    let fitKey = posIdx * 4096 + (ownerPivotOf[ni] ?? nodesJSON.count)
                    if !fitRecorded.contains(fitKey) {
                        fitRecorded.insert(fitKey)
                        deferredFit.append((verts: positions, frame: frameT))
                    }

                    // 法线（缺失时按几何面均值补算）
                    var normals: [SIMD3<Float>]?
                    if let nIdx = attrs["NORMAL"], nIdx < accessors.count {
                        let nf = accessorFloatCache[nIdx] ?? {
                            let v = readFloats(accessors[nIdx], views: views, bin: bin)
                            accessorFloatCache[nIdx] = v
                            return v
                        }()
                        if nf.count >= vc * 3 {
                            let L = simd_float3x3(columns: (SIMD3<Float>(col0.x, col0.y, col0.z),
                                                            SIMD3<Float>(col1.x, col1.y, col1.z),
                                                            SIMD3<Float>(col2.x, col2.y, col2.z)))
                            let nMat = abs(L.determinant) > 1e-8 ? L.inverse.transpose : L
                            normals = [SIMD3<Float>](repeating: .zero, count: vc)
                            for i in 0..<vc {
                                let n = SIMD3<Float>(nf[i * 3], nf[i * 3 + 1], nf[i * 3 + 2])
                                normals![i] = simd_normalize(nMat * n)
                            }
                        }
                    }
                    if normals == nil { normals = computeSmoothNormals(positions: positions, indices: indices) }

                    // UV
                    var uvs: [SIMD2<Float>]?
                    if let uvIdx = attrs["TEXCOORD_0"], uvIdx < accessors.count {
                        let uf = accessorFloatCache[uvIdx] ?? {
                            let v = readFloats(accessors[uvIdx], views: views, bin: bin)
                            accessorFloatCache[uvIdx] = v
                            return v
                        }()
                        if uf.count >= vc * 2 {
                            uvs = [SIMD2<Float>](repeating: .zero, count: vc)
                            for i in 0..<vc { uvs![i] = SIMD2<Float>(uf[i * 2], uf[i * 2 + 1]) }
                        }
                    }

                    // 材质（含贴图缓存）
                    let matIdx = prim["material"] as? Int ?? 0
                    let params = matIdx < materials.count ? materials[matIdx] : MatParams()
                    let matNameLower = params.name.lowercased()
                    let isPaintForWrap = matNameLower.contains("carpaint")
                        || matNameLower.contains("car_paint")
                        || matNameLower.contains("redcarpaint")
                        || matNameLower.contains("n_body")

                    // 1.19.0 整车主题涂装 UV：车漆网格原本无 UV（只有 POSITION/NORMAL），
                    // 按世界坐标做归一化三平面投影，与云端 viewer.js 同一公式。
                    // positions[i] 已烘焙到铰链局部空间，须加回 frameT 才是世界坐标。
                    // 贴图上半部(0.56~1.0)=俯视，下半部(0.04~0.50)=侧视；车头 +Z 在右。
                    if isPaintForWrap, wrapTexture != nil, uvs == nil, let normals {
                        var projected = [SIMD2<Float>](repeating: .zero, count: vc)
                        for i in 0..<vc {
                            let lp = positions[i]
                            let wx = lp.x + frameT.x, wy = lp.y + frameT.y, wz = lp.z + frameT.z
                            let n = normals[i]
                            let ax = abs(n.x), ay = abs(n.y), az = abs(n.z)
                            let uz = min(max((wz - wrapZ.min) / wrapZ.span, 0), 1)  // 0=车尾 1=车头
                            let ux = min(max((wx - wrapX.min) / wrapX.span, 0), 1)  // 0=左 1=右
                            let uy = min(max((wy - wrapY.min) / wrapY.span, 0), 1)  // 0=车底 1=车顶
                            var u: Float, vv: Float
                            if ay >= ax && ay >= az {          // 朝上/下：俯视
                                u = uz; vv = 0.56 + ux * 0.42
                            } else {                            // 侧视/前后
                                u = uz; vv = 0.04 + uy * 0.46
                            }
                            projected[i] = SIMD2<Float>(u, vv)
                        }
                        uvs = projected
                    }
                    // 材质层的第二道保险 —— 名字含 LOn 的自发光灯材质一律不渲染
                    //（大灯/日行灯/示宽灯/尾灯/刹车灯/门迎宾灯）。1.11.2 起两版本统一生效。
                    if params.name.contains("LOn") { continue }
                    // 官方模自带的假地面阴影面片与本 App 纯净卡片背景不搭，直接跳过
                    if params.name.lowercased().contains("shadow") { continue }

                    // 1.11.2 配色修复（对齐岁岁长安 viewer3d.js）：
                    //  ① 轮毂不吃车身 -gray tint（轮毂材质名不含 wheel，须看节点/网格名）
                    //  ② 内饰纯黑塑料提亮（Int_P 子树）
                    // 同一材质可能同时被内饰/外观、轮毂/车身复用，故把两个标志纳入缓存键，
                    // 否则一处修改会串色到另一处。
                    let nodeName = node["name"] as? String ?? ""
                    let meshName = meshes[meshIdx]["name"] as? String ?? ""
                    #if !CAKOCHE
                    // 1.11.3：轮毂以「材质名」判定最可靠（C211_Tex_Wheel 等）。
                    // 节点名/网格名可能不带 wheel，之前只看它们导致轮毂没识别 → 吃 tint / 发白。
                    let matName = params.name
                    let isWheel = matName.localizedCaseInsensitiveContains("wheel")
                        || nodeName.localizedCaseInsensitiveContains("wheel")
                        || meshName.localizedCaseInsensitiveContains("wheel")
                    let isInterior = nodeInInterior[ni] ?? false
                        || matName.localizedCaseInsensitiveContains("_int")
                    #else
                    let isWheel = false
                    let isInterior = false
                    #endif
                    // 1.19.0：车皮材质额外区分（车漆套膜 / 轮毂套配色），纳入缓存键
                    let paintForWrap = isPaintForWrap && wrapTexture != nil
                    let matKey = matIdx * 16 + (isWheel ? 4 : 0) + (isInterior ? 2 : 0) + (paintForWrap ? 1 : 0)
                    let mat: PhysicallyBasedMaterial
                    if let cached = materialCache[matKey] { mat = cached }
                    else {
                        mat = makeMaterial(params, textures: imageTextures, tint: tint,
                                           isWheel: isWheel, isInterior: isInterior,
                                           paintWrap: paintForWrap ? wrapTexture : nil,
                                           wheelStyle: isWheel ? wheelId : "factory")
                        materialCache[matKey] = mat
                    }

                    // 构建网格，挂到归属枢轴实体（无枢轴则挂车根）
                    var descriptor = MeshDescriptor(name: "glb_p\(primitiveCounter)")
                    primitiveCounter += 1
                    descriptor.positions = MeshBuffers.Positions(positions)
                    if let normals { descriptor.normals = MeshBuffers.Normals(normals) }
                    if let uvs { descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs) }
                    descriptor.primitives = .triangles(indices)
                    descriptor.materials = .allFaces(0)
                    guard let mesh = try? MeshResource.generate(from: [descriptor]) else { continue }
                    let model = ModelEntity(mesh: mesh, materials: [mat])
                    // 1.6.0：非玻璃材质一律双面（统一在 makeMaterial 里设置）。
                    // 官方 GLB 的门内板、A 柱内衬、车顶内衬、轮拱内壁都建在外观组，
                    // 且是单面朝外的薄壳：车内第一视角看过去会被背面剔除 → 两侧
                    // 透出壁纸背景（「座舱建模不完整」）；车门打开后从车外看进去
                    // 门板内侧消失 → 像空壳。玻璃保持单面，让前挡风透出座舱背景。
                    parentEntity.addChild(model)
                }
            }
            guard primitiveCounter > 0 else { return nil }

            // ---- 座舱地板托底（1.7.0 修正）----
            // 1.6.0 曾按「整车包围盒」铺了一块 0.94×0.92 的纯黑水平大平板，
            // 实机看车底是一坨黑色平行四边形：板子比车身还宽、左右超出车轮，
            // 透视下整片暴露在车身轮廓外（用户反馈「车底盘一坨黑色」）。
            //
            // 改为只补「座舱地板正下方」一小块：尺寸取内饰包围盒、位置贴地板
            // 下沿、颜色改深灰哑光。它完全收在车身内部，车外斜上方视角会被
            // 车身侧面与侧裙遮住；只在打开车门 / 车内往下看时挡住空腔，
            // 不再透出壁纸背景。「不漏底盘」主要靠 1.6.0 的内饰常驻 +
            // 非玻璃材质双面渲染，这块只是地板衬底，不需要铺满整车。
            if interiorBoundsMin.x <= interiorBoundsMax.x,
               interiorBoundsMin.z <= interiorBoundsMax.z {
                let floorW = (interiorBoundsMax.x - interiorBoundsMin.x) * 0.92
                let floorD = (interiorBoundsMax.z - interiorBoundsMin.z) * 0.78
                let interiorHeight = interiorBoundsMax.y - interiorBoundsMin.y
                let floorY = interiorBoundsMin.y - min(0.04, interiorHeight * 0.05)
                let floorCenter = SIMD3<Float>((interiorBoundsMin.x + interiorBoundsMax.x) / 2,
                                               floorY,
                                               (interiorBoundsMin.z + interiorBoundsMax.z) / 2)
                var plateDesc = MeshDescriptor(name: "glb_cabin_floor_plate")
                plateDesc.positions = MeshBuffers.Positions([
                    SIMD3<Float>(-floorW / 2, 0, -floorD / 2),
                    SIMD3<Float>( floorW / 2, 0, -floorD / 2),
                    SIMD3<Float>( floorW / 2, 0,  floorD / 2),
                    SIMD3<Float>(-floorW / 2, 0,  floorD / 2)
                ])
                plateDesc.normals = MeshBuffers.Normals(
                    [SIMD3<Float>(0, 1, 0), SIMD3<Float>(0, 1, 0),
                     SIMD3<Float>(0, 1, 0), SIMD3<Float>(0, 1, 0)])
                plateDesc.primitives = .triangles([0, 1, 2, 0, 2, 3])
                plateDesc.materials = .allFaces(0)
                if let plateMesh = try? MeshResource.generate(from: [plateDesc]) {
                    var plateMat = PhysicallyBasedMaterial()
                    // 深灰而非纯黑：即使某个低角度瞥到边缘，也不会是刺眼黑块
                    plateMat.baseColor = .init(tint: UIColor(white: 0.20, alpha: 1))
                    plateMat.metallic = .init(floatLiteral: 0)
                    plateMat.roughness = .init(floatLiteral: 0.92)
                    plateMat.faceCulling = .none
                    let plate = ModelEntity(mesh: plateMesh, materials: [plateMat])
                    plate.position = floorCenter
                    carRoot.addChild(plate)
                }
            }

            // ---- 部件字典装配（角度与 .rk 官方清单一致：门 ±75° / 尾门 70° / 把手 10° / 窗倾 2.97° / 天窗 -7.11°）----
            var partEntities: [CarPart: Entity] = [:]
            var doorTilt: [CarPart: Float] = [:]
            var windowEntities: [CarPart: Entity] = [:]
            var windowRest: [CarPart: SIMD3<Float>] = [:]
            var windowOpen: [CarPart: SIMD3<Float>] = [:]
            var windowTilt: [CarPart: Float] = [:]
            var handleEntities: [CarPart: Entity] = [:]
            var handleTilt: [CarPart: Float] = [:]
            var wheelEntities: [WheelPosition: Entity] = [:]
            var uniqueWheels: [Entity] = []
            var sunroofRest = SIMD3<Float>.zero
            var sunroofOpen = SIMD3<Float>.zero
            var sunroofTilt: Float = 0
            let deg = Float.pi / 180

            for (node, spec) in pivotSpecByNode {
                guard let e = pivotEntities[node] else { continue }
                let rel = e.position   // 相对父枢轴/车根的平移（rest 位）
                switch spec.kind {
                case .door:
                    if let p = spec.part {
                        partEntities[p] = e
                        doorTilt[p] = spec.tiltSign * 75 * deg
                    }
                case .trunk:
                    partEntities[.trunk] = e
                    doorTilt[.trunk] = 70 * deg
                case .sunroof:
                    partEntities[.sunroof] = e
                    sunroofRest = rel
                    sunroofOpen = rel + SIMD3<Float>(0, 0.05, -0.30)   // 官方：后滑 + 上抬，7.11° 翻转
                    sunroofTilt = -7.11 * deg
                case .window:
                    if let p = spec.part {
                        windowEntities[p] = e
                        windowRest[p] = rel
                        windowOpen[p] = rel + SIMD3<Float>(0, -0.14, 0)  // 玻璃下行（与 .rk 官方量级一致）
                        windowTilt[p] = spec.tiltSign * 2.97 * deg
                    }
                case .handle:
                    if let p = spec.part {
                        handleEntities[p] = e
                        handleTilt[p] = spec.tiltSign * 10.01 * deg
                    }
                case .wheel:
                    if let w0 = spec.wheel {
                        wheelEntities[w0] = e
                        if w0 == .rearLeft { wheelEntities[.rearRight] = e }   // 后轴合成件，左右共用
                        if !uniqueWheels.contains(where: { $0 === e }) { uniqueWheels.append(e) }
                    }
                }
            }

            // ---- 取景代表点（与 .rk 管线一致：方位角 × 高度分格取半径最大顶点）----
            guard boundsMin.x <= boundsMax.x else { return nil }
            let ySpan = max(boundsMax.y - boundsMin.y, 1e-5)
            for (verts, frame) in deferredFit {
                for p in verts {
                    let rel = p + frame   // 世界坐标（枢轴帧为纯平移帧）
                    let azf = atan2(rel.x, rel.z)
                    var bi = Int((azf + .pi) / (2 * .pi) * Float(fitBuckets))
                    bi = min(max(bi, 0), fitBuckets - 1)
                    var li = Int((rel.y - boundsMin.y) / ySpan * Float(fitLayers))
                    li = min(max(li, 0), fitLayers - 1)
                    let k = bi * fitLayers + li
                    let r2 = simd_dot(rel, rel)
                    if r2 > fitBest[k] { fitBest[k] = r2; fitReps[k] = rel }
                }
            }
            var fitPoints: [SIMD3<Float>] = []
            fitPoints.reserveCapacity(fitBuckets * fitLayers)
            for k in 0..<(fitBuckets * fitLayers) where fitBest[k] >= 0 {
                fitPoints.append(fitReps[k])
            }

            // 座舱中心与半径（相机切座舱用）：以座舱包围盒中心为注视点，
            // 半径取包围盒半对角（保证所有内饰几何都在视野球内、不被裁切）。
            var interiorCenter = SIMD3<Float>(0, 0.5, 0)
            var interiorRadius: Float = 0.8
            if interiorBoundsMin.x <= interiorBoundsMax.x {
                interiorCenter = (interiorBoundsMin + interiorBoundsMax) / 2
                let extent = interiorBoundsMax - interiorBoundsMin
                interiorRadius = max(0.5 * simd_length(extent), 0.5)
            }

            // 车内第一视角机位（1.5.0）：以方向盘中心为锚点，坐在前排正中、
            // 眼高略高于方向盘，朝仪表台 → 前挡风玻璃方向看。
            // 旧的「座舱包围盒中心 + 半对角半径」算法会把相机放到车尾外 1.6 个单位，
            // 再叠加展示自转，用户看到的就是从车门外斜看进去的一堆内饰零件。
            let steerCenter: SIMD3<Float> = steerMin.x <= steerMax.x
                ? (steerMin + steerMax) / 2
                : SIMD3<Float>(0.36, 0.88, 0.5)
            let interiorEye = SIMD3<Float>(0, steerCenter.y + 0.22, steerCenter.z - 0.65)
            let interiorLookAt = SIMD3<Float>(0, steerCenter.y + 0.04, steerCenter.z + 1.15)

            return RKCarModel(root: carRoot,
                              partEntities: partEntities, windowEntities: windowEntities,
                              handleEntities: handleEntities,
                              wheelEntities: wheelEntities, uniqueWheels: uniqueWheels,
                              lightEntities: [:],
                              doorTilt: doorTilt, sunroofRest: sunroofRest, sunroofOpen: sunroofOpen,
                              sunroofTilt: sunroofTilt, windowRest: windowRest, windowOpen: windowOpen,
                              windowTilt: windowTilt, handleTilt: handleTilt,
                              boundsMin: boundsMin, boundsMax: boundsMax,
                              fitPoints: fitPoints,
                              interiorRoot: interiorRoot, exteriorRoot: exteriorRoot,
                              interiorCenter: interiorCenter, interiorRadius: interiorRadius,
                              interiorEye: interiorEye, interiorLookAt: interiorLookAt)
        } catch {
            return nil
        }
    }

    // MARK: - GLB 二进制结构

    private static func parseGLB(_ data: Data) throws -> ([String: Any], Data) {
        guard data.count >= 12,
              data.withUnsafeBytes({ $0.load(as: UInt32.self) }) == 0x46546C67 else {   // 'glTF'
            throw GLBError.badMagic
        }
        var off = 12
        var jsonBytes: Data?
        var binData: Data?
        while off + 8 <= data.count {
            let chunkLen = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self) }
            let chunkType = String(data: data.subdata(in: (off + 4)..<(off + 8)), encoding: .ascii)
            off += 8
            guard off + Int(chunkLen) <= data.count else { break }
            let chunk = data.subdata(in: off..<(off + Int(chunkLen)))
            off += Int(chunkLen)
            if chunkType == "JSON" { jsonBytes = chunk }
            else if chunkType == "BIN\u{0}" { binData = chunk }
        }
        guard let jb = jsonBytes else { throw GLBError.missingJSON }
        guard let obj = (try? JSONSerialization.jsonObject(with: jb)) as? [String: Any] else {
            throw GLBError.badJSON
        }
        guard let bd = binData else { throw GLBError.missingBIN }
        return (obj, bd)
    }

    // MARK: - 节点变换

    private static func localMatrix(_ node: [String: Any]) -> simd_float4x4 {
        if let m = node["matrix"] as? [Double], m.count == 16 {
            var mat = matrix_identity_float4x4
            // glTF matrix 为列主序 4×4；simd_float4x4.columns 是元组，
            // 不能用下标访问，须逐列赋值
            mat.columns.0 = SIMD4<Float>(Float(m[0]), Float(m[1]), Float(m[2]), Float(m[3]))
            mat.columns.1 = SIMD4<Float>(Float(m[4]), Float(m[5]), Float(m[6]), Float(m[7]))
            mat.columns.2 = SIMD4<Float>(Float(m[8]), Float(m[9]), Float(m[10]), Float(m[11]))
            mat.columns.3 = SIMD4<Float>(Float(m[12]), Float(m[13]), Float(m[14]), Float(m[15]))
            return mat
        }
        let t = node["translation"] as? [Double] ?? [0, 0, 0]
        let s = node["scale"] as? [Double] ?? [1, 1, 1]
        let r = node["rotation"] as? [Double] ?? [0, 0, 0, 1]
        let q = simd_quatf(ix: Float(r[0]), iy: Float(r[1]), iz: Float(r[2]), r: Float(r[3]))
        var mat = matrix_identity_float4x4
        mat.columns.3 = simd_float4(Float(t[0]), Float(t[1]), Float(t[2]), 1)
        let rot = simd_float4x4(q)
        let scl = simd_float4x4(columns: (
            simd_float4(Float(s[0]), 0, 0, 0),
            simd_float4(0, Float(s[1]), 0, 0),
            simd_float4(0, 0, Float(s[2]), 0),
            simd_float4(0, 0, 0, 1)))
        return mat * rot * scl   // glTF local = T * R * S
    }

    // MARK: - 访问器读取（含量化反量化）

    private static func componentCount(of type: String) -> Int {
        switch type {
        case "SCALAR": return 1
        case "VEC2": return 2
        case "VEC3": return 3
        case "VEC4": return 4
        case "MAT2": return 4
        case "MAT3": return 9
        case "MAT4": return 16
        default: return 3
        }
    }

    private static func componentSize(of componentType: Int) -> Int {
        switch componentType {
        case 5120, 5121: return 1    // BYTE / UBYTE
        case 5122, 5123: return 2    // SHORT / USHORT
        case 5125, 5126: return 4    // UINT / FLOAT
        default: return 4
        }
    }

    /// 读出访问器全部分量并反量化为 Float（flat 数组，count × numComponents）
    private static func readFloats(_ acc: Accessor, views: [BufferView], bin: Data) -> [Float] {
        var out: [Float] = []
        guard let bvi = acc.bufferView, bvi >= 0, bvi < views.count else { return out }
        let v = views[bvi]
        let nComp = componentCount(of: acc.type)
        let cSize = componentSize(of: acc.componentType)
        let elemSize = cSize * nComp
        let stride = v.byteStride > 0 ? v.byteStride : elemSize
        let base = v.byteOffset + acc.byteOffset
        guard acc.count > 0, base >= 0 else { return out }
        out.reserveCapacity(acc.count * nComp)
        bin.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<acc.count {
                let p = base + i * stride
                guard p + elemSize <= raw.count else { break }
                for c in 0..<nComp {
                    let o = p + c * cSize
                    let f: Float
                    switch acc.componentType {
                    case 5126:
                        f = raw.loadUnaligned(fromByteOffset: o, as: Float.self)
                    case 5122:
                        let s = raw.loadUnaligned(fromByteOffset: o, as: Int16.self)
                        f = acc.normalized ? max(Float(s) / 32767, -1) : Float(s)
                    case 5123:
                        let u = raw.loadUnaligned(fromByteOffset: o, as: UInt16.self)
                        f = acc.normalized ? Float(u) / 65535 : Float(u)
                    case 5120:
                        let s = raw.loadUnaligned(fromByteOffset: o, as: Int8.self)
                        f = acc.normalized ? max(Float(s) / 127, -1) : Float(s)
                    case 5121:
                        let u = raw.loadUnaligned(fromByteOffset: o, as: UInt8.self)
                        f = acc.normalized ? Float(u) / 255 : Float(u)
                    case 5125:
                        let u = raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)
                        f = Float(u)
                    default:
                        f = 0
                    }
                    out.append(f)
                }
            }
        }
        return out
    }

    /// 索引读取（统一转 UInt32）
    private static func readIndices(_ acc: Accessor, views: [BufferView], bin: Data) -> [UInt32] {
        var out: [UInt32] = []
        guard let bvi = acc.bufferView, bvi >= 0, bvi < views.count else { return out }
        let v = views[bvi]
        let cSize = componentSize(of: acc.componentType)
        let stride = v.byteStride > 0 ? v.byteStride : cSize
        let base = v.byteOffset + acc.byteOffset
        guard acc.count > 0, base >= 0 else { return out }
        out.reserveCapacity(acc.count)
        bin.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<acc.count {
                let o = base + i * stride
                guard o + cSize <= raw.count else { break }
                let idx: UInt32
                switch acc.componentType {
                case 5121: idx = UInt32(raw.loadUnaligned(fromByteOffset: o, as: UInt8.self))
                case 5123: idx = UInt32(raw.loadUnaligned(fromByteOffset: o, as: UInt16.self))
                case 5125: idx = raw.loadUnaligned(fromByteOffset: o, as: UInt32.self)
                default:   idx = 0
                }
                out.append(idx)
            }
        }
        return out
    }

    // MARK: - 材质与贴图

    /// iOS 15–17 无 IBL 时把金属度压低，避免金属件渲染成黑块（与 .rk 管线策略一致）
    private static var hasImageBasedLight: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    private static func makeMaterial(_ p: MatParams,
                                     textures: [Int: TextureResource],
                                     tint: SIMD4<Float>? = nil,
                                     isWheel: Bool = false,
                                     isInterior: Bool = false,
                                     paintWrap: TextureResource? = nil,
                                     wheelStyle: String = "factory") -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        var c = p.baseColor
        let lowerName = p.name.lowercased()
        #if !CAKOCHE
        // ===== 1.11.3 配色修复（对齐岁岁长安 viewer3d.js）=====
        // 根因：GLB 贴图走 EXT_texture_webp，旧解析只读标准 source 导致贴图全丢，
        // 轮毂/内饰（baseColor=[1,1,1]）就渲染成纯白。贴图解析已修复，
        // 这里让贴图正常显色；兜底色只在「贴图确实没解出来」时启用，避免叠色失真。
        var extraClearcoat: Float = 0
        let hasTexture = p.textureIndex != nil && textures[p.textureIndex!] != nil

        // ① 轮毂：绝不吃车身 -gray tint（轮毂不是车漆）。贴图正常时保留本色；
        //    贴图缺失时用深枪灰兜底，避免白轮毂。
        if isWheel {
            if !hasTexture { c = SIMD4<Float>(0.20, 0.21, 0.23, c.w) }
        } else if let tint {
            c = SIMD4<Float>(c.x * tint.x, c.y * tint.y, c.z * tint.z, c.w)
        }

        // ② 尾灯：LOn 发光面已在上游过滤；剩下的 Light_Red / Tex_Light_Red 靠贴图
        //    与材质 factor 显红。仅当贴图缺失且材质几乎无红色时补一层红，
        //    避免灰漆 tint 把灯罩洗成灰色。
        let isTailRed = lowerName.contains("light") && lowerName.contains("red")
        if isTailRed && !hasTexture && c.x > c.z {
            c = SIMD4<Float>(0.62, 0.03, 0.04, c.w)
        }

        // ③ 内饰：贴图恢复后按贴图本色显示。只对「无贴图的白色哑光塑料」
        //    （顶棚/门板内衬）按岁岁长安 _dimHeadliner 压暗，避免纯白刺眼；
        //    纯黑塑料（亮度<0.10）微提亮，避免死黑块。有贴图的一律不动。
        if isInterior && !hasTexture {
            let lum = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
            if lowerName.contains("whitematteplastic") || (lum > 0.75) {
                c = SIMD4<Float>(c.x * 0.42, c.y * 0.42, c.z * 0.42, c.w)
            } else if lum < 0.10 {
                let k: Float = 0.20
                let target = SIMD3<Float>(0.09, 0.09, 0.10)
                c = SIMD4<Float>(c.x + (target.x - c.x) * k,
                                 c.y + (target.y - c.y) * k,
                                 c.z + (target.z - c.z) * k, c.w)
                extraClearcoat = 0.15
            }
        }
        #else
        // CAKOCHE：车体整色 tint，轮毂不吃灰 tint（原行为）
        if let tint, !isWheel {
            c = SIMD4<Float>(c.x * tint.x, c.y * tint.y, c.z * tint.z, c.w)
        }
        #endif
        let isGlass = lowerName.contains("glass") || lowerName.contains("window")
        var baseAlpha: CGFloat = 1
        if p.alphaMode == "BLEND" && p.textureIndex == nil {
            baseAlpha = isGlass ? 0.72 : 0.4
        } else {
            baseAlpha = CGFloat(c.w)
        }
        let tint = UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: baseAlpha)
        m.baseColor = .init(tint: tint)
        var metallic = p.metallic
        var roughness = p.roughness
        if !hasImageBasedLight, metallic > 0.3 {
            metallic = 0.25
            roughness = min(1.0, roughness * 1.4 + 0.12)
        }
        m.metallic = .init(floatLiteral: metallic)
        m.roughness = .init(floatLiteral: roughness)
        // 车漆类材质加一层薄清漆（与 .rk 管线一致，影棚级高光）
        let isPaintLike = lowerName.contains("carpaint") || lowerName.contains("car_paint")
            || lowerName.contains("cp_m") || lowerName.contains("paint")
        #if !CAKOCHE
        if isPaintLike {
            m.clearcoat = 0.9
            m.clearcoatRoughness = 0.06
        } else if extraClearcoat > 0 {
            m.clearcoat = .init(floatLiteral: extraClearcoat)
            m.clearcoatRoughness = 0.25
        }
        #else
        if isPaintLike {
            m.clearcoat = 0.9
            m.clearcoatRoughness = 0.06
        }
        #endif
        if let ti = p.textureIndex, let tex = textures[ti] {
            m.baseColor.texture = .init(tex)
        }
        // 1.19.0 个性车皮：车漆换成图案膜。tint 归一为白，让图案原色完整显示；
        // 清漆层保留（改色膜也有光泽）。UV 由上游按世界坐标投影生成。
        if let wrap = paintWrap {
            m.baseColor = .init(tint: UIColor.white)
            m.baseColor.texture = .init(wrap)
            m.metallic = .init(floatLiteral: 0.12)
            m.roughness = .init(floatLiteral: 0.32)
            m.clearcoat = 0.85
            m.clearcoatRoughness = 0.08
        }
        // 1.19.0 轮毂配色：灰度轮毂贴图乘一层目标 tint。原厂则不改。
        // PhysicallyBasedMaterial 的最终色 = tint × texture，灰度贴图保留明暗，tint 决定色调。
        if isWheel, let wheel = CarWrapStyle.wheels.first(where: { $0.id == wheelStyle }),
           let wt = wheel.tint, wheel.id != "factory" {
            m.baseColor.tint = wt
        }
        if p.alphaMode == "BLEND" {
            m.blending = .transparent(opacity: 1.0)
        }
        // 1.6.0：除玻璃外全部强制双面。GLB 的门内板 / A柱内衬 / 车顶内衬 /
        // 轮拱内壁都是单面朝外的薄片，从车内或打开车门后看背面会被剔除，
        // 露出空壳与壁纸背景。车外看时背面被车身正面遮挡（深度测试），不穿帮。
        // 玻璃保持单面：前挡风从车内看背面被剔除，正好透出座舱背景；
        // 若玻璃也双面，半透明正反面叠加会把前挡风糊成一片灰。
        if !isGlass { m.faceCulling = .none }
        return m
    }

    /// image 字节（WebP/PNG/JPEG）→ TextureResource
    ///
    /// 走「CGImage → PNG 临时文件 → TextureResource.load(contentsOf:)」：
    /// iOS 26 SDK 移除了 generate(from:) 旧重载（新签名要求 semantic 参数），
    /// 而 load(contentsOf:) 与 .rk 管线同款，全 SDK 版本稳定可用。
    private static func makeTexture(from bytes: Data) -> TextureResource? {
        guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        guard let png = UIImage(cgImage: cg).pngData() else { return nil }
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("glb_tex_\(UUID().uuidString).png")
        do {
            try png.write(to: url)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: url) }
        return try? TextureResource.load(contentsOf: url)
    }

    // MARK: - 几何兜底

    /// 缺 NORMAL 的 primitive：按面法线面积加权平均补算平滑法线
    private static func computeSmoothNormals(positions: [SIMD3<Float>],
                                             indices: [UInt32]) -> [SIMD3<Float>] {
        var normals = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let a = positions[Int(indices[i])]
            let b = positions[Int(indices[i + 1])]
            let c = positions[Int(indices[i + 2])]
            let n = simd_cross(b - a, c - a)
            normals[Int(indices[i])] += n
            normals[Int(indices[i + 1])] += n
            normals[Int(indices[i + 2])] += n
            i += 3
        }
        for k in normals.indices {
            normals[k] = simd_length(normals[k]) > 1e-9 ? simd_normalize(normals[k]) : SIMD3<Float>(0, 1, 0)
        }
        return normals
    }
}
