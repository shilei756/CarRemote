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
