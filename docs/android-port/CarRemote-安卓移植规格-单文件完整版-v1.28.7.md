# CarRemote 安卓移植规格（单文件完整版 · v1.28.7）

> 本文件是 `CarRemote-安卓移植规格包-1.28.7.zip` 的单文件合订版，包含车况页布局与尺寸、
> 车牌系统、在线车皮三块功能的全部参数、算法与协议。安卓端照此实现即可。
> 车皮为 **iOS / Android 双端共用**同一份数据源，一次上架两端同时更新。

---


# CarRemote 安卓移植规格包（1.28.7）

同款安卓软件要更新三块功能：**车况页布局/尺寸**、**车牌系统**、**在线车皮**。本包把 iOS 现行实现的全部参数、算法与协议抽出来，安卓端照着实现即可。

## 包内目录

| 路径 | 内容 | 用途 |
|---|---|---|
| `参数/车况页布局参数.json` | 车况页全部尺寸、字号、间距、主题色 | Compose 复刻布局时直接取值 |
| `参数/车牌绘制参数.json` | 车牌数据模型、牌面绘制常量、贴牌几何、微调 UI | 车牌功能的核心参数表 |
| `参数/车牌贴牌标定表.json` | 13 款车型的牌照框标定（前后牌 y/w/h） | 按车型找牌照座位置 |
| `参数/在线车皮协议.json` | 清单格式、路径轮换、镜像源、缓存与选中态规则 | 实现免出包的车皮下发 |
| `源码/CarPlateConfig.swift` | iOS 车牌配置/持久化/JS 契约 | 逻辑参照，可直接翻译成 Kotlin |
| `源码/CarWrapCatalogService.swift` | iOS 在线车皮完整实现 | 逻辑参照，可直接翻译成 Kotlin |
| `源码/CarPlateView.swift` | iOS 车牌编辑页（省份选择 + 键盘 + 微调） | UI 参照 |
| `源码/gen_wraps.py` | 车皮贴图生成脚本（纯色金属漆） | 生成新车皮贴图 |
| `资源可直接拷贝/使用说明.md` | 哪些文件可直接拷贝、哪些以仓库为准 | 拷贝前必读 |
| `资源可直接拷贝/Cloud3D/` | `plateart.js`、`plate.css`、`plate-preview.html`、GA36 字体 | **车牌绘制可直接搬进安卓项目** |
| `资源可直接拷贝/在线车皮/` | 清单格式样例（catalog*.json） | 车皮协议的离线参照 |

## 三块功能的移植要点

### 一、车况页布局
- 结构：`ScrollView > VStack(spacing 12)`，水平内边距 16，底部留白 32。
- **全幅 3D 舞台**：宽度钉死屏幕全宽（抵消 16 内边距），高度铺满「车况卡片」上方全部空间；JS 侧按 `canvas.clientHeight / 358` 补偿相机距离，做到「框变大、车模像素大小不变」。
- 占位区高度 366 且 `allowsHitTesting(false)`，保证拖车模不带动页面滚动。
- 状态徽章、胎压小签、车况卡的字号/圆角/透明度都在 JSON 里逐条列出。

### 二、车牌系统
三条链路，安卓端都要有：
1. **牌面绘制**（Canvas 2D）：纯 Canvas 实现，与平台无关 —— `plateart.js` 直接搬过去用。GA36 字体子集（31 汉字 + 字母数字）一并拷贝，Android 用 `Typeface.createFromAsset("fonts/ga36_han.ttf")`。
2. **贴牌几何**（3D）：在车身保险杠上找牌照座平面。算法用 three.js 实现（深度网格采样），安卓若沿用 WebView + three.js 可直接用 `bundle.min.js`；若用原生引擎，需按 JSON 里的参数复刻（2cm 网格、8 点环形采样、凸出 6mm、倾角 ≤ 0.22）。
3. **状态同步**：Swift 侧通过 `window.Car3D.setPlate({on,type,prov,num})` 与 `window.Car3D.setPlateTune({F:{...},R:{...}})` 注入；页面未就绪时先存 `window.__pendingPlate`，`onCar3DReady` 时补发。安卓用 `evaluateJavascript` 等价调用即可。

### 三、在线车皮（免出包的关键，且**iOS / Android 双端共用同一份**）
- 车皮清单放 GitHub 仓库 `wraps/`，**iOS 与 Android 拉同一个清单、同一批贴图** —— 一次上架两端同时更新，各自不用发版。
- **坑点已填平**：jsDelivr 对 `@main` 的缓存最长 12 小时，同路径改内容不生效。做法是每次上架写**下一个编号路径**（`catalog.json` → `catalog2.json` → …），客户端并发扫 13 个候选路径 + 4 个 CDN 节点 + GitHub raw，取版本最大的一份。
- 贴图内容寻址：`wraps/tex/<id>_v<n>.png`，改色即换文件名，永不命中旧缓存。
- 客户端拦截 `textures/wraps/<id>.png` 请求，优先返回本地缓存的 `<id>_<version>.png`。
- 选中态三条规则见协议 JSON（区分「下架」与「清单没拉到」）。
- 两端一致性的 7 个必须对齐点 + 跨端过滤可选字段 `platforms`，见 `03_在线车皮规格.md` 末尾「双端共用」一节。

## 建议实施顺序
1. 车况页布局（先对齐视觉，改动最小、收益最快）
2. 车牌绘制（纯 JS，直接复用 `plateart.js`）+ 编辑页 UI
3. 贴牌几何（若安卓也用 WebView + three.js，直接复用 `bundle.min.js`，一天内可通）
4. 在线车皮（清单协议 + 缓存 + 拦截器）

## 两点提醒
- 车牌/车皮的**贴图资源不要进包**，全部走 CDN，否则每次改色都要重出包（安卓端同理）。
- 3D 车模 GLB 与 `bundle.min.js` 的坐标基准：车模 `model.position.y = 0`（参照 App 是 -0.6），`PLATE_FIT` 标定表已按 +0.6 修正，**移植时不要再叠加偏移**。


## 附：单文件版
本规格另有单文件合订版 `CarRemote-安卓移植规格-单文件完整版-v1.28.7.md`（全部内容合并在一个 Markdown 里，含四份 JSON 参数表附录），便于直接发给别人或贴进代码托管。


# 车况页布局与尺寸参数（安卓移植）

> 数值全部取自 iOS 现行实现（`DashboardView.swift` / `CarModelStage.swift` / `WebTheme.swift`，1.28.7）。
> 机器可读版见 `参数/车况页布局参数.json`。单位 pt ≈ dp。

## 1. 页面骨架

```
ScrollView（内容水平内边距 16，顶部 0）
└── VStack(spacing 12)
    ├── 顶部容器 VStack(spacing 12)   ← 同时是全幅 3D 舞台的背景层
    │   ├── HStack：车名胶囊 + Spacer + 刷新圆钮
    │   │    └── 车名胶囊下方：问候语（12pt medium / muted）
    │   └── 状态徽章行 HStack(spacing 6)
    ├── 车况卡片 SectionCard
    ├── 快捷控制卡 / 更多控制卡 / 位置入口卡 / 更多工具卡
    └── Spacer(minLength 32)
```

- 卡片之间间距由外层 `VStack(spacing: 12)` 统一控制。
- 顶部容器 `padding(.top, 2)`（比导航栏下沿再上移 2pt，避免与状态栏/灵动岛留白重复）。

## 2. 顶部行

**车名胶囊**（按钮，可改车名）
- 文字 16pt bold，单行；右侧 pencil 图标 10pt semibold / faint
- 内边距 水平 12 / 垂直 7，内部间距 6
- 背景 card2，圆角 10，1pt 描边 border

**刷新钮**
- 圆形直径 34，1pt 描边 border，透明填充
- 图标 `arrow.clockwise` 14pt bold / txt；刷新中换成缩放 0.75 的进度圈（tint muted）
- 只重拉车况，不下发唤醒指令

## 3. 全幅 3D 舞台（重点）

| 项 | 值 |
|---|---|
| 宽度 | `UIScreen.main.bounds.width`（屏幕全宽，抵消外层 16pt 内边距） |
| 基准高度 `stageBaseHeight` | **358** |
| 占位高度 | **366**（`Color.clear` + `allowsHitTesting(false)`） |
| 相机补偿 | `radius *= clamp(canvas.clientHeight / 358, 0.5, 2.0)` |
| JS 参数 | `&baseH=358` |

- 舞台作为顶部容器的 `.background(alignment: .top)`，高度撑满到车况卡片上沿；**车况卡片位置与高度完全不变**。
- 占位层不拦截触摸 → 拖动/捏合直接落到下层 WebView；手势与祖先滚动视图用 `require(toFail:)` 互斥，避免滑车模时带动页面。
- 非全幅场景（若安卓保留了独立舞台页）：座舱 300、常规外部 310+48、含座舱外部 340+48。

## 4. 状态徽章

- 行内间距 6，`padding(.top, 10)`；全部正常时显示单个绿色胶囊「车辆正常」，有异常时并排显示所有异常项（车门未锁 / 车窗未关 / 天窗未关 / 已启动）。
- 胶囊：圆点 6×6 + 文字 11pt semibold；内边距 水平 10 / 垂直 6；背景 = 状态色 opacity 0.09；1pt 描边 = 状态色 opacity 0.28；胶囊形。

## 5. 车况卡片

`HStack(alignment: .top, spacing: 12)`，左列 `VStack(spacing: 7)`。

第一行（对齐 firstTextBaseline，间距 4）：
- 油量图标 `fuelpump.fill` 12pt / amber
- 油量数值 **16pt bold**，等宽数字，txt
- 单位 `L` 11pt / faint
- 百分比 11pt 等宽 / muted
- 油箱容量 10pt 等宽 / faint，文案 `/ {容量}L 油箱`
- `Spacer()`
- 续航 **14pt bold** 等宽 / txt
- `km 续航` 10pt / faint

胎压小签：
- 10.5pt bold 等宽；最小宽 27；内边距 水平 3 / 垂直 2
- 低胎压：文字 red、背景 red opacity 0.06、描边 red opacity 0.45；正常：文字 txt、背景 card、描边 border
- 圆角 7；阴影 rgba(15,23,42,0.1)，半径 4，偏移 (0,1)

## 6. 主题色（浅色 / 深色）

| 名称 | 浅色 | 深色 |
|---|---|---|
| bg0 | #edf0f4 | #101318 |
| card | #ffffff | #181c23 |
| card2 | #f1f4f8 | #20252e |
| border | #e4e9f0 | #2a3038 |
| track | #e8edf3 | #2a3038 |
| txt | #1e293b | #e7eaef |
| muted | #64748b | #9aa3b2 |
| faint | #94a3b8 | #64748b |

固定色：blue #3b82f6、green #22c55e、amber #f59e0b、red #ef4444。

> 颜色必须用系统深浅色 trait 驱动（Android 用 `Configuration.uiMode` + `DayNight` 主题），不要在读取时取快照，否则切深色会出现「系统控件黑了、自定义白卡还是白的」。

## 7. 3D 页面 URL 参数

```
carlocal://<host>/?model=<modelCode>[&baseH=358]
```
开屏动画阶段追加：`&intro=1&stageTop=&stageHeight=&stageWidth=&screenHeight=`。


# 车牌系统规格（安卓移植）

> 机器可读版：`参数/车牌绘制参数.json`、`参数/车牌贴牌标定表.json`。
> 可直接复用的源码：`资源可直接拷贝/Cloud3D/plateart.js`（牌面绘制）、`资源可直接拷贝/Cloud3D/fonts/*.ttf`（GA36 子集）、`资源可直接拷贝/Cloud3D/bundle.min.js`（贴牌几何 + three.js 引擎）。

## 1. 数据模型与校验

| 字段 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `on` | bool | true | 是否显示车牌 |
| `type` | none / blue / green | blue | 蓝牌 / 新能源绿牌 / 不显示 |
| `prov` | 省份简称 | 京 | 31 个汉字之一 |
| `num` | 号码 | A12345 | 蓝牌 ≤6 位，绿牌 ≤7 位 |

- **省份表（31）**：京 津 冀 晋 蒙 辽 吉 黑 沪 苏 浙 皖 闽 赣 鲁 豫 鄂 湘 粤 桂 琼 渝 川 贵 云 藏 陕 甘 青 宁 新
- **字母表（24）**：A–Z 去掉 **I 和 O**（GA36 规定，避免与 1、0 混淆）
- **键盘**：数字 1–9、0 + 24 字母 = 34 键；7 列布局
- **规范化**：大写 → 只留字母数字 → 剔除 I/O → 截断到上限；`prov` 非法回退「京」；`on = on && type != none`
- **展示**：前 2 字 + `·` + 其余，例：`京·A12345`

## 2. 持久化

| 项 | key |
|---|---|
| 车牌配置 | `carremote.plate`（JSON） |
| 逐车型微调 | `carremote.plate.tune2.<modelCode 小写去 .glb>` |

配置变更发通知 `carremote.didChangePlate`，微调变更发 `carremote.didChangePlateTune`；3D 侧收到后立即重绘，不重载 WebView。

## 3. 牌面绘制（Canvas 2D，与平台无关）

设计画布 **1024×326**，内部按 1024 宽作图后整体缩放到实际画布（3D 贴图用 **3072×979**，预览用 2048×652），保证各处笔触比例一致。

### 3.1 字位与字高
- 槽宽 `SLOT=104.7`、槽间距 `GAP=27.9`、第 3 字起额外让位 `EXTRA=51.3`
- 总宽 `SLOT*n + GAP*(n-1) + (n>2 ? EXTRA : 0)`；缩放 `k = min(1, (W-80)/total)`
- 槽中心 `x0 + (SLOT/2 + i*(SLOT+GAP) + (i>=2 ? EXTRA : 0)) * k`，`x0 = (W-total*k)/2`
- **字高归一**：先用 200px 探针量墨迹高，再反推字号 `fs = INK_H * k * PROBE / inkH0`
  - 汉字目标墨迹高 220，字母 203（GA36 各汉字字身高度不齐，固定字号会让「京、吉」显小）

### 3.2 字形处理（清晰度的关键）
- 横向压扁成真牌的瘦长字身（只压不拉）：`sx = min(1, cap/inkW)`
  - cap：汉字稀疏字 114 / 常规 108，字母 101（都乘 k）
  - 分档依据 `inkRatio(c)`：72px 画布量墨迹像素占比，阈值 0.33 / 0.36
- 压扁后笔画变细 → **描边补浓度**（lineWidth = fs × 系数，字母再除以 `max(0.55, sx)`）
  - 汉字：ratio≥0.36 → 0.011；≥0.33 → 0.030；其余 0.044
  - 字母：宽字 → 0.013；其余 0.027
- 压印阴影：blur `0.9*k*px`，offsetY `1.0*k*px`，蓝牌 rgba(0,0,0,0.26)、绿牌 rgba(255,255,255,0.20)

### 3.3 配色
- 蓝牌底渐变（顶→底）：`#0a4396 → #083a8c → #06317e → #052768 → #031b4b`
- 绿牌底渐变：`#e8fce2 → #b0f090 → #63cf66 → #33a449 → #1e7c37`
- 字色：蓝牌 `#ffffff`，绿牌 `#08230f`
- 叠加层按顺序：中央提亮 → 顶灯横向光带 → 斜向镜面光（旋转 -0.19rad）→ 反光膜细纹（45°，间隔 13px，alpha 0.018）→ 金属颗粒（overlay 混合）→ 整体明暗 → 内暗角
- 牌缘：白边线宽 5.5（内缩 13）+ 外框线宽 3（内缩 4.5）；四颗铆钉在 (44,42)/(W-44,42)/(44,H-42)/(W-44,H-42)，凹坑半径 10.4、钉头 6.3
- 夜间：冷白 `overlay rgba(96,168,214,0.18)` + 顶部冷光 0.11

> 调色经验：叠加的白光越多蓝底越灰。1.28.7 把中央提亮、光带、镜面光全部减半后蓝色才"纯"起来。

### 3.4 字体
- `ga36_han.ttf`（7.9KB，31 汉字）、`ga36_lat.ttf`（4.5KB，36 码点），字重 700
- CSS（index.html 内联，WebView 场景需要）：
  ```css
  @font-face{font-family:"GA36Han";src:url("fonts/ga36_han.ttf") format("truetype");font-weight:400 900;font-display:block}
  ```
- 原生 Android：`Typeface.createFromAsset("fonts/ga36_han.ttf")`，Canvas 用 `Paint` + `setTypeface`
- 字体加载完成后要**重绘一次**（否则首帧用回退字形）：iOS 端派发 `platefontready` 事件，JS 清缓存键重绘；Android 端用 `Typeface` 的 `load()` 回调触发 invalidate

## 4. 贴牌几何（3D）

### 4.1 找牌照座平面
1. 遍历车漆网格顶点（跳过 `/shadow/i` 与内饰节点 `Int/Seat/Roof_Int/IP_Int`），量化整数顶点先除以归一化分母再乘 `matrixWorld`
2. 采样进 **2cm 网格**（`CELL=0.02`），记录每格最大/最小 z
   - 顶点步长 `stride = max(1, ceil(总顶点数/90000))`
   - 大平面顶点稀疏 → 另采样三角面中心，步长 `max(1, ceil(三角面数/25000))`
   - 过滤范围：`|x| ≤ 2.0`、`|z| ≤ 3.0`、`y ∈ [-2, 3]`
3. 表面查询：前牌取 `nearF = maxZ - 0.55` 以外最靠外的 z（最大），后牌取 `nearR = minZ + 0.55` 以外最靠内的 z（最小）；3×3 邻域搜索
4. **标定表**（`参数/车牌贴牌标定表.json`）给每车型前后牌的 `y/w/h`；缺省 `{ y: minY + 车高*0.34, w: 0.440, h: 0.140 }`
5. 8 点环形采样求 `zPlane`，再**凸出 0.006m**（像装在牌架上）
6. 倾角 `slope = (zTop - zBot)/(ph + 0.06)`，`|slope| > 0.22` 归零

### 4.2 三层结构
| 层 | 几何 | 材质 | z | renderOrder |
|---|---|---|---|---|
| 背板 | Box(pw+0.007, ph+0.005, 0.0045) | Standard，色 0x9aa1ac，rough 0.38，metal 0.75 | -0.004 | — |
| 牌面 | Plane(pw, ph) | **Basic**，色白，toneMapped=false，DoubleSide，polygonOffset -4/-4 | 0.0005 | 6 |
| 反光层 | Plane(pw, ph) | Standard，metal 0.5，rough 0.13，transparent，**AdditiveBlending**，depthWrite=false，envMapIntensity 1.25 | 0.0011 | 7 |

反光层色调：白天 `{op 0.08, color 0x164b8f}`、夜间 `{op 0.07, color 0x123a72}`。
**这层不透明度必须压低** —— 加法混合会直接冲淡深蓝底、把白字洗白（1.27.x 时是 0.22/0.14，是"车牌太浅发糊"的主因）。

### 4.3 尾门跟随
`s203 / s203phev / cd569 / s311 / s311phev / s311mca / s311mca1phev` 七款车型的后牌 Group 挂到 `LuggageDoor_P`，随上掀一起动。

## 5. 与 3D 的 JS 契约

```js
window.Car3D.setPlate({ on: true, type: 'blue', prov: '京', num: 'A12345' })
window.Car3D.setPlateTune({
  F: { dx: 0, dy: 0, dz: 0, sc: 1, tilt: 0 },
  R: { dx: 0, dy: 0, dz: 0, sc: 1, tilt: 0 }
})
```
- 页面未就绪：先写 `window.__pendingPlate` / `window.__pendingPlateTune`，`onCar3DReady` 时补发
- 渲染键：`[type, prov, num, night].join('|')`，同键不重绘
- 微调应用顺序：位置偏移 → 绕 X 轴倾角 → 缩放

## 6. 微调 UI（前后牌各自 5 项）

| 项 | 字段 | 范围 | 步长 | 单位 |
|---|---|---|---|---|
| 左右 | dx | -0.12 ~ 0.12 | 0.002 | m |
| 上下 | dy | -0.12 ~ 0.12 | 0.002 | m |
| 进退 | dz | -0.06 ~ 0.06 | 0.001 | m |
| 大小 | sc | 0.6 ~ 1.6 | 0.02 | 倍 |
| 倾角 | tilt | -25 ~ 25 | 1 | 度 |


# 在线车皮规格（安卓移植）

> 机器可读版：`参数/在线车皮协议.json`。iOS 完整实现见 `源码/CarWrapCatalogService.swift`（可直接翻译成 Kotlin）。
> **目标：以后新增 / 删除 / 改色车皮都只推 GitHub，用户点刷新即生效，永不重装 App。**

## 1. 整体流程

```
App 启动 / 用户点刷新
   └─ 并发拉取「13 个清单路径 × 5 个镜像源」→ 取版本最大的一份
        └─ 解析清单 → 合并进车皮列表 → 后台预下载全部在线贴图
             └─ 用户点选车皮 → 命中缓存直接切；未命中先下载再切
                  └─ 3D 车模请求 textures/wraps/<id>.png → 被本地缓存拦截命中
```

## 2. 清单格式

```json
{
  "version": 7,
  "versionTs": "20261226150000",
  "wraps": [
    {
      "id": "online_indian_gray",
      "name": "石墨金属灰",
      "subtitle": "冷调石墨深灰，纯色漆面不发白",
      "path": "wraps/tex/online_indian_gray_v3.png",
      "version": "3"
    }
  ]
}
```

| 字段 | 约束 |
|---|---|
| `version` | 整数，每次上架递增（旧客户端兼容字段） |
| `versionTs` | 定长时间戳字符串，**跨节点比较用这个** |
| `id` | 字母/数字/下划线/短横，≤60 字符，不能与内置「原厂」冲突，全局唯一 |
| `path` | 仓库内相对路径，必须 `.png` 结尾，不含 `..`，不以 `/` 开头 |
| `version`（条目级） | 贴图版本，改色时递增，用于缓存失效 |

**版本比较键**：`sortKey = versionTs 非空 ? versionTs : String.format("%020d", version)`。
定长 20 位，字典序即数值序，可跨节点、跨字段比较。
**更新判定**：清单内容与上次不同就更新（不只看版本号，避免同版本内容变更被吞）。

## 3. 路径轮换（解决 CDN 缓存的关键）

jsDelivr 对 `@main` 分支的缓存 TTL 最长 **12 小时**，同一路径改了内容不会立刻生效 —— 这就是早期"点了刷新没反应"的根因。

做法：**每次上架写入下一个编号的新路径**，该路径在 CDN 上必然未被缓存，客户端扫到就是最新。

```
wraps/catalog.json      ← 首选（也是旧路径兜底）
wraps/catalog2.json
wraps/catalog3.json
...
wraps/catalog12.json
```

上架时把新内容同时写进「下一个编号路径」+ `wraps/catalog.json`。

**贴图同理做内容寻址**：`wraps/tex/<id>_v<n>.png`，改色 = 换文件名 + 递增 version，**永远不会命中旧缓存**。

## 4. 镜像源（并发拉取，取最大版本）

| 源 | URL 模板 |
|---|---|
| jsDelivr 主 | `https://cdn.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}` |
| jsDelivr Gcore | `https://gcore.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}` |
| jsDelivr B-CDN | `https://jsdelivr.b-cdn.net/gh/{owner}/{repo}@{branch}/{path}` |
| jsDelivr 测试 | `https://testingcf.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}` |
| GitHub raw | `https://raw.githubusercontent.com/{owner}/{repo}/{branch}/{path}` |

各节点缓存相互独立，实测同一时刻会出现「主节点是旧版、其余节点是新版」的情况，所以**必须多节点并发取最大版本**，不能只打一个节点。
Android 端若用 OkHttp，建议 13 路径 × 5 源一次性并发（不存在的路径立刻 404，不拖时间），或先并发 3 个路径，未拿到更高版本再扫其余。

## 5. 缓存

| 项 | 值 |
|---|---|
| 目录 | `Caches/CarRemoteOnlineWraps/`（Android：`context.cacheDir/CarRemoteOnlineWraps`） |
| 文件名 | `<id>_<version>.png` |
| 命中规则 | 先精确匹配 `id_version.png`；找不到则按 `id_` 前缀取修改时间最新的一份 |
| 下载校验 | HTTP 2xx + 体积 > 1000 字节 + PNG 魔数 `89 50 4E 47` |
| 预下载 | 拉清单成功后后台预下载全部在线车皮（上限 24 款，约 0.5MB） |
| 离线 | 已下载的离线可用；缓存被系统清理后该车皮回退原厂 |
| 刷新节流 | 60 秒内不重复拉 CDN（首页每次进入都会触发）；手动刷新按钮走 `force=true` |

## 6. 3D 贴图路径与拦截

- 云端 three.js 固定按 `textures/wraps/<id>.png` 请求贴图（**不区分在线/内置**）。
- iOS 侧用自定义 scheme（`carlocal://`）拦截该路径，优先返回缓存目录里的 `<id>_<version>.png`，其次返回包内 `textures/wraps/<id>.png`。
- Android 端用 `WebViewClient.shouldInterceptRequest` 实现同样逻辑即可，**在线车皮与内置车皮走同一条路径**，无需改 three.js。

## 7. 选中态规则（`safeWrapID`）

| 情况 | 处理 |
|---|---|
| id 在清单中 | 直接用 |
| 清单已拉到，但 id 不在清单 | 车皮被下架 → **回退「原厂」** |
| 清单还没拉到（冷启动断网） | **保留原 id**，避免把已选车皮误打回原厂 |

要区分后两种情况，需要一个 `catalogLoaded` 布尔标记（清单成功拉过一次就置 true）。

## 8. 内置车皮现状

- 内置只剩 **「原厂」**（id=`factory`，无贴图），作用是冷启动/断网兜底，且不占安装包体积。
- 其余全部在线下发。

## 9. 贴图规格与 UV 约定

- 尺寸 **1024×512**，车身展开图，**box-project（包围盒投影）** UV
- x 轴 = 车身长度方向，y 轴 = 车身竖直方向（上下对称）
- 只做各向同性 / 纵向柔和的渐变与反射带，**不要做会因方向出错的花纹**
- 纯色漆**不要叠低频噪声**：在车身大面积投影下会放大成明显云斑（用户反馈"一坨一坨"就是它）
- 生成器见 `源码/gen_wraps.py`：基色 + 沿车身长度的平滑反射带 + 腰线窄高光 + 上下柔和收边，单张约 50–100KB

## 10. 上架操作（免出包）

1. 生成/准备贴图 → `wraps/tex/<id>_v<n>.png`
2. 在 `wraps/catalog<N+1>.json` 写条目，递增 `version`、填 `versionTs`
3. 同一份内容同步到 `wraps/catalog.json`
4. push → 用户刷新即见

Android 端只要实现了「13 个候选路径 × 5 个镜像源并发 + 取最大版本 + 内容寻址贴图」，以后就再也不用发版了。

---

# 双端共用（iOS + Android 一起更新）

**车皮只有一份数据源**：GitHub 仓库的 `wraps/` 目录。iOS 与 Android 拉的是**同一个清单、同一批贴图**，不存在"苹果有安卓没有"的情况。

```
        ┌──────────────── 仓库 wraps/（唯一数据源）────────────────┐
        │  catalog.json … catalog12.json   ← 清单（路径轮换）      │
        │  tex/<id>_v<n>.png               ← 贴图（内容寻址）      │
        └───────────┬─────────────────────────────┬───────────────┘
                    │ jsDelivr / GitHub raw        │
             ┌──────┴──────┐                ┌─────┴─────┐
             │  iOS App    │                │ Android   │
             │ 刷新即生效  │                │ 刷新即生效 │
             └─────────────┘                └───────────┘
```

**一次上架，两端同时更新**：只改仓库 → push → iOS 与 Android 各自点刷新，**同一时刻看到同一批车皮**，不需要各自发版。

## 两端必须实现一致的协议（这是"一起更新"的技术前提）

| 环节 | 约定 | 不一致会怎样 |
|---|---|---|
| 清单来源 | 同一仓库、同一分支、同一批编号路径 | 两端看到的款式数不同 |
| 版本比较键 | `versionTs`（定长 20 位时间戳）优先，否则 `%020d` 的 `version` | 一端认为"已是最新"、另一端还在刷新 |
| 更新判定 | 清单**内容**与上次不同即更新（不只看版本号） | 同版本内容变更被吞 |
| 贴图命名 | 内容寻址 `<id>_v<n>.png` | 改了颜色却命中旧缓存 |
| 缓存 key | `<id>_<version>.png` | 两端缓存对不上号 |
| 选中态规则 | 清单未达→保留原 id；已达但不在清单→回退原厂 | 下架的车皮在另一端还留着 |
| 预下载 | 拉清单后后台预下载全部在线车皮 | 一端秒切、另一端要等下载 |

**建议两端都显示清单版本号**（`versionTs`），例如「在线车皮已同步 · 共 15 款 · 版本 20261226150000」。这样一旦两端显示的版本号不同，一眼就能看出是缓存没刷新，而不是"某个平台没更新"。
> iOS 现状：提示文案为「在线车皮已同步 · 共 N 款在线款可用」，**暂未显示版本号**。这是可选增强，若要加需 iOS / Android 各自发一版；不影响功能。

## 跨端过滤（可选字段，两端都能安全忽略）

清单条目里可加 `platforms` 字段做端侧过滤，当前 iOS 客户端解析时只取已知字段、忽略未知字段，因此**加这个字段不会破坏现有 iOS 版本**：

```json
{
  "id": "online_circuit",
  "name": "赛博电路",
  "subtitle": "仅安卓上架",
  "path": "wraps/tex/online_circuit_v1.png",
  "version": "1",
  "platforms": ["android"]
}
```
- 不写 `platforms` = 两端通用（推荐默认）；
- 写了则只有列出的平台显示（`ios` / `android`）；
- Android 端实现时记得：字段缺失 = 不过滤。

## 两端同步上架操作（免出包）

1. 贴图放 `wraps/tex/<id>_v<n>.png`（改色就换文件名 + 递增 version）
2. 写清单 → `wraps/catalog<N+1>.json`（新编号路径，CDN 必然未缓存），同时同步到 `wraps/catalog.json`
3. 递增 `version`、填 `versionTs`（当前时间戳，格式 `yyyyMMddHHmmss`）
4. push → **iOS 与 Android 同时刷新即可见**，两端都不用发版


---

# 附录 A · 机器可读参数表（JSON）

> 以下四份参数表与上文同源，供程序读取或直接转成 Kotlin 常量 / Compose 主题。

## A1 · 车况页布局与尺寸参数

```json
{
  "_说明": "CarRemote 安卓移植 · 车况页布局与尺寸参数（全部取自 iOS 现行实现 CarRemote/Views/DashboardView.swift + CarModelStage.swift，1.28.7）",
  "_单位": "pt/dp（iOS point ≈ Android dp）",

  "页面结构": {
    "根容器": "NavStack > ScrollView > VStack(spacing=12)",
    "ScrollView_内容水平内边距": 16,
    "ScrollView_内容顶部内边距": 0,
    "外层VStack_间距": 12,
    "底部留白_Spacer": 32,
    "卡片区顺序": [
      "顶部容器(车名胶囊+刷新钮+状态徽章)",
      "车况卡片 vehicleInfoCard",
      "快捷控制卡 quickControlsCard",
      "更多控制卡 moreControlsCard",
      "位置入口卡 locationEntryCard",
      "更多工具卡 moreToolsCard"
    ]
  },

  "顶部容器": {
    "容器间距": 12,
    "容器顶部内边距": 2,
    "说明": "顶部容器同时作为「全幅 3D 舞台」的背景层，宽度钉死屏幕全宽以抵消外层 16pt 内边距",
    "车名胶囊": {
      "字号": "16 / bold",
      "内边距": {"水平": 12, "垂直": 7},
      "内部间距": 6,
      "背景色": "card2",
      "圆角": 10,
      "描边": {"宽度": 1, "颜色": "border"},
      "编辑图标": {"符号": "pencil", "字号": 10, "字重": "semibold", "颜色": "faint"},
      "文字最大行数": 1
    },
    "刷新按钮": {
      "外框": {"形状": "圆形", "直径": 34, "描边宽度": 1, "描边色": "border"},
      "图标": {"符号": "arrow.clockwise", "字号": 14, "字重": "bold", "颜色": "txt"},
      "加载态": "旋转进度指示器 scale 0.75, tint muted",
      "行为": "只重拉车况，不下发唤醒指令"
    },
    "问候语": {"字号": 12, "字重": "medium", "颜色": "muted", "文案": "早/上午/中午/下午/晚上好，尊贵的车主"}
  },

  "全幅3D舞台": {
    "宽度": "UIScreen.main.bounds.width（屏幕全宽，抵消外层 16pt 内边距）",
    "基准高度_stageBaseHeight": 358,
    "占位高度": 366,
    "占位说明": "Color.clear + allowsHitTesting(false)，拖动/捏合直接落到下层 WebView",
    "相机补偿公式": "radius *= clamp(canvas.clientHeight / 358, 0.5, 2.0)",
    "JS_URL参数": "&baseH=358",
    "非全幅场景高度": {
      "座舱内部": 300,
      "常规外部": "310 + 48 = 358",
      "含座舱时外部": "340 + 48 = 388"
    },
    "触摸处理": "手写平移与捏合缩放；祖先滚动视图加 require(toFail:) 互斥，避免滑动车模时带动页面",
    "渲染暂停": "父 ScrollView 滚动时暂停 WebGL 提交"
  },

  "状态徽章": {
    "行间距": 6,
    "顶部内边距": 10,
    "正常文案": "车辆正常",
    "胶囊": {
      "圆点尺寸": 6,
      "文字": {"字号": 11, "字重": "semibold"},
      "内边距": {"水平": 10, "垂直": 6},
      "背景": "状态色 opacity 0.09",
      "描边": {"宽度": 1, "颜色": "状态色 opacity 0.28"},
      "形状": "胶囊"
    },
    "异常文案": ["车门未锁", "车窗未关", "天窗未关", "已启动"]
  },

  "车况卡片": {
    "组件": "SectionCard（圆角卡片，sakura=false）",
    "内布局": "HStack(alignment=top, spacing=12) + 左列 VStack(spacing=7)",
    "第一行_油量续航": {
      "对齐": "firstTextBaseline",
      "间距": 4,
      "油量图标": {"符号": "fuelpump.fill", "字号": 12, "颜色": "amber"},
      "油量数值": {"字号": 16, "字重": "bold", "数字字体": "等宽(monospacedDigit)", "颜色": "txt"},
      "单位L": {"字号": 11, "颜色": "faint"},
      "百分比": {"字号": 11, "数字字体": "等宽", "颜色": "muted"},
      "油箱容量": {"字号": 10, "数字字体": "等宽", "颜色": "faint", "文案": "/ {容量}L 油箱"},
      "续航": {"字号": 14, "字重": "bold", "数字字体": "等宽", "颜色": "txt"},
      "续航单位": {"字号": 10, "颜色": "faint", "文案": "km 续航"}
    },
    "胎压标签": {
      "字号": 10.5,
      "字重": "bold",
      "数字字体": "等宽",
      "最小宽度": 27,
      "内边距": {"水平": 3, "垂直": 2},
      "背景": "低于阈值 red opacity 0.06，否则 card",
      "圆角": 7,
      "描边": {"宽度": 1, "颜色": "低于阈值 red opacity 0.45，否则 border"},
      "阴影": {"颜色": "rgba(15,23,42,0.1)", "半径": 4, "x": 0, "y": 1},
      "低胎压文字色": "red，否则 txt"
    }
  },

  "主题色表": {
    "_说明": "浅色 / 深色两套（WebTheme.swift，取自网页版 :root CSS 变量）",
    "bg0": ["#edf0f4", "#101318"],
    "card": ["#ffffff", "#181c23"],
    "card2": ["#f1f4f8", "#20252e"],
    "border": ["#e4e9f0", "#2a3038"],
    "track": ["#e8edf3", "#2a3038"],
    "txt": ["#1e293b", "#e7eaef"],
    "muted": ["#64748b", "#9aa3b2"],
    "faint": ["#94a3b8", "#64748b"],
    "blue": "#3b82f6",
    "green": "#22c55e",
    "amber": "#f59e0b",
    "red": "#ef4444"
  }
}
```

## A2 · 车牌绘制参数

```json
{
  "_说明": "CarRemote 安卓移植 · 车牌系统全部绘制与贴牌参数（取自 plateart.js / bundle.min.js / CarPlateConfig.swift，1.28.7）",

  "数据模型": {
    "字段": {
      "on": "bool，默认 true",
      "type": "none | blue | green，默认 blue",
      "prov": "省份简称，默认「京」",
      "num": "号码，默认「A12345」"
    },
    "maxLength": {"blue": 6, "green": 7},
    "provinces": ["京","津","冀","晋","蒙","辽","吉","黑","沪","苏","浙","皖","闽","赣","鲁","豫","鄂","湘","粤","桂","琼","渝","川","贵","云","藏","陕","甘","青","宁","新"],
    "letters": ["A","B","C","D","E","F","G","H","J","K","L","M","N","P","Q","R","S","T","U","V","W","X","Y","Z"],
    "letters_说明": "GA36 不用 I、O，避免与 1、0 混淆",
    "键盘键位": "数字 1-9,0 + 24 个字母 = 34 键",
    "规范化规则": [
      "num 转大写",
      "只保留字母与数字",
      "剔除字母 I 与 O",
      "截断到 maxLength",
      "prov 不在省份表内则回退「京」",
      "on = on && type != none"
    ],
    "展示文本": "前 2 字 + 「·」 + 剩余；例：京·A12345",
    "摘要": "显示文本 + 「 · 蓝牌 / 新能源绿牌」；type=none 时显示「未显示」"
  },

  "持久化": {
    "配置key": "carremote.plate（JSON 序列化）",
    "微调key前缀": "carremote.plate.tune2.<modelCode小写去.glb>",
    "通知": ["carremote.didChangePlate", "carremote.didChangePlateTune"]
  },

  "JS_契约": {
    "setPlate": {
      "调用": "window.Car3D.setPlate({on, type, prov, num})",
      "未就绪时": "先存 window.__pendingPlate，onCar3DReady 时补发",
      "缓存键": "[type, prov, num, night].join('|')，同键不重绘"
    },
    "setPlateTune": {
      "调用": "window.Car3D.setPlateTune({F:{dx,dy,dz,sc,tilt}, R:{...}})",
      "未就绪时": "window.__pendingPlateTune",
      "合并策略": "与默认轴逐字段合并（缺失字段补 0 / sc=1）"
    },
    "字体就绪": "document.fonts.load('700 100px \"GA36Lat\"') 与 GA36Han 完成后派发 platefontready 事件 → 清缓存键重绘",
    "3D渲染": "MeshBasicMaterial + toneMapped=false（不吃光照），颜色即贴图本身"
  },

  "牌面绘制": {
    "设计画布": {"宽": 1024, "高": 326},
    "3D贴图画布": {"宽": 3072, "高": 979, "说明": "车牌在屏上很小，靠像素密度扛清晰度"},
    "坐标常量_基于1024宽": {
      "SLOT_字符槽宽": 104.7,
      "GAP_槽间距": 27.9,
      "EXTRA_第3字起额外让位": 51.3,
      "总宽公式": "SLOT*n + GAP*(n-1) + (n>2 ? EXTRA : 0)",
      "缩放系数k": "min(1, (W-80)/total)",
      "槽中心": "x0 + (SLOT/2 + i*(SLOT+GAP) + (i>=2 ? EXTRA : 0)) * k",
      "x0": "(W - total*k)/2"
    },
    "字高归一": {
      "探针字号PROBE": 200,
      "汉字墨迹高INK_H_HAN": 220,
      "字母墨迹高INK_H_LAT": 203,
      "算法": "先用 200px 探针量墨迹高，再反推字号 fs = INK_H * k * PROBE / inkH0，保证所有字墨迹等高"
    },
    "横向压缩": {
      "说明": "真实车牌字身瘦长，只压不拉",
      "cap汉字_稀疏": 114,
      "cap汉字_常规": 108,
      "cap字母": 101,
      "sx": "min(1, cap/inkW)",
      "分档依据": "inkRatio(c)：72px 画布量墨迹像素占比，阈值 0.33 / 0.36"
    },
    "描边补浓度": {
      "汉字": {"ratio>=0.36": 0.011, "ratio>=0.33": 0.030, "其他": 0.044},
      "字母": {"宽字(inkW>cap*0.45)": 0.013, "其他": 0.027},
      "字母修正": "除以 max(0.55, sx)"
    },
    "压印阴影": {
      "阴影色": {"蓝牌": "rgba(0,0,0,0.26)", "绿牌": "rgba(255,255,255,0.20)"},
      "blur": "0.9 * k * px",
      "offsetY": "1.0 * k * px"
    },
    "字色": {"蓝牌": "#ffffff", "绿牌": "#08230f"},
    "蓝牌底色渐变": {
      "0": "#0a4396", "0.12": "#083a8c", "0.42": "#06317e", "0.74": "#052768", "1": "#031b4b"
    },
    "绿牌底色渐变": {
      "0": "#e8fce2", "0.28": "#b0f090", "0.60": "#63cf66", "0.86": "#33a449", "1": "#1e7c37"
    },
    "牌面叠加_按顺序": [
      {"层": "中央提亮", "参数": "径向渐变，中心 rgba(70,140,255,0.05)，0.42 处 rgba(255,255,255,0.02)，边缘 rgba(0,0,0,0.20)"},
      {"层": "顶灯横向光带", "参数": "0→0.015, 0.20→0.055, 0.36→0.035, 0.62→0.015 的白色渐变"},
      {"层": "斜向镜面光", "参数": "旋转 -0.19rad，宽度 0.085W，峰值 0.085 白"},
      {"层": "反光膜细纹", "参数": "45° 斜线，间隔 13px，alpha 0.018"},
      {"层": "金属颗粒", "参数": "128×128 噪点图案 repeat，overlay 混合，alpha 14/255"},
      {"层": "整体明暗", "参数": "左上 rgba(255,255,255,0.03) → 右下 rgba(0,0,0,0.12)"},
      {"层": "内暗角", "参数": "径向，0.74 处 rgba(0,0,0,0.05)，1 处 rgba(0,0,0,0.17)"}
    ],
    "牌缘": {
      "白边": {"线宽": 5.5, "颜色": "蓝牌 rgba(248,251,255,0.72) / 绿牌 rgba(255,255,255,0.82)", "内缩": 13},
      "外框": {"线宽": 3, "颜色": "蓝牌 rgba(0,0,0,0.36) / 绿牌 rgba(0,40,10,0.22)", "内缩": 4.5}
    },
    "铆钉": {
      "数量": 4,
      "坐标": ["(44,42)", "(W-44,42)", "(44,H-42)", "(W-44,H-42)"],
      "凹坑半径": 10.4,
      "钉头半径": 6.3
    },
    "夜间模式": {
      "冷白叠加": "overlay 混合 rgba(96,168,214,0.18)",
      "顶部冷光": "线性渐变 rgba(196,228,255,0.11) → 透明，覆盖上 55%"
    }
  },

  "字体": {
    "文件": ["ga36_han.ttf（7.9KB，31 个汉字）", "ga36_lat.ttf（4.5KB，36 个码点）"],
    "字重": "700",
    "CSS": "@font-face{font-family:\"GA36Han\";src:url(\"fonts/ga36_han.ttf\") format(\"truetype\");font-weight:400 900;font-display:block}",
    "安卓用法": "把两个 ttf 放 assets/fonts/，用 Typeface.createFromAsset(\"fonts/ga36_han.ttf\")；Android Canvas 用 Paint.setTypeface + setFakeBoldText 或直接用 700 字重"
  },

  "贴牌几何算法": {
    "_说明": "在 3D 车身上给前后保险杠找牌照座平面（three.js 实现，安卓若用原生引擎需按此复刻）",
    "深度网格": {
      "CELL_网格边长": 0.02,
      "顶点采样步长": "stride = max(1, ceil(总顶点数 / 90000))",
      "三角面中心补点": "tStep = max(1, ceil(三角面数 / 25000))",
      "过滤范围": {"|x|": 2.0, "|z|": 3.0, "y": [-2, 3]},
      "用途": "记录每个 (x,y) 格点的最大/最小 z"
    },
    "表面查询": {
      "近前表面阈值": "nearF = maxZ - 0.55",
      "近后表面阈值": "nearR = minZ + 0.55",
      "邻域": "3×3 格点搜索",
      "取面": "前牌取最靠近外表面的 z（最大），后牌取最小"
    },
    "牌照框": {
      "标定表": "PLATE_FIT（见 PLATE_FIT_标定表.json），按车型给前后牌的 y 中心 / w 宽 / h 高（米）",
      "缺省值": "{ y: minY + H*0.34, w: 0.440, h: 0.140 }",
      "环形采样点": [
        "(-hw-0.035, 0)", "(hw+0.035, 0)", "(0, hh+0.030)", "(0, -hh-0.030)",
        "(-hw-0.02, hh+0.02)", "(hw+0.02, hh+0.02)", "(-hw-0.02, -hh-0.02)", "(hw+0.02, -hh-0.02)"
      ],
      "zPlane": "取环上有效点的前牌最大值 / 后牌最小值；再凸出 0.006 m（像装在牌架上）",
      "倾角slope": "(zTop - zBot) / (ph + 0.06)，|slope| > 0.22 时归零"
    },
    "三层结构": {
      "背板": {
        "几何": "BoxGeometry(pw+0.007, ph+0.005, 0.0045)",
        "材质": {"类型": "MeshStandardMaterial", "颜色": "0x9aa1ac", "roughness": 0.38, "metalness": 0.75},
        "位置z": -0.004
      },
      "牌面": {
        "几何": "PlaneGeometry(pw, ph)",
        "材质": {"类型": "MeshBasicMaterial", "颜色": "0xffffff", "toneMapped": false, "side": "DoubleSide", "polygonOffsetFactor": -4, "polygonOffsetUnits": -4},
        "位置z": 0.0005,
        "renderOrder": 6
      },
      "反光层": {
        "几何": "PlaneGeometry(pw, ph)",
        "材质": {"类型": "MeshStandardMaterial", "metalness": 0.5, "roughness": 0.13, "transparent": true, "blending": "AdditiveBlending", "depthWrite": false, "side": "DoubleSide", "envMapIntensity": 1.25},
        "位置z": 0.0011,
        "renderOrder": 7,
        "色调_白天": {"op": 0.08, "color": "0x164b8f"},
        "色调_夜间": {"op": 0.07, "color": "0x123a72"},
        "说明": "加法混合层不透明度必须压低，否则深蓝底会被冲淡、白字发虚"
      }
    },
    "尾门跟随": {
      "车型": ["s203.glb", "s203phev.glb", "cd569.glb", "s311.glb", "s311phev.glb", "s311mca.glb", "s311mca1phev.glb"],
      "做法": "后牌 Group 挂到 LuggageDoor_P 节点，随上掀一起动"
    }
  },

  "微调UI": {
    "项": [
      {"名": "左右", "字段": "dx", "范围": [-0.12, 0.12], "步长": 0.002, "单位": "m"},
      {"名": "上下", "字段": "dy", "范围": [-0.12, 0.12], "步长": 0.002, "单位": "m"},
      {"名": "进退", "字段": "dz", "范围": [-0.06, 0.06], "步长": 0.001, "单位": "m"},
      {"名": "大小", "字段": "sc", "范围": [0.6, 1.6], "步长": 0.02, "单位": "倍"},
      {"名": "倾角", "字段": "tilt", "范围": [-25, 25], "步长": 1, "单位": "度"}
    ],
    "前后各自独立": true,
    "应用顺序": "位置偏移 → 倾角(绕 X 轴) → 缩放"
  }
}
```

## A3 · 车牌贴牌标定表

```json
{
  "_说明": "CarRemote 车牌逐车型标定表（bundle.min.js 里的 PLATE_FIT，1.28.7）。前后保险杠牌照框：中心高度 y、宽 w、高 h，单位米；车身局部坐标系，y=0 为车底。标定值已相对参照 App 的 model.position.y=-0.6 做过 +0.6 修正。",
  "_安卓用法": "按 GLB 文件名查表；表里没有就用缺省 { y: minY + 车高*0.34, w: 0.440, h: 0.140 }",
  "单位": "米",
  "数据": {
    "c211.glb":         {"F": {"y": 0.500, "w": 0.440, "h": 0.140}, "R": {"y": 0.502, "w": 0.440, "h": 0.140}},
    "c281.glb":         {"F": {"y": 0.477, "w": 0.452, "h": 0.160}, "R": {"y": 0.527, "w": 0.440, "h": 0.140}},
    "c281phev.glb":     {"F": {"y": 0.466, "w": 0.480, "h": 0.146}, "R": {"y": 0.508, "w": 0.440, "h": 0.140}},
    "c589.glb":         {"F": {"y": 0.488, "w": 0.450, "h": 0.140}, "R": {"y": 0.485, "w": 0.440, "h": 0.140}},
    "c589phev.glb":     {"F": {"y": 0.488, "w": 0.450, "h": 0.140}, "R": {"y": 0.485, "w": 0.440, "h": 0.140}},
    "cd569.glb":        {"F": {"y": 0.557, "w": 0.433, "h": 0.160}, "R": {"y": 0.975, "w": 0.440, "h": 0.140}},
    "s202.glb":         {"F": {"y": 0.552, "w": 0.439, "h": 0.124}, "R": {"y": 0.681, "w": 0.440, "h": 0.140}},
    "s203.glb":         {"F": {"y": 0.567, "w": 0.461, "h": 0.142}, "R": {"y": 0.895, "w": 0.440, "h": 0.140}},
    "s203phev.glb":     {"F": {"y": 0.567, "w": 0.461, "h": 0.142}, "R": {"y": 0.895, "w": 0.440, "h": 0.140}},
    "s311.glb":         {"F": {"y": 0.583, "w": 0.448, "h": 0.155}, "R": {"y": 1.043, "w": 0.440, "h": 0.140}},
    "s311phev.glb":     {"F": {"y": 0.562, "w": 0.445, "h": 0.150}, "R": {"y": 0.964, "w": 0.440, "h": 0.140}},
    "s311mca.glb":      {"F": {"y": 0.572, "w": 0.445, "h": 0.150}, "R": {"y": 0.970, "w": 0.440, "h": 0.140}},
    "s311mca1phev.glb": {"F": {"y": 0.572, "w": 0.445, "h": 0.150}, "R": {"y": 0.970, "w": 0.440, "h": 0.140}}
  },
  "后牌跟随尾门上掀的车型": ["s203.glb", "s203phev.glb", "cd569.glb", "s311.glb", "s311phev.glb", "s311mca.glb", "s311mca1phev.glb"],
  "默认值": {"y": "minY + 车高 * 0.34", "w": 0.440, "h": 0.140}
}
```

## A4 · 在线车皮协议

```json
{
  "_说明": "CarRemote 在线车皮协议（1.28.6 起车皮全部由云端下发，1.28.7 为现行版本）",
  "_仓库": {
    "owner": "shilei756",
    "repo": "CarRemote",
    "branch": "main"
  },
  "清单格式": {
    "顶层": {
      "version": "整数版本，每次上架递增（旧客户端兼容字段）",
      "versionTs": "定长时间戳字符串，跨节点比较用（推荐字段）",
      "wraps": "车皮数组"
    },
    "车皮条目": {
      "id": "唯一标识，字母/数字/下划线/短横，长度 ≤ 60；不能与内置「原厂」冲突",
      "name": "显示名",
      "subtitle": "副标题/说明",
      "path": "仓库内相对路径，必须以 .png 结尾，不能含 .. 或以 / 开头",
      "version": "该车皮贴图版本号，用于缓存失效（改名即换版本）"
    },
    "示例": {
      "version": 7,
      "versionTs": "20261226150000",
      "wraps": [
        {
          "id": "purple_cartoon",
          "name": "紫粉卡通",
          "subtitle": "紫色车身+可爱卡通",
          "path": "wraps/tex/purple_cartoon_v1.png",
          "version": "1"
        },
        {
          "id": "online_indian_gray",
          "name": "石墨金属灰",
          "subtitle": "冷调石墨深灰",
          "path": "wraps/tex/online_indian_gray_v3.png",
          "version": "3"
        }
      ]
    }
  },
  "上架路径轮换": {
    "_为什么": "jsDelivr 对 @main 分支的缓存 TTL 最长 12 小时，同一路径改了内容也不会立刻生效",
    "_做法": "每次上架写入下一个编号的新路径，该路径 CDN 必然未缓存 → 客户端扫到即最新",
    "候选路径": [
      "wraps/catalog.json",
      "wraps/catalog2.json",
      "wraps/catalog3.json",
      "wraps/catalog4.json",
      "wraps/catalog5.json",
      "wraps/catalog6.json",
      "wraps/catalog7.json",
      "wraps/catalog8.json",
      "wraps/catalog9.json",
      "wraps/catalog10.json",
      "wraps/catalog11.json",
      "wraps/catalog12.json"
    ],
    "贴图命名": "wraps/tex/<id>_v<version>.png（内容寻址：改色 = 换文件名 + 递增 version）"
  },
  "镜像源": {
    "jsDelivr节点": [
      "https://cdn.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}",
      "https://gcore.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}",
      "https://jsdelivr.b-cdn.net/gh/{owner}/{repo}@{branch}/{path}",
      "https://testingcf.jsdelivr.net/gh/{owner}/{repo}@{branch}/{path}"
    ],
    "GitHub原始": "https://raw.githubusercontent.com/{owner}/{repo}/{branch}/{path}",
    "策略": "全部并发拉取，取版本最大的一份；任一节点拿到贴图即算成功"
  },
  "版本比较": {
    "sortKey": "versionTs 非空则用 versionTs，否则用 String.format('%020d', version)",
    "说明": "长度固定 20 位，字典序即数值序，可跨节点/跨字段比较",
    "更新判定": "清单内容与上次不同即更新（不只看版本号）"
  },
  "缓存": {
    "目录": "Caches/CarRemoteOnlineWraps/（安卓：context.cacheDir 或 filesDir 下的同名目录）",
    "文件名": "<id>_<version>.png",
    "命中规则": "先精确匹配 id_version.png；找不到则按 id 前缀取修改时间最新的一个",
    "下载校验": "HTTP 2xx 且 > 1000 字节且 PNG 魔数 89 50 4E 47",
    "预下载": "拉清单成功后后台预下载全部在线车皮（上限 24 款，总计约 0.5MB）",
    "离线": "已下载的贴图离线可用；缓存被系统清理后车皮回退原厂"
  },
  "3D贴图路径": {
    "约定": "云端 three.js 按 textures/wraps/<id>.png 请求贴图",
    "拦截": "安卓端用 WebViewAssetLoader / shouldInterceptRequest 拦截该路径，优先返回缓存目录里的 <id>_<version>.png，其次返回 assets 里的同名文件"
  },
  "选中态规则_safeWrapID": {
    "1_在清单中": "直接使用该 id",
    "2_清单已拉到但不在清单中": "说明车皮被下架 → 回退「factory」原厂",
    "3_清单还没拉到（冷启动断网）": "保留原 id，避免把已选车皮误打回原厂",
    "实现提示": "需要一个「catalogLoaded」布尔标记，区分情况 2 和 3"
  },
  "内置车皮": {
    "现状": "仅「原厂」(id=factory, textureName 为空，无贴图)，其余全部走云端",
    "作用": "冷启动 / 断网时的兜底，且不占安装包体积"
  },
  "上架操作流程_免出包": [
    "1. 生成/准备贴图 PNG（1024×512，车身展开图，box-project UV）",
    "2. 放进仓库 wraps/tex/<id>_v<n>.png",
    "3. 在 wraps/catalog<N+1>.json 写一条条目，version 递增、versionTs 填当前时间戳",
    "4. 同时把同一份内容同步到 wraps/catalog.json（旧路径兜底）",
    "5. push 到 GitHub → 用户在 App 内点刷新，1 秒内生效"
  ],
  "贴图生成脚本": "源码/gen_wraps.py（纯色金属漆生成器：基色 + 沿车身长度的平滑反射带 + 腰线高光 + 上下柔和收边，1024×512）",
  "贴图UV约定": {
    "投影方式": "包围盒投影（box projection）到车漆网格",
    "x轴": "车身长度方向",
    "y轴": "车身竖直方向（上下对称）",
    "注意": "只做各向同性/纵向柔和的渐变与反射带，不要做会因方向出错的花纹；纯色漆不要叠低频噪声（在车身大面积投影下会变成明显云斑）"
  },
  "双端共用_iOS与Android": {
    "_说明": "车皮只有一份数据源：仓库 wraps/。iOS 与 Android 拉同一清单、同一批贴图，一次上架两端同时更新，各自不用发版。",
    "一致性必须对齐的7点": [
      "清单来源：同一仓库/分支/编号路径",
      "版本比较键：versionTs（定长20位时间戳）优先，否则 %020d 的 version",
      "更新判定：清单内容与上次不同即更新（不只看版本号）",
      "贴图命名：内容寻址 <id>_v<n>.png（改色=换文件名+递增version）",
      "缓存文件名：<id>_<version>.png",
      "选中态：清单未达→保留原id；已达但不在清单→回退factory",
      "预下载：拉清单后后台预下载全部在线车皮"
    ],
    "可选字段_platforms": {
      "用途": "端侧过滤（如某款只在安卓上架）",
      "写法": "条目内加 \"platforms\": [\"android\"]（可选值 ios / android）；不写=两端通用",
      "兼容性": "两端解析时忽略未知字段，旧版客户端不会因此出错"
    },
    "建议": "两端都显示 versionTs 便于核对缓存是否刷新（iOS 当前未显示，属可选增强）"
  }
}
```


---

# 附录 B · 可直接拷贝的资源清单

# 资源可直接拷贝说明

> 设计原则：**只放"自成一体、改动频率低"的文件**；与 iOS 仓库重复的大文件（three.js 引擎、全部车皮贴图）不重复拷贝，改动时以仓库为准，避免两处分叉。

## 一、车牌绘制资源（自成一体，可直接搬进安卓项目）

| 文件 | 说明 | 安卓用法 |
|---|---|---|
| `Cloud3D/plateart.js` | **牌面绘制引擎**，纯 Canvas 2D、无平台依赖，约 14KB | 放进 `assets/`，WebView 里 `<script src="plateart.js">`；或参照它用 Android Canvas 重写 |
| `Cloud3D/fonts/ga36_han.ttf` | GA36 汉字子集（31 个省份简称，7.9KB） | `assets/fonts/ga36_han.ttf`，`Typeface.createFromAsset("fonts/ga36_han.ttf")` |
| `Cloud3D/fonts/ga36_lat.ttf` | GA36 字母数字子集（4.5KB） | 同上 |
| `Cloud3D/plate.css` | 车牌预览页样式 | 预览页需要 |
| `Cloud3D/plate-preview.html` | 独立车牌预览页（不依赖 three.js），可直接在浏览器打开验证绘制效果 | 调试用；App 内嵌 WebView 预览时可直接改这份 |

车牌绘制只依赖上面 4 类文件，**不依赖 three.js**，安卓端可以独立实现。

## 二、3D 引擎与车皮贴图（不在本包内，按路径取）

| 需要的东西 | iOS 仓库路径 | 说明 |
|---|---|---|
| three.js 车模引擎 + 车牌贴牌几何 | `CarRemote/Resources/Cloud3D/bundle.min.js` | 含 `PLATE_FIT`、`buildPlates()`、`setPlate()`、`setPlateTune()`、`plateGlossTone()`、`setWrap()`、`computeWrapUV()` |
| 车模页面骨架（内联 `@font-face` 与 `window.__V__`） | `CarRemote/Resources/Cloud3D/index.html` | 改车牌/车漆参数后要递增 `window.__V__` 以绕 CDN 缓存 |
| 在线车皮清单（现行 v7 / 15 款） | `wraps/catalog.json` … `wraps/catalog12.json` | 路径轮换：上架时写下一个编号 |
| 车皮贴图 | `wraps/tex/<id>_v<n>.png` | 15 张，1024×512 车身展开图，内容寻址命名 |

安卓端若沿用 WebView + three.js：把 `bundle.min.js` 与 `index.html` 一起搬进 `assets/`，并实现 `textures/wraps/<id>.png` 的请求拦截（返回本地缓存或 CDN 直链）。
安卓端若用原生引擎：按 `02_车牌系统规格.md` 第 4 节复刻贴牌几何，按 `参数/车牌贴牌标定表.json` 查标定值。

## 三、在线车皮清单样例

`在线车皮/catalog*.json` 是清单格式样例（内容与仓库一致）。**实际使用请取仓库 `wraps/` 下的现行文件**，本包内副本仅供离线查阅协议格式。

## 四、源码（iOS 实现，仅供逻辑参照，非可直接编译代码）

| 文件 | 对应安卓侧 |
|---|---|
| `../源码/CarPlateConfig.swift` | 车牌数据模型 / 规范化 / 持久化 / JS 契约 |
| `../源码/CarPlateView.swift` | 车牌编辑页（省份选择、34 键键盘、前后牌 5 项微调） |
| `../源码/CarWrapCatalogService.swift` | 在线车皮完整实现（多节点多路径、版本比较、缓存、预下载） |
| `../源码/CarWrapStyle.swift` | 车皮数据模型（id/name/subtitle/remotePath/version/isOnline） |
| `../源码/gen_wraps.py` | 车皮贴图生成脚本（纯色金属漆） |
| （不拷贝） | iOS 侧全部变更记录在仓库根 `PROGRESS.md`，查历史决策用 |
