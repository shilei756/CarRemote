# CarRemote 网页移植规格（v1.28.7）

同样三块功能：**车况页布局与尺寸**、**车牌系统**、**在线车皮**。网页端比 App 端省事 —— three.js 车模引擎、牌面绘制引擎、GA36 字体、HDR 环境图**全是网页资产，直接搬**。

## 包内目录

| 路径 | 内容 |
|---|---|
| `README_网页移植总览.md` | 本文件：移植要点、顺序、坑 |
| `01_车况页布局与尺寸（网页CSS版）.md` | CSS 变量主题、flex/grid 布局数值、全幅 3D 舞台实现 |
| `02_车牌系统（网页版）.md` | 牌面绘制、贴牌几何、编辑页 UI |
| `03_在线车皮（网页版）.md` | 清单拉取、缓存、Service Worker、路径轮换 |
| `参数/网页版参数.json` | 机器可读参数表（主题变量 / 布局 / 车牌 / 车皮） |
| `原型/index.html` | **可运行的最小原型**：车况页布局 + 车牌实时预览 + 在线车皮列表（真连 CDN 清单） |
| `资源可直接拷贝/` | `bundle.min.js`、`index.html`、`plateart.js`、`plate.css`、GA36 字体、HDR 立方体贴图 |

## 移植要点（三块）

### 一、车况页布局
- 结构：`ScrollView > VStack(spacing 12)` 在网页端对应 **`main > .page { display:flex; flex-direction:column; gap:12px }`**。
- **全幅 3D 舞台**：网页端更简单 —— 3D canvas 直接 `position:fixed; inset:0`（或绝对定位到顶部容器），`z-index` 压在内容之下；顶部行与状态徽章浮在上面。容器高度 = 顶部行 + 状态徽章 + 车况卡片上沿。
- 相机补偿逻辑不变：`radius *= clamp(canvas.clientHeight / 358, 0.5, 2.0)`。
- 主题用 CSS 变量，深浅两套（`:root` / `html.dark`），值见参数表。
- 移动端安全区：`padding-top: env(safe-area-inset-top)`、`padding-bottom: env(safe-area-inset-bottom)`。

### 二、车牌系统
- **`plateart.js` 直接 `<script>` 引入即可**，纯 Canvas 2D、无平台依赖；GA36 字体放 `fonts/` 并在 CSS 里声明 `@font-face`（index.html 里已有现成写法）。
- 3D 车牌（贴到保险杠）：`bundle.min.js` 里已有 `buildPlates()` / `setPlate()` / `setPlateTune()`，网页端**不需要重写**，只要把车模与贴图放到能访问的路径。
- 车牌编辑页：原生 JS 实现（省份选择 + 34 键键盘 + 前后牌 5 项微调），参数见规格。

### 三、在线车皮（iOS / Android / Web 三端共用）
- 车皮唯一数据源 = GitHub 仓库 `wraps/`，三端拉同一份清单与贴图 → **一次上架，三端同时更新**。
- 网页端实现要点：并发拉「13 个候选路径 × 5 个镜像源」取最大版本 → IndexedDB/CacheStorage 缓存贴图 → `fetch` 拦截或直接改 URL 用本地缓存。
- 注意：网页端 `file://` 打开会被 CORS 拦住，必须用 http(s) 访问。

## 建议实施顺序
1. 车况页 CSS 布局（照 `01_` 的数值抄，先出静态版）
2. 引入 three.js 车模（`bundle.min.js` + GLB）→ 全幅舞台 + 相机补偿
3. 车牌：引入 `plateart.js` → 编辑页 → `Car3D.setPlate` 注入
4. 在线车皮：清单拉取 + 缓存 + 选择页

## 坑位提醒
- **CDN 缓存**：jsDelivr 对 `@main` 分支缓存最长 12 小时，同路径改内容不生效 —— 必须用「编号路径轮换」（`catalog.json` → `catalog2.json` → …）。
- **贴图内容寻址**：`wraps/tex/<id>_v<n>.png`，改色 = 换文件名，别原地覆盖。
- **坐标基准**：车模 `model.position.y = 0`（参照 App 是 -0.6），`PLATE_FIT` 标定表已按 +0.6 修正，别再叠加偏移。
- **纯色漆不要叠低频噪声**：车身大面积 box-project 投影后会变成明显云斑。
- **CORS**：用 jsDelivr / raw 拉贴图时 `crossOrigin="anonymous"`，否则 WebGL 纹理会因跨域污染失败。
