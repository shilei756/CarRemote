# CarRemote 网页移植规格（单文件完整版 · v1.28.7）

> 车况页布局与尺寸、车牌系统、在线车皮三块功能的网页端移植方法与全部参数。
> 车皮为 **iOS / Android / Web 三端共用**同一份数据源，一次上架三端同时更新。

---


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


# 车况页布局与尺寸（网页 CSS 版）

> 数值为 iOS 现行实现（1.28.7）逐条对应，网页端用 CSS 复刻。
> 机器可读版见 `参数/网页版参数.json`。

## 1. 主题变量（CSS）

```css
:root{
  --bg0:#edf0f4; --card:#ffffff; --card2:#f1f4f8; --border:#e4e9f0;
  --track:#e8edf3; --txt:#1e293b; --muted:#64748b; --faint:#94a3b8;
  --blue:#3b82f6; --green:#22c55e; --amber:#f59e0b; --red:#ef4444;
}
html.dark{
  --bg0:#101318; --card:#181c23; --card2:#20252e; --border:#2a3038;
  --track:#2a3038; --txt:#e7eaef; --muted:#9aa3b2; --faint:#64748b;
}
```

深浅切换：`html` 上加/去 `dark` class（与原网页版 `html.dark` 规则块一致）。

## 2. 页面骨架

```html
<main class="page">
  <section class="stage-wrap">      <!-- 顶部行 + 状态徽章；3D canvas 在其下方 -->
    <header class="top-row">…</header>
    <div class="state-tags">…</div>
  </section>
  <section class="info-card">…</section>
  <section class="quick-card">…</section>
</main>
```

```css
.page{display:flex;flex-direction:column;gap:12px;padding:0 16px 32px;}
.stage-wrap{display:flex;flex-direction:column;gap:12px;padding-top:2px;}
@media (min-width:720px){ .page{padding:0 max(16px,calc((100vw - 720px)/2)) 32px;} }
```

> 底部 32px 是 iOS 的 `Spacer(minLength: 32)`；网页端直接 `padding-bottom:32px`。

## 3. 全幅 3D 舞台（重点）

| 项 | 值 |
|---|---|
| canvas 宽度 | 100%（iOS 用屏宽抵消 16 内边距，网页端用 `width:100vw; margin-left:calc(50% - 50vw)` 或直接 fixed） |
| 基准高度 `baseH` | **358** |
| 占位高度 | **366**（iOS 是透明占位；网页端若 canvas 绝对定位则不需要占位，但要给状态徽章留位） |
| 相机补偿 | `radius *= clamp(canvas.clientHeight / 358, 0.5, 2.0)` |
| JS 参数 | `?baseH=358` |

推荐做法（canvas 铺满视口，内容浮在上面）：

```css
#stage{position:fixed;inset:0;z-index:0;}
#stage canvas{width:100%;height:100%;display:block;touch-action:none;}
.page{position:relative;z-index:1;}
```

- 触摸：`touch-action:none` 交给 OrbitControls；页面滚动容器用 `overscroll-behavior:contain` 防止误触。
- 若要「框放大、车模大小不变」，把 `baseH` 传进页面 URL，`computeFit` 里按 `canvas.clientHeight / baseH` 补偿相机距离。
- 移动端 DPR：`renderer.setPixelRatio(Math.min(devicePixelRatio, 2))`（低端机限 1.5）。

## 4. 顶部行

**车名胶囊**
```css
.name-pill{display:inline-flex;align-items:center;gap:6px;padding:7px 12px;
  background:var(--card2);border:1px solid var(--border);border-radius:10px;
  font:700 16px/1.2 system-ui,-apple-system,"PingFang SC",sans-serif;color:var(--txt);}
```
- 编辑图标 10px、`--faint`；文字 `white-space:nowrap`。
- 问候语另起一行：`font:500 12px/1.4 ...; color:var(--muted)`，与胶囊间距 4px。

**刷新钮**
```css
.icon-round{width:34px;height:34px;border-radius:50%;border:1px solid var(--border);
  background:transparent;display:grid;place-items:center;color:var(--txt);}
.icon-round svg{width:14px;height:14px;font-weight:700;}
```
- 刷新中换成 14px 的 spinner。

## 5. 状态徽章

```css
.state-tags{display:flex;gap:6px;margin-top:10px;flex-wrap:wrap;}
.tag{display:inline-flex;align-items:center;gap:5px;padding:6px 10px;border-radius:999px;
  font:600 11px/1.2 system-ui,sans-serif;}
.tag .dot{width:6px;height:6px;border-radius:50%;background:currentColor;}
.tag.ok{color:var(--green);background:rgba(34,197,94,.09);border:1px solid rgba(34,197,94,.28);}
.tag.warn{color:var(--amber);background:rgba(245,158,11,.09);border:1px solid rgba(245,158,11,.28);}
.tag.err{color:var(--red);background:rgba(239,68,68,.09);border:1px solid rgba(239,68,68,.28);}
```
全部正常显示一个绿色「车辆正常」；有异常时并排显示所有异常项。

## 6. 车况卡片

```css
.info-card{background:var(--card);border:1px solid var(--border);border-radius:14px;padding:14px;
  display:flex;gap:12px;align-items:flex-start;}
.info-card .col{display:flex;flex-direction:column;gap:7px;flex:1;min-width:0;}
.row{display:flex;align-items:baseline;gap:4px;}
.row .fuel-icon{font-size:12px;color:var(--amber);}
.row .value{font:700 16px/1 ui-monospace,SFMono-Regular,Menlo,monospace;color:var(--txt);}
.row .unit{font:400 11px/1 ...;color:var(--faint);}
.row .range{margin-left:auto;font:700 14px/1 ...;color:var(--txt);}
```

胎压小签（网页版原类名 `.tpv`）：
```css
.tpv{display:inline-block;min-width:27px;padding:2px 3px;border-radius:7px;
  font:700 10.5px/1.2 ui-monospace,...;text-align:center;
  background:var(--card);border:1px solid var(--border);color:var(--txt);
  box-shadow:0 1px 4px rgba(15,23,42,.1);}
.tpv.low{background:rgba(239,68,68,.06);border-color:rgba(239,68,68,.45);color:var(--red);}
```

## 7. 其他卡片
快捷控制 / 更多控制 / 位置入口 / 更多工具四张卡沿用同一套 `.card` 样式（`--card` 背景 + `--border` 描边 + 14px 圆角），间距由 `.page` 的 `gap:12px` 控制。

## 8. 响应式建议
- 移动端：单列，卡片左右 16px。
- ≥720px：内容居中，最大宽度 720px；3D 舞台仍铺满视口（内容浮在上面）。
- 底部导航/Tab：网页端可用 `position:fixed; bottom:0` + `padding-bottom: calc(56px + env(safe-area-inset-bottom))`。


# 车牌系统（网页版）

> 与 App 端同源。网页端**几乎不用重写**：`plateart.js`（牌面绘制）+ `bundle.min.js`（3D 贴牌几何）都是网页脚本。

## 1. 引入方式

```html
<!-- 字体（index.html 里已有现成写法，直接抄） -->
<style>
@font-face{font-family:"GA36Han";src:url("fonts/ga36_han.ttf") format("truetype");font-weight:400 900;font-display:block}
@font-face{font-family:"GA36Lat";src:url("fonts/ga36_lat.ttf") format("truetype");font-weight:400 900;font-display:block}
</style>
<script src="plateart.js"></script>
```

目录结构（照 App 的 `Resources/Cloud3D/`）：
```
Cloud3D/
├─ index.html        # 车模页面骨架（含 @font-face、window.__V__ 资源版本）
├─ bundle.min.js    # three.js 引擎 + 车牌贴牌几何 + 车漆贴图
├─ plateart.js      # 牌面绘制引擎
├─ plate.css
├─ fonts/ga36_han.ttf, ga36_lat.ttf
└─ textures/cube/{px,nx,py,ny,pz,nz}.png   # HDR 环境图
```

GLB 车模放哪儿都行，`bundle.min.js` 按 `?model=<code>.glb` 取（iOS 是 `carlocal://` scheme，网页端直接换成本地路径或 CDN URL）。

## 2. 牌面绘制

```js
const cv = document.createElement('canvas');
cv.width = 3072; cv.height = 979;        // 3D 贴图用 3072×979
window.PlateArt.draw(cv, { type:'blue', prov:'京', num:'A12345' });
const tex = new THREE.CanvasTexture(cv);
```

| 项 | 值 |
|---|---|
| 设计画布 | 1024×326（内部按 1024 宽作图后整体缩放，保证预览与贴图笔触一致） |
| 3D 贴图画布 | **3072×979**（车牌在屏上很小，靠像素密度扛清晰度） |
| 编辑页预览画布 | 2048×652 |

**预览页 DPR 处理**：CSS 尺寸固定（如 `width:100%`），画布像素按 `cssWidth * devicePixelRatio` 设置，再 `ctx.scale(dpr,dpr)` 后调用 `PlateArt.draw`（内部会自己按 `canvas.width/1024` 缩放，不会失真）。

**字体就绪后要重绘**：否则首帧用回退字形。

```js
await Promise.all([document.fonts.load('700 100px "GA36Lat"'),
                    document.fonts.load('700 100px "GA36Han"')]);
window.PlateArt.draw(cv, cfg);
```

## 3. 绘制参数（与 App 完全一致，详见 `参数/网页版参数.json`）

- 字位：`SLOT 104.7` / `GAP 27.9` / `EXTRA 51.3`，`k = min(1,(W-80)/total)`
- 字高归一：汉字墨迹高 220、字母 203（200px 探针反推字号）
- 横向压缩 cap：汉字 114/108、字母 101；描边补浓度：汉字 .011/.030/.044，字母 .013/.027
- 蓝牌渐变：`#0a4396 → #083a8c → #06317e → #052768 → #031b4b`；字 `#ffffff`
- 绿牌渐变：`#e8fce2 → #b0f090 → #63cf66 → #33a449 → #1e7c37`；字 `#08230f`
- 夜间：冷白 overlay `rgba(96,168,214,.18)` + 顶部冷光 `.11`

## 4. 3D 贴牌（无需重写）

`bundle.min.js` 已实现：
- `buildPlates()`：2cm 深度网格采样 → 找保险杠牌照座平面 → 三层网格（背板 / 牌面 / 反光层）
- `setPlate({on,type,prov,num})`、`setPlateTune({F:{dx,dy,dz,sc,tilt},R:{...}})`
- 逐车型标定表 `PLATE_FIT`（13 款，前后牌 y/w/h，单位米）

网页端调用：

```js
window.Car3D.setPlate({ on:true, type:'blue', prov:'京', num:'A12345' });
window.Car3D.setPlateTune({ F:{dx:0,dy:0,dz:0,sc:1,tilt:0}, R:{dx:0,dy:0,dz:0,sc:1,tilt:0} });
```

页面未就绪时先存 `window.__pendingPlate` / `__pendingPlateTune`，在 `window.onCar3DReady` 里补发：

```js
window.onCar3DReady = function(){
  if(window.Car3D){
    if(window.__pendingPlate)   window.Car3D.setPlate(window.__pendingPlate);
    if(window.__pendingPlateTune) window.Car3D.setPlateTune(window.__pendingPlateTune);
  }
};
```

> ⚠️ 贴牌几何依赖 GLB 顶点坐标：车模 `model.position.y = 0`（参照 App 是 -0.6），`PLATE_FIT` 已按 +0.6 修正，**不要再叠加偏移**。

## 4.1 网页端要改的两处（App 端用 scheme 拦截，网页端改成 CDN 映射）

App 端把车模/贴图放在包内、用 `carlocal://` 拦截；网页端把这些大文件放 CDN，**只需改两处**。

### ① `bundle.min.js` 的 `resURL()` —— 唯一一处代码改动

在 `function resURL(path) {` 之后立刻插入：

```js
function resURL(path) {
    // === 网页端适配：让 3D 车模 / HDR 环境图 / 在线车皮贴图走 CDN ===
    try {
      var CDN = window.__CDN_BASE__ || '';
      if (CDN) {
        if (path.indexOf('3D/') === 0)
          return CDN + 'CarRemote/Resources/3DModel/Gallery/' + path.slice(3);
        if (path.indexOf('textures/cube/') === 0)
          return CDN + 'CarRemote/Resources/Cloud3D/textures/cube/' + path.slice(14);
        if (path.indexOf('textures/wraps/') === 0) {
          var wid = path.slice('textures/wraps/'.length).replace(/\.png$/, '');
          if (window.__WRAP_URL__) { var wu = window.__WRAP_URL__(wid); if (wu) return wu; }
        }
      }
    } catch (e) {}
    /* ↓↓↓ 原有代码保持不变 ↓↓↓ */
    var sc = window.__SC__ || '';
    ...
```

页面里注入：
```js
window.__CDN_BASE__ = 'https://cdn.jsdelivr.net/gh/shilei756/CarRemote@main/';
window.__WRAP_URL__ = id => {                    // 在线车皮贴图
  const w = WRAPS.get(id);                       // WRAPS 来自在线清单
  return w ? window.__CDN_BASE__ + w.path : null;
};
```

### ② `index.html` 的 GLB 预取地址

```js
var glbURL = '3D/' + key + '.glb' + window.__SC__;   // 原来
// 改成 CDN：
var glbURL = window.__CDN_BASE__ + 'CarRemote/Resources/3DModel/Gallery/' + key + '.glb';
```
（预取 URL 必须与 `resURL()` 映射后的完全一致，否则并行预取失效、GLB 会被重复下载。）

### 车型代码映射（`MODELS` 表，网页端照抄）

| URL 参数 | 模型代码 | URL 参数 | 模型代码 |
|---|---|---|---|
| C211 | c211 | S202 | s202 |
| C236 | c236 | S203 | s203 |
| C281 | c281 | S203_P | s203phev |
| C281_P | c281phev | S311 | s311 |
| C589 | c589 | S311_P | s311phev |
| C589_P | c589phev | S311MCA | s311mca |
| CD569 | cd569 | S311MCA1PHEV | s311mca1phev |

页面 URL 用 `?model=C211`（**大写代码**），脚本内部再转小写文件名。

### CDN 资源路径速查

| 资源 | CDN 路径 |
|---|---|
| 车模 GLB | `<CDN>/CarRemote/Resources/3DModel/Gallery/<code>.glb` |
| HDR 环境图 | `<CDN>/CarRemote/Resources/Cloud3D/textures/cube/{px,nx,py,ny,pz,nz}.png` |
| 牌面引擎 | `<CDN>/CarRemote/Resources/Cloud3D/plateart.js` |
| GA36 字体 | `<CDN>/CarRemote/Resources/Cloud3D/fonts/ga36_han.ttf` / `ga36_lat.ttf` |
| three.js 车模引擎 | `<CDN>/CarRemote/Resources/Cloud3D/bundle.min.js` |
| 在线车皮贴图 | `<CDN>/wraps/tex/<id>_v<n>.png` |

> `<CDN>` = `https://cdn.jsdelivr.net/gh/shilei756/CarRemote@main/`
> 改动了上面这些资源时，jsDelivr 对 `@main` 分支缓存最长 12 小时 → 用 **commit hash** 引用（`@<sha>`）可立即生效，或用 purge 接口。

## 5. 车牌编辑页（网页版 UI 要自己写）

**数据模型**
| 字段 | 默认 | 规则 |
|---|---|---|
| `on` | true | `on = on && type !== 'none'` |
| `type` | 'blue' | none / blue / green |
| `prov` | '京' | 31 省份简称之一，非法回退「京」 |
| `num` | 'A12345' | 蓝牌 ≤6 位，绿牌 ≤7 位 |

- 省份（31）：京 津 冀 晋 蒙 辽 吉 黑 沪 苏 浙 皖 闽 赣 鲁 豫 鄂 湘 粤 桂 琼 渝 川 贵 云 藏 陕 甘 青 宁 新
- 字母（24）：A–Z 去掉 **I、O**
- 键盘：数字 1–9、0 + 24 字母 = 34 键（7 列布局）
- 规范化：大写 → 只留字母数字 → 剔除 I/O → 截断到上限
- 展示：`京·A12345`

**持久化**：建议 `localStorage`
```
carremote.plate      → {"on":true,"type":"blue","prov":"京","num":"A12345"}
carremote.plate.tune2.<modelCode>  → {"F":{...},"R":{...}}   // modelCode 小写去 .glb
```
（与 iOS 的 UserDefaults key 完全一致，网页端与 App 端可共用同一份存储命名，便于将来互通）

**微调 UI（前后牌各 5 项）**

| 项 | 字段 | 范围 | 步长 |
|---|---|---|---|
| 左右 | dx | -0.12 ~ 0.12 | 0.002 |
| 上下 | dy | -0.12 ~ 0.12 | 0.002 |
| 进退 | dz | -0.06 ~ 0.06 | 0.001 |
| 大小 | sc | 0.6 ~ 1.6 | 0.02 |
| 倾角 | tilt | -25 ~ 25 | 1（度） |

`<input type="range">` 的 `step` 直接填上表数值即可。

## 6. 贴牌标定表

13 款车型的 `PLATE_FIT` 见 `参数/网页版参数.json` 的 `车牌贴牌标定表` 段（含 `c211.glb` 等文件名 → 前后牌 y/w/h）。缺省值 `{ y: minY + 车高*0.34, w:0.440, h:0.140 }`。


# 在线车皮（网页版）

> **iOS / Android / Web 三端共用同一份数据源**（GitHub 仓库 `wraps/`）：一次上架，三端同时更新，各自不用发版。

## 1. 清单格式

```json
{
  "version": 7,
  "versionTs": "20261226150000",
  "wraps": [
    { "id": "online_indian_gray",
      "name": "石墨金属灰",
      "subtitle": "冷调石墨深灰，纯色漆面不发白",
      "path": "wraps/tex/online_indian_gray_v3.png",
      "version": "3" }
  ]
}
```

| 字段 | 约束 |
|---|---|
| `version` | 整数，每次上架递增 |
| `versionTs` | 定长时间戳字符串，跨节点比较用 |
| `id` | 字母/数字/下划线/短横，≤60，不与「原厂」冲突 |
| `path` | 仓库相对路径，`.png` 结尾，不含 `..` |
| `version`（条目级） | 贴图版本，改色时递增，用于缓存失效 |

**版本比较键**：`sortKey = versionTs || String(version).padStart(20,'0')`（定长 20 位，字典序 = 数值序）。

## 2. 路径轮换（解决 CDN 缓存的关键）

jsDelivr 对 `@main` 分支缓存 TTL 最长 **12 小时**，同路径改内容不生效。每次上架写**下一个编号的新路径**，该路径必然未缓存 → 扫到即最新。

```js
const CATALOG_PATHS = ['wraps/catalog.json',
  ...Array.from({length:11},(_,i)=>`wraps/catalog${i+2}.json`)];   // catalog2 … catalog12
```

贴图同理**内容寻址**：`wraps/tex/<id>_v<n>.png`，改色 = 换文件名 + 递增 version，永不命中旧缓存。

## 3. 镜像源（并发拉取取最大版本）

```js
const MIRRORS = [
  `https://cdn.jsdelivr.net/gh/${owner}/${repo}@${branch}/`,
  `https://gcore.jsdelivr.net/gh/${owner}/${repo}@${branch}/`,
  `https://jsdelivr.b-cdn.net/gh/${owner}/${repo}@${branch}/`,
  `https://testingcf.jsdelivr.net/gh/${owner}/${repo}@${branch}/`,
  `https://raw.githubusercontent.com/${owner}/${repo}/${branch}/`
];
```

各节点缓存相互独立，实测同一时刻会出现「主节点旧、其余新」的情况 → **必须多节点并发取最大版本**。
不存在的路径会立刻 404，不会拖慢整体；建议 `Promise.allSettled` 一次并发 13×5 个请求。

## 4. 缓存（网页端）

| 方案 | 说明 |
|---|---|
| **CacheStorage（推荐）** | `caches.open('carremote-wraps')` → `cache.match(new Request(url))`；Service Worker 里还能顺带做离线 |
| IndexedDB | 存 `{id, version, blob}`，体积大时更省 |
| localStorage | base64 存 PNG 不推荐（体积与配额） |

**缓存 key**：`<id>_<version>.png`（与 iOS/Android 一致，便于将来互通）。
命中规则：先精确匹配 `id_version`；找不到按 `id_` 前缀取最新。

**跨域与 CORS**：jsDelivr / raw 都带 `Access-Control-Allow-Origin: *`，可直接 `fetch`；但如果把贴图喂给 WebGL 纹理，记得 `texture.crossOrigin = 'anonymous'`，否则纹理会因跨域污染而失败。

## 5. 3D 车模使用在线车皮

`bundle.min.js` 按 `textures/wraps/<id>.png` 请求贴图（不区分在线/内置）。网页端两种做法：

**A. 直接用 CDN URL**（最简单）
```js
// 让 three.js 的 TextureLoader 走 CDN：把 base 指向 CDN 目录
window.Car3D.setWrap('online_indian_gray');
// 需在页面里把 'textures/wraps/' 的前缀改为 CDN 前缀，或用 LoadingManager.setURLModifier
THREE.DefaultLoadingManager.setURLModifier(url => {
  if(url.startsWith('textures/wraps/')) return CDN_BASE + url;
  return url;
});
```

**B. 用本地缓存**（离线可用、快）
```js
async function wrapURL(id, version){
  const local = await cache.match(`/wraps/${id}_${version}.png`);
  if(local) return URL.createObjectURL(await local.blob());
  const blob = await (await fetch(CDN + `wraps/tex/${id}_v${version}.png`)).blob();
  await cache.put(`/wraps/${id}_${version}.png`, new Response(blob));
  return URL.createObjectURL(blob);
}
```
把 `wrapURL()` 的结果交给 `setWrap`（需在 `bundle.min.js` 里给 `setWrap` 增加接受 URL 的分支，或用 URLModifier 拦截）。

## 6. 选中态规则（与两端一致）

| 情况 | 处理 |
|---|---|
| id 在清单中 | 直接用 |
| 清单已拉到但 id 不在清单 | 车皮被下架 → 回退「原厂」`factory` |
| 清单还没拉到（断网/首屏未完成） | 保留原 id，避免误打回原厂 |

需要 `catalogLoaded` 布尔标记区分后两种。存储：`localStorage['carremote.onlinewrap.catalog.key']` 存已应用的最大 `sortKey`。

## 7. 内置车皮
内置只剩「原厂」（`id=factory`，无贴图），其余全部在线下发。网页端同样只需内置这一条。

## 8. 选择页 UI

- 列表：`grid-template-columns: repeat(2, 1fr); gap:12px`（iOS 是两列 LazyVGrid）。
- 卡片：缩略图 92px 高 + 名称 13px semibold + 副标题 10px 两行；未下载时显示「点击下载」占位。
- 在线角标：右上角蓝色胶囊「在线」（9px bold，白字，蓝底 0.9 透明度）。
- 刷新按钮：右上角 `arrow.clockwise`，点击后并发拉清单，顶部提示「在线车皮已同步 · 共 N 款在线款可用」。

## 9. Service Worker 建议（可选）

```js
// 只缓存清单与贴图，车模与 three.js 走网络
self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if(url.pathname.includes('/wraps/')){
    e.respondWith(caches.match(e.request).then(r => r || fetch(e.request)));
  }
});
```
注意：SW 缓存也会造成"更新不生效"，所以车皮贴图请用**内容寻址文件名**——换了文件名即天然绕过。

## 10. 上架流程（一次，三端同步）

1. 贴图 → `wraps/tex/<id>_v<n>.png`
2. 写清单 → `wraps/catalog<N+1>.json`（新编号路径），同时同步 `wraps/catalog.json`
3. 递增 `version`、填 `versionTs`（`yyyyMMddHHmmss`）
4. push → **iOS / Android / Web 三端刷新即见**


---

# 附录 A · 机器可读参数表（JSON）

```json
{
  "_说明": "CarRemote 网页移植参数表（v1.28.7）：车况页布局 / 车牌系统 / 在线车皮。与 App 端同源，附网页端专属部分。",
  "车况页布局": {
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
        "内边距": {
          "水平": 12,
          "垂直": 7
        },
        "内部间距": 6,
        "背景色": "card2",
        "圆角": 10,
        "描边": {
          "宽度": 1,
          "颜色": "border"
        },
        "编辑图标": {
          "符号": "pencil",
          "字号": 10,
          "字重": "semibold",
          "颜色": "faint"
        },
        "文字最大行数": 1
      },
      "刷新按钮": {
        "外框": {
          "形状": "圆形",
          "直径": 34,
          "描边宽度": 1,
          "描边色": "border"
        },
        "图标": {
          "符号": "arrow.clockwise",
          "字号": 14,
          "字重": "bold",
          "颜色": "txt"
        },
        "加载态": "旋转进度指示器 scale 0.75, tint muted",
        "行为": "只重拉车况，不下发唤醒指令"
      },
      "问候语": {
        "字号": 12,
        "字重": "medium",
        "颜色": "muted",
        "文案": "早/上午/中午/下午/晚上好，尊贵的车主"
      }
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
        "文字": {
          "字号": 11,
          "字重": "semibold"
        },
        "内边距": {
          "水平": 10,
          "垂直": 6
        },
        "背景": "状态色 opacity 0.09",
        "描边": {
          "宽度": 1,
          "颜色": "状态色 opacity 0.28"
        },
        "形状": "胶囊"
      },
      "异常文案": [
        "车门未锁",
        "车窗未关",
        "天窗未关",
        "已启动"
      ]
    },
    "车况卡片": {
      "组件": "SectionCard（圆角卡片，sakura=false）",
      "内布局": "HStack(alignment=top, spacing=12) + 左列 VStack(spacing=7)",
      "第一行_油量续航": {
        "对齐": "firstTextBaseline",
        "间距": 4,
        "油量图标": {
          "符号": "fuelpump.fill",
          "字号": 12,
          "颜色": "amber"
        },
        "油量数值": {
          "字号": 16,
          "字重": "bold",
          "数字字体": "等宽(monospacedDigit)",
          "颜色": "txt"
        },
        "单位L": {
          "字号": 11,
          "颜色": "faint"
        },
        "百分比": {
          "字号": 11,
          "数字字体": "等宽",
          "颜色": "muted"
        },
        "油箱容量": {
          "字号": 10,
          "数字字体": "等宽",
          "颜色": "faint",
          "文案": "/ {容量}L 油箱"
        },
        "续航": {
          "字号": 14,
          "字重": "bold",
          "数字字体": "等宽",
          "颜色": "txt"
        },
        "续航单位": {
          "字号": 10,
          "颜色": "faint",
          "文案": "km 续航"
        }
      },
      "胎压标签": {
        "字号": 10.5,
        "字重": "bold",
        "数字字体": "等宽",
        "最小宽度": 27,
        "内边距": {
          "水平": 3,
          "垂直": 2
        },
        "背景": "低于阈值 red opacity 0.06，否则 card",
        "圆角": 7,
        "描边": {
          "宽度": 1,
          "颜色": "低于阈值 red opacity 0.45，否则 border"
        },
        "阴影": {
          "颜色": "rgba(15,23,42,0.1)",
          "半径": 4,
          "x": 0,
          "y": 1
        },
        "低胎压文字色": "red，否则 txt"
      }
    },
    "主题色表": {
      "_说明": "浅色 / 深色两套（WebTheme.swift，取自网页版 :root CSS 变量）",
      "bg0": [
        "#edf0f4",
        "#101318"
      ],
      "card": [
        "#ffffff",
        "#181c23"
      ],
      "card2": [
        "#f1f4f8",
        "#20252e"
      ],
      "border": [
        "#e4e9f0",
        "#2a3038"
      ],
      "track": [
        "#e8edf3",
        "#2a3038"
      ],
      "txt": [
        "#1e293b",
        "#e7eaef"
      ],
      "muted": [
        "#64748b",
        "#9aa3b2"
      ],
      "faint": [
        "#94a3b8",
        "#64748b"
      ],
      "blue": "#3b82f6",
      "green": "#22c55e",
      "amber": "#f59e0b",
      "red": "#ef4444"
    }
  },
  "车牌系统": {
    "数据模型": {
      "字段": {
        "on": "bool，默认 true",
        "type": "none | blue | green，默认 blue",
        "prov": "省份简称，默认「京」",
        "num": "号码，默认「A12345」"
      },
      "maxLength": {
        "blue": 6,
        "green": 7
      },
      "provinces": [
        "京",
        "津",
        "冀",
        "晋",
        "蒙",
        "辽",
        "吉",
        "黑",
        "沪",
        "苏",
        "浙",
        "皖",
        "闽",
        "赣",
        "鲁",
        "豫",
        "鄂",
        "湘",
        "粤",
        "桂",
        "琼",
        "渝",
        "川",
        "贵",
        "云",
        "藏",
        "陕",
        "甘",
        "青",
        "宁",
        "新"
      ],
      "letters": [
        "A",
        "B",
        "C",
        "D",
        "E",
        "F",
        "G",
        "H",
        "J",
        "K",
        "L",
        "M",
        "N",
        "P",
        "Q",
        "R",
        "S",
        "T",
        "U",
        "V",
        "W",
        "X",
        "Y",
        "Z"
      ],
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
      "通知": [
        "carremote.didChangePlate",
        "carremote.didChangePlateTune"
      ]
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
      "设计画布": {
        "宽": 1024,
        "高": 326
      },
      "3D贴图画布": {
        "宽": 3072,
        "高": 979,
        "说明": "车牌在屏上很小，靠像素密度扛清晰度"
      },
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
        "汉字": {
          "ratio>=0.36": 0.011,
          "ratio>=0.33": 0.03,
          "其他": 0.044
        },
        "字母": {
          "宽字(inkW>cap*0.45)": 0.013,
          "其他": 0.027
        },
        "字母修正": "除以 max(0.55, sx)"
      },
      "压印阴影": {
        "阴影色": {
          "蓝牌": "rgba(0,0,0,0.26)",
          "绿牌": "rgba(255,255,255,0.20)"
        },
        "blur": "0.9 * k * px",
        "offsetY": "1.0 * k * px"
      },
      "字色": {
        "蓝牌": "#ffffff",
        "绿牌": "#08230f"
      },
      "蓝牌底色渐变": {
        "0": "#0a4396",
        "0.12": "#083a8c",
        "0.42": "#06317e",
        "0.74": "#052768",
        "1": "#031b4b"
      },
      "绿牌底色渐变": {
        "0": "#e8fce2",
        "0.28": "#b0f090",
        "0.60": "#63cf66",
        "0.86": "#33a449",
        "1": "#1e7c37"
      },
      "牌面叠加_按顺序": [
        {
          "层": "中央提亮",
          "参数": "径向渐变，中心 rgba(70,140,255,0.05)，0.42 处 rgba(255,255,255,0.02)，边缘 rgba(0,0,0,0.20)"
        },
        {
          "层": "顶灯横向光带",
          "参数": "0→0.015, 0.20→0.055, 0.36→0.035, 0.62→0.015 的白色渐变"
        },
        {
          "层": "斜向镜面光",
          "参数": "旋转 -0.19rad，宽度 0.085W，峰值 0.085 白"
        },
        {
          "层": "反光膜细纹",
          "参数": "45° 斜线，间隔 13px，alpha 0.018"
        },
        {
          "层": "金属颗粒",
          "参数": "128×128 噪点图案 repeat，overlay 混合，alpha 14/255"
        },
        {
          "层": "整体明暗",
          "参数": "左上 rgba(255,255,255,0.03) → 右下 rgba(0,0,0,0.12)"
        },
        {
          "层": "内暗角",
          "参数": "径向，0.74 处 rgba(0,0,0,0.05)，1 处 rgba(0,0,0,0.17)"
        }
      ],
      "牌缘": {
        "白边": {
          "线宽": 5.5,
          "颜色": "蓝牌 rgba(248,251,255,0.72) / 绿牌 rgba(255,255,255,0.82)",
          "内缩": 13
        },
        "外框": {
          "线宽": 3,
          "颜色": "蓝牌 rgba(0,0,0,0.36) / 绿牌 rgba(0,40,10,0.22)",
          "内缩": 4.5
        }
      },
      "铆钉": {
        "数量": 4,
        "坐标": [
          "(44,42)",
          "(W-44,42)",
          "(44,H-42)",
          "(W-44,H-42)"
        ],
        "凹坑半径": 10.4,
        "钉头半径": 6.3
      },
      "夜间模式": {
        "冷白叠加": "overlay 混合 rgba(96,168,214,0.18)",
        "顶部冷光": "线性渐变 rgba(196,228,255,0.11) → 透明，覆盖上 55%"
      }
    },
    "字体": {
      "文件": [
        "ga36_han.ttf（7.9KB，31 个汉字）",
        "ga36_lat.ttf（4.5KB，36 个码点）"
      ],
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
        "过滤范围": {
          "|x|": 2.0,
          "|z|": 3.0,
          "y": [
            -2,
            3
          ]
        },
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
          "(-hw-0.035, 0)",
          "(hw+0.035, 0)",
          "(0, hh+0.030)",
          "(0, -hh-0.030)",
          "(-hw-0.02, hh+0.02)",
          "(hw+0.02, hh+0.02)",
          "(-hw-0.02, -hh-0.02)",
          "(hw+0.02, -hh-0.02)"
        ],
        "zPlane": "取环上有效点的前牌最大值 / 后牌最小值；再凸出 0.006 m（像装在牌架上）",
        "倾角slope": "(zTop - zBot) / (ph + 0.06)，|slope| > 0.22 时归零"
      },
      "三层结构": {
        "背板": {
          "几何": "BoxGeometry(pw+0.007, ph+0.005, 0.0045)",
          "材质": {
            "类型": "MeshStandardMaterial",
            "颜色": "0x9aa1ac",
            "roughness": 0.38,
            "metalness": 0.75
          },
          "位置z": -0.004
        },
        "牌面": {
          "几何": "PlaneGeometry(pw, ph)",
          "材质": {
            "类型": "MeshBasicMaterial",
            "颜色": "0xffffff",
            "toneMapped": false,
            "side": "DoubleSide",
            "polygonOffsetFactor": -4,
            "polygonOffsetUnits": -4
          },
          "位置z": 0.0005,
          "renderOrder": 6
        },
        "反光层": {
          "几何": "PlaneGeometry(pw, ph)",
          "材质": {
            "类型": "MeshStandardMaterial",
            "metalness": 0.5,
            "roughness": 0.13,
            "transparent": true,
            "blending": "AdditiveBlending",
            "depthWrite": false,
            "side": "DoubleSide",
            "envMapIntensity": 1.25
          },
          "位置z": 0.0011,
          "renderOrder": 7,
          "色调_白天": {
            "op": 0.08,
            "color": "0x164b8f"
          },
          "色调_夜间": {
            "op": 0.07,
            "color": "0x123a72"
          },
          "说明": "加法混合层不透明度必须压低，否则深蓝底会被冲淡、白字发虚"
        }
      },
      "尾门跟随": {
        "车型": [
          "s203.glb",
          "s203phev.glb",
          "cd569.glb",
          "s311.glb",
          "s311phev.glb",
          "s311mca.glb",
          "s311mca1phev.glb"
        ],
        "做法": "后牌 Group 挂到 LuggageDoor_P 节点，随上掀一起动"
      }
    },
    "微调UI": {
      "项": [
        {
          "名": "左右",
          "字段": "dx",
          "范围": [
            -0.12,
            0.12
          ],
          "步长": 0.002,
          "单位": "m"
        },
        {
          "名": "上下",
          "字段": "dy",
          "范围": [
            -0.12,
            0.12
          ],
          "步长": 0.002,
          "单位": "m"
        },
        {
          "名": "进退",
          "字段": "dz",
          "范围": [
            -0.06,
            0.06
          ],
          "步长": 0.001,
          "单位": "m"
        },
        {
          "名": "大小",
          "字段": "sc",
          "范围": [
            0.6,
            1.6
          ],
          "步长": 0.02,
          "单位": "倍"
        },
        {
          "名": "倾角",
          "字段": "tilt",
          "范围": [
            -25,
            25
          ],
          "步长": 1,
          "单位": "度"
        }
      ],
      "前后各自独立": true,
      "应用顺序": "位置偏移 → 倾角(绕 X 轴) → 缩放"
    },
    "贴牌标定表": {
      "c211.glb": {
        "F": {
          "y": 0.5,
          "w": 0.44,
          "h": 0.14
        },
        "R": {
          "y": 0.502,
          "w": 0.44,
          "h": 0.14
        }
      },
      "c281.glb": {
        "F": {
          "y": 0.477,
          "w": 0.452,
          "h": 0.16
        },
        "R": {
          "y": 0.527,
          "w": 0.44,
          "h": 0.14
        }
      },
      "c281phev.glb": {
        "F": {
          "y": 0.466,
          "w": 0.48,
          "h": 0.146
        },
        "R": {
          "y": 0.508,
          "w": 0.44,
          "h": 0.14
        }
      },
      "c589.glb": {
        "F": {
          "y": 0.488,
          "w": 0.45,
          "h": 0.14
        },
        "R": {
          "y": 0.485,
          "w": 0.44,
          "h": 0.14
        }
      },
      "c589phev.glb": {
        "F": {
          "y": 0.488,
          "w": 0.45,
          "h": 0.14
        },
        "R": {
          "y": 0.485,
          "w": 0.44,
          "h": 0.14
        }
      },
      "cd569.glb": {
        "F": {
          "y": 0.557,
          "w": 0.433,
          "h": 0.16
        },
        "R": {
          "y": 0.975,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s202.glb": {
        "F": {
          "y": 0.552,
          "w": 0.439,
          "h": 0.124
        },
        "R": {
          "y": 0.681,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s203.glb": {
        "F": {
          "y": 0.567,
          "w": 0.461,
          "h": 0.142
        },
        "R": {
          "y": 0.895,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s203phev.glb": {
        "F": {
          "y": 0.567,
          "w": 0.461,
          "h": 0.142
        },
        "R": {
          "y": 0.895,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s311.glb": {
        "F": {
          "y": 0.583,
          "w": 0.448,
          "h": 0.155
        },
        "R": {
          "y": 1.043,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s311phev.glb": {
        "F": {
          "y": 0.562,
          "w": 0.445,
          "h": 0.15
        },
        "R": {
          "y": 0.964,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s311mca.glb": {
        "F": {
          "y": 0.572,
          "w": 0.445,
          "h": 0.15
        },
        "R": {
          "y": 0.97,
          "w": 0.44,
          "h": 0.14
        }
      },
      "s311mca1phev.glb": {
        "F": {
          "y": 0.572,
          "w": 0.445,
          "h": 0.15
        },
        "R": {
          "y": 0.97,
          "w": 0.44,
          "h": 0.14
        }
      }
    },
    "后牌跟随尾门的车型": [
      "s203.glb",
      "s203phev.glb",
      "cd569.glb",
      "s311.glb",
      "s311phev.glb",
      "s311mca.glb",
      "s311mca1phev.glb"
    ]
  },
  "在线车皮": {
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
  },
  "网页端专属": {
    "CDN基准": "https://cdn.jsdelivr.net/gh/shilei756/CarRemote@main/",
    "资源路径": {
      "车模GLB": "<CDN>/CarRemote/Resources/3DModel/Gallery/<code>.glb",
      "HDR环境图": "<CDN>/CarRemote/Resources/Cloud3D/textures/cube/{px,nx,py,ny,pz,nz}.png",
      "牌面引擎": "<CDN>/CarRemote/Resources/Cloud3D/plateart.js",
      "GA36字体": "<CDN>/CarRemote/Resources/Cloud3D/fonts/ga36_han.ttf | ga36_lat.ttf",
      "three.js引擎": "<CDN>/CarRemote/Resources/Cloud3D/bundle.min.js",
      "在线车皮贴图": "<CDN>/wraps/tex/<id>_v<n>.png"
    },
    "车型代码映射": {
      "C211": "c211",
      "C236": "c236",
      "C281": "c281",
      "C281_P": "c281phev",
      "C589": "c589",
      "C589_P": "c589phev",
      "CD569": "cd569",
      "S202": "s202",
      "S203": "s203",
      "S203_P": "s203phev",
      "S311": "s311",
      "S311_P": "s311phev",
      "S311MCA": "s311mca",
      "S311MCA1PHEV": "s311mca1phev"
    },
    "必改的两处": {
      "bundle.min.js_resURL": "在 function resURL(path){ 之后插入 CDN 映射（见 02 文档 4.1 完整代码）",
      "index.html_预取GLB": "glbURL 改为 <CDN>/CarRemote/Resources/3DModel/Gallery/<key>.glb，必须与 resURL 映射结果一致"
    },
    "CSS类名对照_与网页版一致": {
      "顶部行": ".top-row",
      "车名胶囊": ".name-pill",
      "刷新钮": ".icon-round",
      "状态徽章": ".state-tags / .tag / .tag .dot",
      "车况卡": ".info-card",
      "胎压小签": ".tpv / .tpv.low",
      "舞台": "#stage / #cv"
    },
    "CSS变量": {
      ":root": {
        "--bg0": "#edf0f4",
        "--card": "#ffffff",
        "--card2": "#f1f4f8",
        "--border": "#e4e9f0",
        "--track": "#e8edf3",
        "--txt": "#1e293b",
        "--muted": "#64748b",
        "--faint": "#94a3b8",
        "--blue": "#3b82f6",
        "--green": "#22c55e",
        "--amber": "#f59e0b",
        "--red": "#ef4444"
      },
      "html.dark": {
        "--bg0": "#101318",
        "--card": "#181c23",
        "--card2": "#20252e",
        "--border": "#2a3038",
        "--track": "#2a3038",
        "--txt": "#e7eaef",
        "--muted": "#9aa3b2",
        "--faint": "#64748b"
      }
    },
    "布局数值_网页版": {
      "页面容器": "main.page{display:flex;flex-direction:column;gap:12px;padding:0 16px 32px}",
      "顶部容器": ".stage-wrap{gap:12px;padding-top:2px}",
      "3D舞台": "#stage{position:fixed;inset:0}；内容层 .page{position:relative;z-index:1}",
      "基准高度baseH": 358,
      "占位高度": 366,
      "相机补偿": "radius *= clamp(canvas.clientHeight/358, 0.5, 2.0)",
      "状态徽章间距": 6,
      "状态徽章上边距": 10,
      "车况卡内间距": 12,
      "左列行距": 7,
      "胎压签": {
        "minWidth": 27,
        "padding": "2px 3px",
        "radius": 7,
        "字号": 10.5
      },
      "车皮网格": "grid-template-columns:repeat(2,1fr);gap:12px",
      "缩略图高度": 92,
      "DPR建议": "renderer.setPixelRatio(Math.min(devicePixelRatio,2))，低端机 1.5"
    },
    "安全区": "padding-top:env(safe-area-inset-top);padding-bottom:env(safe-area-inset-bottom)",
    "CORS注意": "jsDelivr / raw 均返回 Access-Control-Allow-Origin:*；贴图喂给 WebGL 时需 crossOrigin='anonymous'，否则纹理跨域污染失败",
    "本地存储key": {
      "车牌配置": "carremote.plate",
      "车牌微调": "carremote.plate.tune2.<modelCode>",
      "车皮清单版本": "carremote.onlinewrap.catalog.key",
      "车皮缓存名": "carremote-wraps"
    }
  }
}
```

---

# 附录 B · 可直接拷贝的资源清单

# 资源可直接拷贝（网页端）

## 必须拷贝

| 文件 | 说明 | 放到你的网站 |
|---|---|---|
| `Cloud3D/plateart.js` | **牌面绘制引擎**（纯 Canvas 2D，14KB） | `assets/js/plateart.js`，页面里 `<script src>` 引入 |
| `Cloud3D/plate.css` | GA36 字体 `@font-face` 声明（字号 327B） | 与 `plateart.js` 同目录 |
| `Cloud3D/fonts/ga36_han.ttf` | GA36 汉字子集（31 省份简称，7.9KB） | `fonts/ga36_han.ttf` |
| `Cloud3D/fonts/ga36_lat.ttf` | GA36 字母数字子集（4.5KB） | `fonts/ga36_lat.ttf` |

> `plate.css` 里的字体路径是相对的（`url("fonts/ga36_han.ttf")`），改成本地目录结构即可；
> 若字体放 CDN，把 `src` 改成 CDN URL。

## 按需拷贝（也可直接走 CDN）

| 文件 | 说明 | CDN 地址 |
|---|---|---|
| `Cloud3D/bundle.min.js` | three.js 车模引擎 + **车牌贴牌几何** + 车漆贴图 + 快照逻辑（815KB） | `<CDN>/CarRemote/Resources/Cloud3D/bundle.min.js` |
| `Cloud3D/textures/cube/*.png` | HDR 环境图 6 面（24KB），车漆反射用 | `<CDN>/CarRemote/Resources/Cloud3D/textures/cube/*.png` |

`<CDN>` = `https://cdn.jsdelivr.net/gh/shilei756/CarRemote@main/`

**GLB 车模（14 款，各 1–6MB）不入包**，直接走 CDN：
`<CDN>/CarRemote/Resources/3DModel/Gallery/<code>.glb`（`<code>` 见 02 文档 4.1 的车型映射表）

## 网页端必改的两处

1. **`bundle.min.js` 的 `resURL()`**：插入 CDN 映射（完整代码见 `02_车牌系统（网页版）.md` 第 4.1 节）
2. **`index.html` 的 GLB 预取地址**：`glbURL` 改成 CDN 绝对路径，且**必须与 resURL 映射结果完全一致**，否则并行预取失效、GLB 会重复下载

## 不需要拷贝

- 在线车皮贴图与清单 —— 走仓库 `wraps/`，客户端运行时拉取（`03_在线车皮（网页版）.md`）
- 内置车皮 —— 网页端同样只内置「原厂」一条

## 目录建议

```
你的网站/
├─ assets/js/plateart.js
├─ assets/css/plate.css
├─ assets/fonts/ga36_{han,lat}.ttf
└─ assets/js/bundle.web.js      ← bundle.min.js + resURL 的 CDN 映射改动
```
