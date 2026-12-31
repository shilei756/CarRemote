# CarRemote 进度日志（双会话共享）

> 规则：**只追加，不覆盖**。每次开工前先读下面「当前状态」，干完在「进展流水」追加一条。
> 协作规程见 [COLLAB.md](COLLAB.md)。

---

## 当前状态（最近一次更新：2026-12-25 19:30）

**版本**：1.26.2 / build 142→144 线（最新交付 `CarRemote-1.26.2-回滚版-仅高清渲染+缓存秒开+无开场动画-b282.ipa`）

**已交付**
- 车模走内置 `carlocal://` 本地协议（three.js 引擎 + 14 款 GLB + 车皮/环境贴图全内置），冷启动零网络等待。
- 高清渲染：像素密度 入场 1.5x / 停稳 2.0x，贴图全开各向异性过滤（这是当前唯一保留的视觉改动）。
- 本地高清快照缓存：车停稳后截屏存 App 缓存目录，下次进控车页秒开，3D 就绪后 0.28s 淡出。
- 小组件恢复静态图片模式（不再用 3D 离屏渲染图）。
- 已取消启动全屏开场动画（红 S 标 + 驶入），冷启动直接进主页。
- 车模舞台 / 入场动画 / 地板 / 尾灯拖影 等 1.26.0 的改动**已全部回滚**，恢复 1.25.1 的样子。

**已知问题 / 用户反馈**
- 白色矩形框：车模 WebView 区域（`stageWidth = 屏宽-24`、310pt 高）与 App 背景色差导致，**用户目前接受现状，不要再擅自改布局**。
- 云端 `index.html` 曾把 sharecode 拼成 `&sharecode=`（缺 `?`）导致 GLB 预取 404、并行预取失效 → 已修复（`3D/c211.glb` + `window.__SC__` 直接拼接）。
- 内置资源路径：`CarLocal3DAssetHandler.resolve()` 必须先 `lastPathComponent` 再删扩展名，否则拍平到 Bundle 根的 `c211.glb` 找不到（1.25.1 修过）。
- macOS 公共 runner 排队满 15 分钟会被自动取消；`concurrency.cancel-in-progress` 会让两个会话的构建互相取消。

**下一步（可选题，谁想接谁接）**
- [ ] 真机验证 1.26.2：车模清晰度、快照秒开、无开场动画是否符合预期
- [ ] 若用户仍嫌糊：再评估 2.0x → 2.5x 像素密度的收益/耗电
- [ ] 快照缓存命中率与体积优化（当前单张 JPEG 约 200–400KB，存 Caches）
- [ ] 其余功能需求（控车链路、轨迹、壁纸等）按用户新指令推进

---

## 进展流水

### 2026-12-25 19:30 · 会话A
- 改了什么：回滚 1.26.0 的舞台/驶入/尾灯拖影，仅保留高清渲染与本地快照缓存（1.26.1）；取消启动开场动画（1.26.2）。
- 提交：`21d8787`（1.26.2）
- 下一步：等用户真机验证；已出具双会话协同规程 `COLLAB.md` 与本文件。

### 2026-12-25 19:40 · 会话C（车牌系统）
- 开始做什么：参照「岁岁长安」v1.37 的车牌系统，在 CarRemote 3D 车模上实现可更换车牌，入口放在「我的」页；正在获取夸克网盘安装包（公开分享，下载 25MB IPA 需夸克账号登录，已向用户索要手机号/验证码）。

### 2026-12-25 19:55 · 会话C（车牌系统完成，1.27.0）
- 已通过夸克扫码登录拿到参照包「岁岁长安-iOS原生-v1.37-unsigned.ipa」，确认其 GLB 与 CarRemote 同源（节点/材质数一致），逐车型牌照框标定可直接复用。
- 改了什么：
  - 内置 GA36 子集字体 `plateart.js` / `plate.css` / `fonts/ga36_*.ttf` / `plate-preview.html`，车牌绘制与 3D 贴图共用同一引擎。
  - `bundle.min.js` 新增 `buildPlates/setPlate/setPlateTune`，前后保险杠贴牌 + 顶点深度网格自动贴合倾角 + 尾门跟随，按 13 款 GLB 标定位置，支持前后牌独立微调。
  - `CarPlateConfig.swift` 本地持久化车牌内容与逐车型微调；`CloudCar3DView.swift` 实时桥接 JS；`CarModelStage.swift` 快照 key 纳入车牌，避免改牌后仍是旧图。
  - `CarPlateView.swift` + `SettingsView.swift`「我的」→「车牌」入口：实时预览、不显示/蓝牌/绿牌、31 省份、7 列键盘（禁 I/O、第二位须字母）、前后牌 5 项微调与恢复默认。
  - 版本号 1.27.0 / build 145，`CarLocal3DAssetHandler` 补 ttf/css MIME。
- 下一步：push main 触发 Actions 出包，交付 1.27.0 IPA 供真机验证。

### 2026-12-25 19:58 · 会话C（1.27.0 出包完成）
- 提交：`b6fb476`（车牌系统）、`b5e5b7a`（修复 `model3DName` 可选解包编译错误）。
- 构建：`51780890859` success，产物 `CarRemote-1.27.0-b284-20261225-1157-b5e5b7a.ipa`（44MB，CFBundleShortVersionString 1.27.0 / build 145），已核验内置 `plateart.js` / `plate.css` / `plate-preview.html` / `ga36_han.ttf` / `ga36_lat.ttf`。
- 交付文件：`/workspace/CarRemote-1.27.0-车牌系统-b284.ipa`

### 2026-12-25 20:12 · 会话C（1.27.1 车牌位置/清晰度 + 防滑动 + 世界框）
- 真机反馈：车牌位置低 0.6m、不清晰、滑车模带动页面、世界框偏小易被遮挡。
- 根因：岁岁长安把 model.position.y 设为 -0.6，PLATE_FIT 表是世界坐标；CarRemote 车模停在 y=0（车底 y=0），照搬导致车牌低 0.6m 落到保险杠下方，zPlane 采样不到车身点而回退 maxZ。
- 改了什么：
  - `bundle.min.js`：13 款 PLATE_FIT y 全部 +0.6 转为 CarRemote 车身坐标；降低反光膜叠加不透明度（0.60→0.22 / 0.35→0.14）防洗白；贴图 1536×489 → 2048×652。
  - `index.html`：GA36 @font-face 内联进主样式表（原异步 link 导致 document.fonts.load 抢跑退回系统字体），资源版本升 20261225b。
  - `CloudCar3DView.swift`：新增 Car3DGuardWebView 在 didMoveToWindow 装「滑动框」，对所有祖先 UIScrollView 加 require(toFail:) 并去重，blocker 与页面 pan 严格互斥，updateUIView 兜底重装。
  - `CarModelStage.swift`：首页世界框向上扩 48pt（底边对齐不变、下方卡片位置与高度不变，车模取景大小由 computeFit 自动适配不变）；快照 key 加 _p2 使旧错位快照失效。
  - `CarPlateConfig.swift`：微调存储前缀换 tune2. 避免旧偏移叠加；版本 1.27.1 / 146。

### 2026-12-25 20:19 · 会话C（1.27.1 出包完成）
- 构建 `51782943290` success，产物 `CarRemote-1.27.1-b285-20261225-1218-bfc9f59.ipa`（44MB，1.27.1 / build 146）。
- 已几何验证 c211/s311 牌照框 zPlane 与车身保险杠贴合（c211 前牌 z=2.392 / 后牌 z=-2.321，slope≈0.018）；字体文件由 carlocal:// 拍平映射正常命中 Bundle 根。
- 交付文件：`/workspace/CarRemote-1.27.1-车牌修正与防滑动-b285.ipa`

### 2026-12-25 20:25 · 会话C（1.27.2 旋转复位修复 + 印第安斯灰车皮）
- 真机反馈：云端车模一摸就恢复默认姿态，无法旋转一周。
- 根因：`bundle.min.js` 在 canvas 的 pointerdown/touchstart 上无条件调用 `cancelDriveIn()`，其内部 `resize()` → `fitDistance(true)` 会执行 `camera.position.copy(target + CAM_DIR * radius)`，把相机硬拉回默认角度。
- 修复：`cancelDriveIn()` 开头 `if (!driveIn) return`；`resize(resetCam)` 增加「不复位相机」模式，`cancelDriveIn` 结束入场时调 `resize(false)` 只升像素密度；窗口尺寸变化仍 `resize(true)` 保持横竖屏取景。已函数级模拟验证：首次触摸/再次触摸 cameraSet=0，窗口 resize cameraSet=1。
- 新增「印第安斯灰」：生成 `Resources/Wraps/indian_gray.png`（1024×512 冷调金属银灰、上下对称渐变+细颗粒，避免 UV 翻转差异），`CarWrapStyle.trendy` 新增 `indian_gray` 项，本地/云端两端共用贴图直接生效。
- 资源版本升 `20261225c`，App 版本 1.27.2 / build 147。

### 2026-12-25 20:39 · 会话C（1.27.2 出包完成）
- 构建 `51784642524` success，产物 `CarRemote-1.27.2-b286-20261225-1238-2f4245b.ipa`（44MB，1.27.2 / build 147）。
- 已核验 IPA 内含 `indian_gray.png`、`plateart.js`、`ga36_han.ttf`，`bundle.min.js` 含 `resize(resetCam)` 与 `if (!driveIn) return;`，资源版本 `20261225c`。
- 交付文件：`/workspace/CarRemote-1.27.2-旋转修复与印第安斯灰-b286.ipa`

### 2026-12-25 20:43 · 会话C（1.27.3 去除车模区白色矩形框）
- 真机反馈：切换 Tab 回来后车模区出现明显白色矩形框，与浅灰蓝页面背景不一致。
- 根因：1.26 的「高清快照」是白底 JPEG（`snapshot()` 填 `#ffffff` + `toDataURL('image/jpeg')`），切 Tab 重建视图时 `.task` 重新读出快照并先显示，白底盖住页面背景形成矩形；同时 WKWebView 的 `underPageBackgroundColor` 默认白色。
- 修复：`bundle.min.js` 的 `snapshot()` 改为 `renderer.render` 后直接 `canvas.toDataURL('image/png')`（透明 PNG，不铺白底）；`Car3DSnapshotCache` 缓存后缀 `.jpg→.png`、参数 `jpegData→pngData`；`CloudCar3DView.captureSnapshot` 解析 png dataURL，并设置 `webView.underPageBackgroundColor = .clear`；`snapshotCacheKey` 加 `_p3` 使旧白底缓存覆盖安装后立即失效。
- 资源版本 `20261225d`，App 版本 1.27.3 / build 148。

### 2026-12-25 20:56 · 会话C（1.27.3 出包完成）
- 构建 `51786824175` success（排队约 10 分钟后开始，编译 2m49s），产物 `CarRemote-1.27.3-b287-20261225-1255-7e54ef5.ipa`（44MB，1.27.3 / build 148）。
- 已核验 IPA 内含 `bundle.min.js` 的 `toDataURL('image/png')` / `resize(resetCam)` / `if (!driveIn) return;`，`index.html` 资源版本 `20261225d`，以及 `plateart.js`、`plate.css`、`plate-preview.html`、`ga36_han.ttf`、`ga36_lat.ttf`、`indian_gray.png`。
- 交付文件：`/workspace/CarRemote-1.27.3-去除白底框-b287.ipa`

### 2026-12-25 21:02 · 会话C（1.27.4 修复切 Tab 回来「双车分身」）
- 真机反馈：点其他页面再回首页，车模区出现两辆车重叠（一张斜角淡影 + 一辆正面实时车模）。
- 根因：1.27.3 把快照改成透明 PNG 后，快照层不再被白底盖住，暴露出显示开关竞态——`CarModelStage` 的 `.task(id: snapshotCacheKey)` 在视图重新出现时重新读取缓存并写 `showCachedSnapshot = true`，而 `CloudCar3DView` 的 `onReady` 只触发一次（Coordinator `didFireReady` 一次性），之后再没人关掉快照，于是透明快照永久叠在实时 WebGL 车模上。
- 修复：删除 `showCachedSnapshot`，改为单一真值 `cloud3DReady`（初始 false）；快照显示条件 `if let shot = cachedSnapshot, !cloud3DReady`，`.task` 只刷新 `cachedSnapshot` 不碰显示状态；`onReady` 置 `cloud3DReady = true`，同时给 `CloudCar3DView` 加 `.opacity(cloud3DReady ? 1 : 0)`，准备阶段只显示快照、就绪后瞬时切到实时车模，全程零叠加。
- App 版本 1.27.4 / build 149。

### 2026-12-25 21:14 · 会话C（1.27.4 出包完成）
- 构建 `51788933132` success，产物 `CarRemote-1.27.4-b288-20261225-1313-086e87a.ipa`（44MB，1.27.4 / build 149）。
- 已核验 IPA 内 `bundle.min.js` 透明 PNG 快照与 `resize(resetCam)`、`index.html` 资源版本 `20261225d` 均保留。
- 交付文件：`/workspace/CarRemote-1.27.4-修复双车分身-b288.ipa`

### 2026-12-26 08:05 · 会话C（1.27.5 全幅舞台，消除夜间矩形补丁）
- 真机反馈：夜间模式下车模区是一块居中的矩形补丁，要求把舞台框放大到车况贴片上方的全部空间。
- 根因：舞台 WebView 只有 `screen-24` 宽、358pt 高，WebGL 地台/倒影被限制在这块矩形内，与夜间深色壁纸形成明显边界。
- 改了什么：
  - `DashboardView.swift`：把顶部行 + 车模占位 + 状态胶囊包成容器，通过 `.background(alignment: .top)` 铺一层 `fullBleedCarStage`（宽度钉死 `UIScreen.main.bounds.width`，高度撑满容器直到车况卡片上沿）；原 `carStage` 改等高 366pt 透明占位 + `.allowsHitTesting(false)` 保证手势落到下层 WebView；车况卡片位置与高度完全不变。
  - `CarModelStage.swift`：`CarVisual3DStage` 新增 `fullBleed` / `stageBaseHeight`；全幅模式不再自设固定高度，悬浮控件层禁用命中；快照 key 升 `_p4`。
  - `CloudCar3DView.swift` / `bundle.min.js`：非 intro 模式传 `&baseH=358`，`computeFit` 末尾按 `canvas.clientHeight / baseH` 补偿相机 radius，做到「框放大、车模像素大小不变」。资源版本 `20261225e`。
- App 版本 1.27.5 / build 150。

### 2026-12-26 08:10 · 会话C（1.27.5 出包完成）
- 构建 `51867921089` success，产物 `CarRemote-1.27.5-b289-20261226-0009-5f582cb.ipa`（44MB，1.27.5 / build 150）。
- 已核验 IPA 内 `bundle.min.js` 的 `baseH` 相机距离补偿与透明 PNG 快照、`index.html` 资源版本 `20261225e`。
- 交付文件：`/workspace/CarRemote-1.27.5-全幅舞台去补丁-b289.ipa`

### 2026-12-26 08:16 · 会话C（1.28.0 在线车皮目录，新增车皮免出包）
- 诉求：每次加车皮都要重新编译出包太麻烦，希望像云端车模一样在线更新。
- 方案：复用现有 GitHub + jsDelivr CDN 下发通道（同 AnnouncementService），新增仓库目录 `wraps/`：
  - `wraps/catalog.json`：在线车皮清单（version + wraps[{id, name, subtitle, path, version}]），id 须以 `online_` 开头；初始上架 1 款示例 `online_galaxy`（复用仓库内 `CarRemote/Resources/Wraps/galaxy.png` 验证全链路）。
  - 新增 `CarRemote/Services/CarWrapCatalogService.swift`：双源（jsDelivr + raw）并发拉清单取 version 最大者，容错解析、过滤非法 id/path；贴图下载到 `Caches/CarRemoteOnlineWraps/{id}_{version}.png`，带 PNG 魔数校验与并发去重；提供 `image(for:)` / `cachedTextureURL(for:)` / `ensureTexture(for:)` / `cacheTag(for:)`。
  - `CarWrapStyle.swift`：Wrap 增 `remotePath` / `version` / `isOnline`；新增 `onlineWraps` 与 `didChangeOnlineCatalog`；`all` 动态合并内置 + 在线；`safeWrapID` 放行 `online_` 前缀（冷启动未拉到清单也不打回原厂）。
  - `CarLocal3DAssetHandler.swift`：`textures/wraps/<id>.png` 请求优先命中在线贴图缓存，云端 three.js 车模无需改资源路径即可显示在线车皮。
  - `CarWrapView.swift`：动态列表 + 「在线」角标 + 刷新按钮 + 首次点选先下载贴图再保存；`CloudCar3DView.swift`：在线贴图未缓存时下载完成后补一次 `setWrap`；`CarModelStage.swift`：快照 key 带在线车皮版本；`DashboardView.swift`：进主页后台刷新目录。
- 以后新增车皮步骤：① 把 PNG 放进仓库（如 `wraps/my_wrap.png`）；② 在 `wraps/catalog.json` 的 `wraps` 数组加一条 `{"id":"online_xxx","name":"名称","subtitle":"简介","path":"wraps/my_wrap.png","version":"1"}` 并递增顶层 `version`；③ 若需立刻生效可 purge `https://purge.jsdelivr.net/gh/shilei756/CarRemote@main/wraps/catalog.json`。用户打开 App 即可看到并切换，无需重新安装。
- App 版本 1.28.0 / build 151。

### 2026-12-26 08:20 · 会话C（1.28.0 出包完成）
- 构建 `51869641193` success，产物 `CarRemote-1.28.0-b290-20261226-0019-7178a17.ipa`（44MB，1.28.0 / build 151）。
- 已核验线上 `wraps/catalog.json` 与示例贴图 `galaxy.png` 经 jsDelivr / raw 双源可达；IPA 内 `baseH` 相机补偿、透明 PNG 快照、`20261225e` 资源版本均保留。
- 交付文件：`/workspace/CarRemote-1.28.0-在线车皮免出包-b290.ipa`

### 2026-12-26 08:40 · 会话C（1.28.1 新增 9 款金属漆车皮 + 印第安斯灰压暗）
- 诉求：① 开发几个好看的车皮；② 印第安斯灰太白，和白色车没区别。
- 根因：原 `indian_gray.png` 亮度均值 165–185（≈70% 灰），在浅色车身上与白色几乎无差别。
- 做法：
  - 新增 `scripts/gen_wraps.py`：车皮贴图生成器（1024×512，box-project UV 适配 `computeWrapUV`）。基色纵向反射带 + 腰线窄高光 + 低频「云母闪感」噪声；因云端 `setWrap` 把贴图直接当 `material.map`（color=#ffffff），贴图本身必须自带完整质感。
  - 噪声选型：高频随机颗粒会让 PNG 体积翻倍（177KB → 427KB/张）且手机屏上看不出，故改用 36×36 / 110×110 低频噪声（≈235KB/张，体积与观感平衡）。
  - `indian_gray.png` 重绘为冷调石墨灰：暗部 `#3A3F47` / 亮部 `#6E757F` / 高光 `#9BA3AE`，均值降到 (89,97,109)，与白色明确区分。
  - 新增 9 款内置金属漆（贴图同批生成）：午夜紫 `midnight_purple`、深海蓝 `abyss_blue`、曜石黑 `obsidian_black`、糖果红 `candy_red`、钛银灰 `titanium_gray`、祖母绿 `emerald_green`、落日橙 `sunset_orange`、玫瑰金 `rose_gold`、极地青 `teal_frost`。
  - `CarWrapStyle.trendy` 由 12 款扩到 21 款（`all` = 21 内置 + 在线追加），`CarWrapView` 角标改为动态 `wraps.count`。
- 以后加车皮两条路：内置款 = 跑 `scripts/gen_wraps.py` + 改 `CarWrapStyle.trendy` + 出包；线上款 = 贴图放 `wraps/` + 改 `wraps/catalog.json`，免出包。
- App 版本 1.28.1 / build 152。

### 2026-12-26 08:45 · 会话C（1.28.2 新车皮改为在线上架 + 印第安斯灰压暗）
- 用户反馈：「不是不用出包吗？」——新车皮应当走在线通道，不该再让他装包。
- 调整：
  - 9 款新车皮（午夜紫 / 深海蓝 / 曜石黑 / 糖果红 / 钛银灰 / 祖母绿 / 落日橙 / 玫瑰金 / 极地青）+ 压暗版「石墨金属灰」贴图移入仓库 `wraps/`，写进 `wraps/catalog.json`（version 2，11 条）。
  - `CarWrapStyle.trendy` 回到 12 款内置（不与在线款重复），内置 `indian_gray.png` 保留压暗版（明度均值 89/97/109，不再发白）。
  - `scripts/gen_wraps.py` 输出目录改为 `wraps/`，新增 `--builtin` 参数输出到 App 包内。
- 生效方式：用户在「我的 → 个性车皮」点右上角刷新（联网）即可看到 10 款新皮肤并切换，**不需要重新安装**；首次点选会下载贴图到本地缓存，之后离线可用。
- App 版本 1.28.2 / build 153。

### 2026-12-26 08:55 · 会话C（1.28.3 修好在线车皮刷新：多节点 + 多路径 + 内容寻址）
- 现象：用户点了「刷新」没反应，截图里只有 1 条旧的「星云紫（在线）」。
- 根因（实测）：
  - App 写死的源是 `cdn.jsdelivr.net`，该节点对 `@main` 分支的缓存 TTL 最长 12 小时，
    push 后仍返回旧清单；同仓库 `gcore.jsdelivr.net` / `jsdelivr.b-cdn.net` /
    `testingcf.jsdelivr.net` 已是新版（version 2 / 11 条）；
  - 备用的 `raw.githubusercontent.com` 在用户网络下拉不到；
  - 旧客户端只有双源，且 `version` 为单一整数，无法跨节点比较。
- 改造（`CarWrapCatalogService.swift`）：
  1. **多节点并发**：cdn / gcore / b-cdn / testingcf 四个 jsDelivr 节点 + raw，
     × 2 个清单候选路径 = 10 个请求并发拉取，取版本号最大的一份。
  2. **多路径兜底**：清单同时写 `wraps/catalog.json` 与 `wraps/catalog2.json`，
     新路径在 CDN 上必然未缓存 → 命中即最新。
  3. **版本语义**：顶层新增 `versionTs`（定长时间戳字符串）为主、`version`（整数）为辅，
     跨节点比较不会因字符串/整数混用失效。
  4. **贴图内容寻址**：贴图迁到 `wraps/tex/<id>_v<n>.png`，改色即换文件名，
     永不命中 CDN 旧缓存；旧路径文件保留，兼容 CDN 上仍缓存着的 v2 清单。
  5. **下载判断按版本**：`hasTexture(for:)` 精确匹配「id + 版本」，避免版本升级后
     误用旧缓存；贴图下载也走多节点，任一节点成功即可。
  6. **UI 反馈**：刷新后明确显示「在线车皮已同步 · 共 N 款在线款可用」，
     不再像没反应（`CarWrapView.swift` 新增 `catalogMessage`）。
- `scripts/gen_wraps.py` 输出目录改为 `wraps/tex/`，文件名带 `online_<名称>_v<n>` 内容寻址后缀。
- App 版本 1.28.3 / build 154。

### 2026-12-26 09:13 · 会话C（1.28.3 出包完成）
- 首次构建 `51873547645` 被 GitHub 侧取消（非编译错误），`gh run rerun --failed` 后成功。
- 产物 `CarRemote-1.28.3-b293-20261226-0112-8002545.ipa`（44MB，1.28.3 / build 154）。
- 已核验二进制含四个 CDN 节点域名、`catalog2.json`、`versionTs` 字段与「已同步 / 在线款可用」反馈文案；内置仅保留压暗版 `indian_gray.png`。
- 交付文件：`/workspace/CarRemote-1.28.3-修好在线车皮刷新-b293.ipa`

### 2026-12-26 09:40 · 会话C（1.28.4 车皮纯色化 + 液态金属银 / 毒液绿）
- 用户反馈：车皮「一坨一坨」的斑块，要求**纯色**；并点名要「液态金属银」「毒液绿」。
- 根因：贴图里叠加了低频「云母闪感」噪声（36×36 / 110×110 cells），在车身
  大面积 box-project 投影后放大成明显云斑 → 观感很差。
- 改法：
  - `scripts/gen_wraps.py` 默认去掉全部噪声（m1/m2 = 0），改为**干净纯色漆面**：
    基色 + 沿车身长度的平滑反射带 + 腰线窄高光 + 上下柔和收边；
    体积同时从 ~240KB/张降到 ~70KB/张。
  - 10 款金属漆全部重绘为纯色并升内容寻址版本（v2 / 石墨灰 v3），
    `wraps/catalog.json` + `wraps/catalog2.json` → version 4 / versionTs `20261226093500`。
  - 新增两款：**液态金属银**（宽幅流动反射带，暗部压深到 `#8D97A6` 以区分白色车）、
    **毒液绿**（高饱和荧光黄绿）。
  - 内置 `indian_gray.png` 同步重绘为纯色版（`--builtin` 模式只生成内置款）。
- 清单路径轮换（关键，解决"上架了但 CDN 还给旧内容"）：
  - 客户端 `catalogPaths` 扩展为 `wraps/catalog.json` + `catalog2…catalog12.json`，
    并发扫描全部候选路径 + 4 个 CDN 节点 + raw，取版本最大的一份；
  - 上架新一批车皮时写入**下一个编号**（本次 `catalog3.json`）→ 新路径在 CDN 上
    必然未缓存 → **命中即最新，无需改代码、无需出包**；
  - 刷新加 60 秒节流（首页每次进入都会调），手动刷新按钮走 `force: true`。
- App 版本 1.28.4 / build 155。

### 2026-12-26 09:45 · 会话C（旧路径贴图同步纯色 + 上架流程定稿）
- 背景：1.28.3 客户端只扫描 `wraps/catalog.json` + `wraps/catalog2.json` 两个路径，
  而这两个路径在 CDN 上分别缓存着 v1 / v3 旧清单，raw 源在用户网络下不可达 →
  用户刷新后仍拿到 11 款旧车皮（贴图带斑块）。
- 处置：把**旧路径贴图内容也覆盖为纯色版**（`wraps/*.png`、`wraps/tex/*_v1.png`、
  `online_indian_gray_v2.png`），保证任何一版清单取到的贴图都是干净纯色，
  CDN 缓存过期后自动无缝切换到新版本清单与内容寻址贴图。
- 上架流程（定稿，以后照此执行，**不再出包**）：
  1. `python3 scripts/gen_wraps.py` 生成纯色漆面贴图到 `wraps/tex/online_<名称>_v<n>.png`
     （改色即把版本号 +1 并换文件名，天然绕过 CDN 旧缓存）；
  2. 在 `wraps/catalog<N>.json` 写入新清单（`<N>` 取下一个未用编号），
     `<N>` 对应路径在 CDN 上必然未缓存 → 客户端扫到即最新；
  3. 同步更新 `wraps/catalog.json`（老路径兜底）与 `wraps/catalog2.json`；
  4. push 到 GitHub → 用户在「个性车皮」点刷新，1 秒内看到新皮肤。
- 1.28.4 客户端已支持 `catalog.json` + `catalog2…catalog12.json` 共 13 个候选路径 +
  4 个 jsDelivr 节点 + raw 并发扫描，取版本最大的一份。

### 2026-12-26 09:47 · 会话C（1.28.4 出包完成）
- 构建 `51874377368` success，产物 `CarRemote-1.28.4-b295-20261226-0146-739efc1.ipa`（44MB，1.28.4 / build 155）。
- 已核验二进制含 `wraps/catalog` 路径前缀、四个 jsDelivr 节点域名、`versionTs` 字段。
- 交付文件：`/workspace/CarRemote-1.28.4-纯色车皮与路径轮换-b295.ipa`

### 2026-12-26 09:55 · 会话C（1.28.5 下架全部纯色车皮）
- 用户反馈：纯色金属漆在低多边形车模上「真丑」，要求先把所有纯色款下架试效果。
- 处置：
  - 在线侧：`wraps/catalog.json` / `catalog2.json` / `catalog4.json` 全部改为 version 5，
    只保留图案款 `online_galaxy`（星云紫），12 款纯色金属漆 + 液态金属银 + 毒液绿全部下架。
  - 内置侧：`CarWrapStyle.trendy` 移除纯色「印第安斯灰」，内置回到 11 款贴花车皮
    （原厂 + 紫粉卡通 / 二次元晴空 / 蓝白雪花 / 墨绿运动 / 黑红金纹 / 米色爱心 /
    大黄蜂赛车 / 烈焰红 / 星空银河 / 赛博电路），低多边形车模上贴花更贴合造型。
  - 新增 `CarWrapStyle.catalogLoaded`：清单拉到过之后，被下架的在线车皮自动回退原厂
    （否则车模仍会按旧 id 加载本地缓存贴图）；冷启动未拉到清单时保留原 id 不误回退。
- App 版本 1.28.5 / build 156。

### 2026-12-26 14:35 · 会话C（1.28.6 全部车皮改由云端下发，彻底免出包）
- 用户选择：把**全部车皮**都改成在线驱动，此后增 / 删 / 改色 / 换图一律只推 GitHub。
- 改造：
  - `CarWrapStyle.trendy` 只保留「原厂」（无贴图，冷启动 / 断网始终可用）；
    原先 10 款贴花车皮连同纯色「印第安斯灰」全部移出内置列表。
  - `CarWrapStyle.isOnlineID` 改为「清单里是否存在且带 remotePath」（不再强制
    `online_` 前缀，以兼容原内置贴花 id，用户已选车皮不会失效）；
    `safeWrapID`：清单已拉到时未知 id（下架）→ 回退原厂；清单未拉到时保留原 id。
  - `CarWrapCatalogService`：清单校验放开 id 前缀限制（只排除内置原厂）；
    拉清单成功后**后台预下载全部在线贴图**（≤24 款），选择页缩略图直接可见、
    切换车皮无需等待下载（总量约 0.5MB）。
  - 贴图迁到 `wraps/tex/<id>_v1.png`（内容寻址）；`wraps/catalog*.json` → version 6，
    上架 11 款：紫粉卡通 / 二次元晴空 / 蓝白雪花 / 墨绿运动 / 黑红金纹 / 米色爱心 /
    大黄蜂赛车 / 烈焰红 / 星空银河 / 赛博电路 / 星云紫。
  - 包内 `Resources/Wraps/` 保留 10 张贴花作**离线兜底**（清单未拉到时车模仍能上色），
    删除已下架的 `indian_gray.png`；`wraps/tex/` 清理掉已下架的纯色贴图。
- 以后上架车皮（免出包）：跑 `scripts/gen_wraps.py` → 贴图进 `wraps/tex/<id>_v<n>.png` →
  在 `wraps/catalog<N+1>.json` 写一条 → push → 用户刷新 1 秒内生效。
- App 版本 1.28.6 / build 157。

### 2026-12-26 14:40 · 会话C（1.28.7 车牌加深加粗 + 去掉手势提示）
- 用户反馈两条：① 车牌蓝色太浅、白色数字发虚；② 底部「拖动旋转 · 双指缩放」提示去掉。
- 车牌问题定位（三个叠加原因）：
  1. `plateart.js` 底板叠了过多白光（中央 glow .05、光带 .10、斜向镜面光 .17、
     反光膜细纹 .038、左上提亮 .07）→ 蓝底被冲成灰蓝；
  2. 3D 车牌面上叠了一层 **AdditiveBlending 反光层**（`plateGlossTone()` 白天 op 0.22），
     加法混合直接把深蓝底和白字一起提亮；
  3. 字符横向压缩后靠描边补浓度，线宽偏细 + 阴影 blur 1.6 → 边缘发虚。
- 改动：
  - `plateart.js`：蓝牌渐变加深（顶 `#0a4396` → 底 `#031b4b`）；白光叠加全面减半
    （glow .05→.02、光带 .10→.055、镜面光 .17→.085、细纹 .038→.018、左上 .07→.03）；
    字符压缩放宽（cap 108/103/96 → 114/108/101）+ 描边加粗（.007/.022/.034 → .011/.030/.044，
    数字 .009/.019 → .013/.027）+ 阴影模糊 1.6 → 0.9；白边 6.5 → 5.5 且透明度 .80 → .72；
    夜间冷白叠加 .34 → .18（夜间泛青发浅的元凶）。
  - `bundle.min.js`：`plateGlossTone()` 白天 op 0.22 → 0.08、夜间 0.14 → 0.07；
    车牌贴图画布 2048×652 → **3072×979**（车牌在屏上很小，靠像素密度扛清晰度）。
  - `index.html`：移除 `#hint` 元素与样式（「拖动旋转 · 双指缩放」）；
    资源版本 `20261225e` → `20261226a`（强制绕过 CDN 缓存）。
  - `plate-preview.html`：编辑页预览画布 1024×326 → 2048×652。
- 已用无头 Chromium 渲染「优化前 / 优化后」对比验证：蓝底明显更深更纯，白字更粗更锐。
- App 版本 1.28.7 / build 158。

### 2026-12-26 14:40 · 会话C（1.28.7 出包完成）
- 构建 `51909976839` success，产物 `CarRemote-1.28.7-b298-20261226-0637-89f7a0a.ipa`（44MB，1.28.7 / build 158）。
- 本包合并了 1.28.6 的「全部车皮云端下发」与本轮车牌优化，只需装这一个。
- 已核验：`index.html` 中手势提示元素与样式均已移除（仅注释提及）、资源版本 `20261226a`、
  车牌画布 3072×979、gloss 反光层 op 0.08、深蓝底 `#031b4b`、描边加粗、夜间叠加 .18、
  内置资源已无任何车皮贴图（全部走云端）。
- 交付文件：`/workspace/CarRemote-1.28.7-车牌锐化与全在线车皮-b298.ipa`

### 2026-12-26 15:00 · 会话C（在线上架 4 款灰 / 黑 / 液态银，**未出包**）
- 需求：加回之前的灰色，再加一个更深的灰、一个黑色、一个液态金属银。
- 处置（**纯在线操作，0 次出包**）：
  - `scripts/gen_wraps.py` 收敛为「当前上架清单」，新增 / 保留 4 款纯色金属漆：
    石墨金属灰 `online_indian_gray_v3`（沿用压暗纯色版）、
    墨岩灰 `online_midnight_gray_v1`（`#22252A`→`#464C55`，比石墨灰更深一档）、
    曜石黑 `online_obsidian_black_v1`（`#050607`→`#1A1D22`，亮部冷灰反光）、
    液态金属银 `online_liquid_silver_v1`（`#8D97A6`→`#DCE5EE`，宽幅流动反射带）。
  - 清单升到 version 7 / 15 款，写入新编号路径 `wraps/catalog6.json`
    （该路径 CDN 未缓存 → 1.28.6+ 客户端刷新即命中，无需改代码、无需出包）。
  - 已验证：CDN `catalog6.json` 返回 v7 / 15 款；4 款新贴图均 200 可下载。
- 客户端无需升级：1.28.7 的路径轮换（catalog…catalog12）可直接命中新编号清单。

### 2026-12-26 08:45 · 会话C（1.28.2 出包完成）
- 构建 `51872285018` success，产物 `CarRemote-1.28.2-b292-20261226-0043-f753fdf.ipa`（44MB，1.28.2 / build 153）。
- 已核验：内置仅含压暗版 `indian_gray.png`（9 款新车皮走在线，不占包体）、`catalog.json` 不入包；`baseH` 相机补偿、透明 PNG 快照、资源版本 `20261225e` 均保留。
- 在线清单已生效（raw 源 version 2 / 11 条；jsDelivr 缓存稍后自动追上，App 双源取版本号更大者）。
- 交付文件：`/workspace/CarRemote-1.28.2-石墨灰压暗与在线车皮-b292.ipa`

### 2026-12-27 07:35 · 会话A（1.28.8 新增 5 款 UIN-V 风格连续环抱图案改色膜）
- 需求：再生成 5 款带图案改色膜，参考 UNI-V 图案改色膜案例，连接处不能断开或错开。
- 根因定位：旧 `computeWrapUV()` 按顶点法线把朝上面映射到贴图上半部、侧面映射到下半部，
  跨引擎盖↔翼子板、车门↔门框、保险杠↔侧围时 UV 跳变。GLB 顶点级定量验证：
  旧 UV 在相邻部件接缝处 150 对顶点跳变 >200px（p95=573px），同一 mesh 内法线硬切撕裂 3727 处；
  改成纯世界坐标「连续环抱 UV」后 >50px 跳变 0 处、撕裂 0 处（平均 5px 仅采样误差）。
- 改动：
  - `bundle.min.js`（App 内置 + 云端同源）：新增 `SEAMLESS_WRAPS` 与环抱 UV 分支，
    u=车尾→车头、v=车底→右腰→车顶→左腰→车底（缝藏车底），仅对 5 款新皮生效，
    原有 15 款映射完全不变。
  - 5 款在线贴图（`wraps/tex/online_*_v1.png`，2048×1024）：蓝粉樱花赛车 / 电光黄闪 /
    镭射珠光 / 机甲青锋 / 赤金祥云，参考 UNI-V 真实案例，图案沿车长连续贯穿、左右对称。
  - 在线清单 `wraps/catalog7.json`：version 8 / 20 款（新编号路径免 CDN 缓存，客户端刷新即生效）。
  - App 版本 1.28.8 / build 159（仅因 UV 引擎改动需要出包，车皮本身在线下发）。
- 下一步：出包交付 + 同步云端静态站点。
- 补记：1.28.8 构建 `52025795322` 已按用户「不用出包」要求取消（Archive 阶段中止，无 IPA 产物）；
  云端 5 款车皮与无缝 UV 已在线生效，App 基线仍是 1.28.7。

### 2026-12-27 13:20 · 会话A（1.28.9 控车页 120Hz 滑动掉帧根治）
- 用户反馈：设备 120Hz，其他页面都是 120 帧，只有控车页滑动卡到不到 60 帧。
- 根因（叠加，全部只在控车页存在）：
  1. 滚动时两处 `GeometryReader.preference` 每帧上报全局坐标（`WeatherImpactRectKey` →
     `@State weatherImpactRect`、`CarStageRectKey` → `appState.carStageRect` @Published），
     在 120Hz 屏上每秒触发 120~240 次整个 DashboardView body 重算；其中开场动画已取消，
     `CarStageRectKey` 更是纯废开销。
  2. 每次 body 重算都会反复 `SharedStore.loadSettings()`（多组 UserDefaults + JSONDecoder）、
     `loadCarWrap()`、`CarPlateConfig.load()`、`loadTune()`，`CloudCar3DView.updateUIView`
     还会每帧遍历 superview 链重装滑动框。
  3. `WeatherPrecipitationView` 晴天也跑 30fps CADisplayLink，每帧 `ctx.clear(rect)` 全屏清空；
     雨雪时全屏 CG 重绘且滚动期间不暂停。
  4. `ScrollActivityMonitor` 是 `@Published`，pan.changed 每帧写同值仍发 objectWillChange；
     且 `CarVisual3DStage` 只用 `@Environment` 拿对象引用、不订阅，滚动暂停 WebGL 实际
     依赖上面每帧重算才「误打误撞」生效；惯性滚动结束只查一次，可能永久暂停。
- 改动（零视觉/布局变化，不改高清渲染与车皮）：
  - `DashboardView`：删除 `CarStageRectKey` 与两处 GeometryReader 上报；车况卡落点只在
    雨雪天上报并写入非 ObservableObject 的 `WeatherImpactStore`，不触发 SwiftUI 更新；
    overlay 显式注入 scrollMonitor。
  - `WeatherPrecipitationView`：新增 `WeatherImpactStore`；晴天不启动 CADisplayLink、
    零逐帧重绘；雨雪滚动期间 `link.isPaused = true`，停手恢复。
  - `ScrollRenderGuard`：`ScrollActivityMonitor.setScrolling` 去重后才发通知；
    惯性滚动改为持续轮询直到真正停下（最多 ~14s），杜绝永久暂停。
  - `CarModelStage`：`CarVisual3DStage` 显式 `.onReceive(scrollMonitor?.$isScrolling)`
    驱动 `scrollPaused`，滚动暂停链路不再依赖全页重算。
  - `SharedStore` / `CarPlateConfig`：settings / 车皮 / 轮毂 / 卡钳 / 车牌 / 微调加进程内
    内存缓存，所有写入入口同步更新（Widget 为独立进程仍读 App Group 磁盘）。
  - App 版本 1.28.9 / build 160。
- 下一步：出包交付，真机验证控车页 120Hz 滑动帧率。

### 2026-12-28 09:55 · 会话B（1.28.9 编译修复 + 120Hz 滑动补强）
- 背景：会话A 的 1.28.9 三次云端构建均在 Archive 编译失败，无 IPA 产物：
  - `CarModelStage.swift:856` 可选 publisher 类型冲突（已由 1b6e8a8 / 197cd2f 修复）；
  - `ScrollRenderGuard.swift:28` `ScrollActivityMonitor.init` 中在存储属性初始化完成前
    访问 `$isScrolling`，触发 `'self' used before all stored properties are initialized`。
- 本轮修复与补强：
  - `ScrollRenderGuard`：`scrollingPublisher` 改为计算属性，彻底规避初始化顺序编译错误；
    `panChanged(.changed)` 在已滚动态直接早退，减少 120Hz 下每秒 120 次无效调用。
  - `CloudCar3DView.updateUIView`：`sync(state)` 增加 lastState 相等性判断，
    避免任何 body 重算都跨进程 evaluateJavaScript。
  - `bundle.min.js`：`setPaused(true)` 真正 `cancelAnimationFrame` 停掉 rAF 循环，
    恢复时重启并补一帧；滚动期间 WebKit 进程零唤醒，合成带宽全部让给 ScrollView。
  - App 版本 1.28.9 / build 161。
- 下一步：云端构建通过并交付 IPA，真机验证控车页 120Hz 滑动帧率。

### 2026-12-28 14:50 · 1.29.0 车况文字颜色区分 + 天气昼夜切换
- 车况页 `StatusAndPanoramaSheets`：系统状态 0=正常黑字、非0=异常红字；门窗 1=开启红字、
  0=关闭黑字；缺字段 "--" 仍用默认色，不误报异常。发动机运行中统一黑字。灯光/胎压不动。
- 天气 `WeatherSkyView`：18:00–06:00 自动切夜间（深蓝夜空渐变 + 28 颗星 + 月亮），
  白天恢复太阳/白云；每分钟检查跨昼夜边界自动重建，全部 CoreAnimation 合成，零逐帧重绘。
- App 版本 1.29.0 / build 162。

### 2026-12-28 19:25 · 会话A（1.29.0 安卓移植方法包）
- 用户要求把另一账号 1.29.0 的两项更新整理成安卓端可照抄的移植方法。
- 新增 `docs/android-port/04_车况状态颜色与天气夜间模式.md` + 两份参数 JSON +
  `StatusColorRules.kt` / `NightSkyRules.kt` 参照实现 + iOS 原文件 `StatusAndPanoramaSheets.swift` /
  `WeatherSkyView.swift` 快照。
- 关键澄清：「黑字」= `WebTheme.txt`（浅色 `#1E293B` / 深色 `#E7EAEF` / 换肤 myth.txtHex），
  不是硬编码纯黑；红字 = `#EF4444`（换肤 myth.goldHex）。
- 交付包：`/workspace/CarRemote-安卓移植-车况颜色与天气夜间模式-1.29.0.zip`。

### 2026-12-29 22:15 · 1.30.0 车旁小羊精灵 + 动态视频壁纸（对齐安卓 v3.2.2）
- 素材：从资料库「小羊精灵-源码-v3.2.2.zip」取回原版 `mascot_lamb.png`（261×302 RGBA），
  与 `MascotSpriteView.kt` / `MascotTipProvider.kt` 逐参数对齐。
- 小羊精灵 `MascotSpriteView.swift`：56×64.8pt、淡青柔光 47.6pt、代码绘双翼 24×16pt、
  随机左右安全区落位、相对时间 `CACurrentMediaTime()` 驱动飘动/浮动/摇摆/呼吸/扇翅、9 类真实数据
  气泡文案 + 最近 3 条去重 + 9 秒淡出 700ms、`hitTest` 仅本体矩形命中其余穿透车模手势。
- 动态视频壁纸 `VideoWallpaperView.swift` / `VideoWallpaperPicker.swift`：PHPicker `.videos` ≤80MB、
  流式复制至 `Documents/wallpapers/custom.mp4`（不转码、排除备份）、全局唯一 `AVPlayerLayer`
  `.resizeAspectFill` 全屏铺满五 Tab 无 transform、静音循环、退后台暂停、夜间隐藏并移除 item、
  首帧缩略图、长按移除。
- 贴片透明度三档 `solid=1.0 / semi=0.141 / transparent=0.031`，夜间或无壁纸强制 1.0；
  圆形按钮与功能格描边最低 alpha 0.745、1.5pt；TabBar 上透明下 0x66FFFFFF 渐变；图标黑/夜间白。
- App 版本 1.30.0 / build 163。
- 构建 `52539498573` 因 GitHub macOS runner 排队 15 分钟 steps=0 被自动取消（非编译错误），重排构建。
- 编译错误逐轮修复（均在 macOS runner 排队后暴露）：
  - `SharedStore.swift`：`attrs[.fileSize]` → `attrs[FileAttributeKey.size]`；`ArraySlice<String>` → `Array(...)`。
  - `VideoWallpaperView.swift`：删除重复声明的 `makeCoordinator() -> ()`。
  - `MascotSpriteView.swift`：`ctx.drawLinearGradient(from:to:options:)` → `ctx.drawLinearGradient(grad, start:end:options:)`（2 处）；`NSAttributedString.draw(in:)` → `draw(with:)`。
  - `WebTheme.swift`：`nightActive` 改读 `SharedStore.loadAppTheme()`，避开 `ThemeManager.shared.theme` 的 `@MainActor` 隔离报错。
- 多轮纯排队超时（steps=0）后由自动重排守护接管，第 4 轮 `52567539737` 成功：Archive 编译、导出 IPA、上传产物全部通过。
- 交付 IPA：`/workspace/CarRemote-1.30.0-车旁小羊精灵+动态视频壁纸.ipa`（`CarRemote-1.30.0-b317-20261229-1656-08bcefe.ipa`，45,360,030 bytes）。

## 2026-12-30 安卓全局缩放 + 控车页布局对齐移植包（仅文档，不出 iOS 包）
- 按用户录屏（iOS「我的 → 界面大小」100/95/90/85/80% 五档）与安卓 v3.2.2 `fragment_home.xml` 对照，产出安卓可直接接入的完整移植包。
- 全局缩放：`UiScaleController.kt` + `ScaleHostFrameLayout.kt` + `UiScaleSettingsPage.kt`，与 iOS `applyUIScale`（bounds/transform 成对 + center 固定）同构，含安全区 1/scale 补偿、即时生效、持久化与一键恢复 100%。
- 控车页布局：安卓车模区由 150/170dp（≈21% 屏高）对齐到 iOS 366pt/852pt（≈43%），按「逻辑屏高 × 0.43」动态计算，天空层 = 车模区 - 26dp，全幅出血 + 小羊内缩 16dp + 隐藏 car3dHint + 卡片间距/留白统一；附完整调整后 XML 与 diff。
- 交付：`/workspace/CarRemote-安卓全局缩放+控车页布局-移植包.zip`；仓库副本 `docs/android-ui-scale/`。

## 2026-12-30 安卓照 iOS 留白对齐移植包（方向纠正重出版）
- 用户澄清：目标是「让安卓照 iOS 留白大一点」，不是把 iOS 往安卓紧凑比例改，也不是靠全局缩小让一屏塞更多。上一版 `docs/android-ui-scale/` 方向有误，已重做。
- 纠正要点：天空层 `340dp` 保持不动（iOS 同为 340pt，不再缩成 318dp）；`car3dHint` 保留；`carModelFrame marginTop 8dp` 保留；全局界面大小降级为独立可选附加项，默认 100% 即 iOS 留白基准。
- 主改动（A）：车模区 150/170dp → 逻辑屏高 × 0.43（800dp 屏 → 344dp），同时用 `IosWhitespaceMetrics.carViewportParams()`（`&baseH=358&fit=0.55`）保证车模本体不随容器等比放大，多出的高度全部变成上下留白；卡片间距统一 12dp、内边距 14/14/16dp、大标题 15sp、全幅出血、小羊内缩 16dp。
- 附加项（B）：保留与 iOS 同构的 5 档全局缩放；缩放时按逻辑屏高重算车模区，视觉留白比例恒等于 iOS 100%。
- 交付：`/workspace/CarRemote-安卓照iOS留白放大+全局界面大小-移植包.zip`；仓库副本 `docs/android-ios-whitespace/`，提交 `036f03a` 之后。

## 2026-12-30 v3.3.1 全 App 语音+文字播报、小羊神经语音包、移除本地车模
- 依据另一账号安卓 v3.3.1 更新包（14 变更文件 + 8 条神经语音 mp3 + iOS 对齐规格），同步落地 iOS 并扩展：
- **全 App 播报语音 + 文字**：新增 `CarRemote/Services/VoiceAnnouncementCenter.swift`（AVSpeechSynthesizer 中文队列，rate 0.54 / pitch 1.28，unit/emoji/通道净化，切后台停播、generation 防旧回调串音）；`Components.swift` 的 `ToastModifier` 自动对所有 `.toast(...)` 播报并转发小羊气泡；`CarPlateView` 内建 toast 与 `DashboardView.refreshFeedback` 一并接入。
- **播报内容更丰富**：`DashboardViewModel.toastText` 与 `run` 增加「正在执行、执行成功、具体参数/通道、失败原因原文 + 建议」；刷新/查询车况反馈同步丰富。
- **小羊 v3.3.1 对齐**：8 条 mp3 导入 `CarRemote/Resources/Voice/`；`MascotVoicePlayer` 队列（Raw + TTS）与 `MascotTipProvider.actionTip/openingReport` 按安卓逐字落地；首次汇报取实时车况胎压整体结论、油量升数、近 30 天最新行程里程/均速，播报不报天气，气泡两段接续 4.5s，点击小羊取消接续并停播。
- **去掉本地车模与切换入口**：`SettingsView` 删除「车模引擎」开关；`CarModelStage` 正式版 `allowsLocalCarModel=false` 仅云端 three.js；`SharedStore.cloudCar3D` 固定 true 兼容旧存档；车皮文案同步。
- 版本 1.30.0(163) → **1.31.0(164)**。
- CI 构建：首轮 `52743186931` 编译报 6 处 `CarCommand` 枚举名错误（unlock/lock/startEngine/stopEngine/openTrunk/findCar → unlockDoor/lockDoor/openEngine/closeEngine/remoteSearchCar 等），已修；github.com git 连接超时改走 GitHub API 推送修复 `a304a514`；第 2 轮 `52745921257` 排队 15 分钟超时，自动重排第 3 轮 `52748394139` 成功（Archive + 导出 + 上传产物）。
- 交付 IPA：`/workspace/CarRemote-1.31.0-全App语音文字播报+小羊神经语音+移除本地车模-b324.ipa`（`CarRemote-1.31.0-b324-20261230-1226-a304a51.ipa`，45,271,438 bytes，8 条 `lamb_voice_*.mp3` 已核验入包）。

## 2026-12-30 1.32.0 全 App 播报统一为小羊同音色神经语音
- 问题：用户反馈 1.31.0 后续新增的语音播报「太死板，和之前给的 8 条一点都不像」。根因是 8 条原始素材为 Edge TTS `zh-CN-XiaoxiaoNeural`（+10% 语速 / +30Hz 音调，48kbps/24kHz/mono）神经童声，而新增播报走了 iOS 系统 `AVSpeechSynthesizer` 默认女声，音色完全不同。
- 方案：按完全相同的音色与参数批量生成 350 条播报短语 MP3（`CarRemote/Resources/Voice/`，含 16 指令 × 执行中/成功/失败、空调通道与温度档位、刷新/查询车况、车牌、车皮目录、卡密、360 全景/相册、小羊首次汇报数值段、0~120 数字、常见失败分句、20 款在线车皮名），并生成 `voice_phrases.json` 索引（5.6MB）。
- `VoiceAnnouncementCenter.swift` 重写为神经语音短语引擎：文本规范化 → 贪心最长匹配分句 → 单一队列顺序播 MP3；仅服务端任意原始报错等未覆盖片段才降级系统 TTS。69 条真实播报文案验证 100% 命中神经语音、0 降级。
- 小羊首次汇报的数值段也由 `.speech()` 改为 `VoiceAnnouncementCenter.plan()` 全神经语音；`MascotVoicePlayer` 统一委托给同一引擎，避免双队列叠音。
- 版本 1.31.0(164) → 1.32.0(165)。

## 2026-12-30 1.33.0 库外任意文字也用同音色神经语音（在线合成 + 本地缓存）
- 用户追问「语音库里没有的转文字声音能一致吗」：iOS 系统 TTS 不可能与 Edge `XiaoxiaoNeural` 童声一致，故新增 `NeuralVoiceOnlineSynthesizer.swift`。
- 实现：把 Edge TTS v2 `Sec-MS-GEC` 令牌算法移植为 `Resources/Voice/EdgeGECToken.js`（JavaScriptCore 运行，已与 Python edge-tts 4 组时间戳逐字比对 MATCH），用 `URLSessionWebSocketTask` 按官方 SSML 协议（voice=`Microsoft Server Speech Text to Speech Voice (zh-CN, XiaoxiaoNeural)`、rate=+10%、pitch=+30Hz、audio-24khz-48kbitrate-mono-mp3）实时合成，SHA256 键缓存到 Caches/NeuralVoice。
- `VoiceAnnouncementCenter.Segment` 新增 `.neuralOnline(String)`：短语库未命中的任意片段先查缓存、再联网合成，仅彻底断网/服务不可达才降级系统 TTS；全 App 与小羊汇报共用同一队列与音色。
- 版本 1.32.0(165) → 1.33.0(166)。
- CI 构建：`52753402030` 首轮排队 5 分钟后直接编译通过（Archive + 导出 + 上传产物），无编译错误。
- 交付 IPA：`/workspace/CarRemote-1.33.0-全播报同音色神经语音+库外在线合成-b326.ipa`（49,360,639 bytes；已核验 350 条短语、`voice_phrases.json`、`EdgeGECToken.js` 与 8 条原始神经语音全部入包）。

## 2026-12-30 1.34.0 字母/数字播报卡顿根治 + 全局触控震动反馈
- 用户反馈录屏：小羊首次汇报读到数字、字母时明显一顿一顿；要求增加触控震动反馈，并在「我的」新增开关与振动强度。
- 卡顿根因（两条叠加）：
  1) `plan()` 把每个数字拆为单字 `num_X` mp3，旧 `AVQueuePlayer` 每段 `removeAllItems + insert + play`，读一个数字就重启一次播放器并等缓冲；
  2) 未命中短语库的字母与单位逐字符累计后立即 `flushResidual` 发起 `.neuralOnline` 在线合成，一个字母一次 WebSocket 往返。
- 修复：
  - `VoiceAnnouncementCenter.swift` 重写播放内核为 `AVAudioEngine + AVAudioPlayerNode`：所有片段解码为 24kHz mono PCM 并缓存，在同一时间轴 `scheduleBuffer` 连续排程，段间零间隙；`NeuralVoiceOnlineSynthesizer.prefetch()` 一次性并发前置合成所有未缓存在线段，缓存命中秒播。
  - `plan()` 改为整段合并：仅长度 ≥5 的完整短语走本地 mp3；数字、字母、单位、短词全部并入同一个 `.neuralOnline` 整段一次合成（含字母/数字边界补空格、数字后单位转中文读法）；在线彻底失败时用本地同音色短语库兜底，不切系统女声。实测小羊首次汇报由约 20 段降为 2 段，任意含数字/字母文案降为 1~2 段。
  - 新增 `HapticsManager.swift`：交换 `UIApplication.sendEvent(_:)` 拦截全 App 真实点按（按位移 <12pt、时长 <0.6s 过滤滑动/长按），120ms 节流，三档轻/标准/强，`ToastModifier` 按成功/失败追加通知震动；`CarRemoteApp.init()` 安装。
  - `AppSettings` 新增 `hapticsEnabled`（默认开）与 `hapticsIntensity`（0.35/0.70/1.00），兼容旧存档缺省解码；「我的」新增「触控震动反馈」开关与「振动强度」三档即时预览。
- 版本 1.33.0(166) → 1.34.0(167)。
- CI 构建：首轮 52758089650、次轮 52760633701 均排队 15 分钟超时；第 3 轮 52763193629 进入编译后报 4 处错误（`HapticsManager` 缺 `import CarCore`、`touchStart` private 访问级别、`replaceUnitAfterDigit` 数组切片与 `[Character]` 追加多字符字符串），已修复；第 4 轮 `52764816969` 首轮编译通过（Archive + 导出 + 上传产物）。
- 交付 IPA：`/workspace/CarRemote-1.34.0-字母数字播报不卡顿+触控震动开关与强度-b52764816969.ipa`（49,659,758 bytes；已核验版本 1.34.0(167)、359 条 mp3、`voice_phrases.json`、`EdgeGECToken.js`、`mascot_lamb.png` 全部入包）。
- 源码交付：`/workspace/CarRemote-小羊精灵与神经语音全套源码-含在线转换形象语音库.zip`（4,790,817 bytes，410 个文件；含 iOS 小羊精灵/播报中心/在线同音色合成/触控震动源码、形象原图、完整语音库与生成脚本、网页与安卓 v3.3.1 参考源码）。

## 2026-12-31 1.35.0 小羊动作生态（天气/晃动/戳戳/无聊原地动作）+ 语音播报开关
- 用户要求：小羊加天气联动动作（天冷哈气搓手、下雪打雪仗/cos雪人、下雨打伞）、晃动手机眼冒金星、戳它互动（捂肚子等）、无聊原地动作（转圈圈等），并在「我的」新增语音开关（开屏/控车独立控制）。
- `MascotSpriteView.swift` 新增 `MascotAction`（23 个动作）与完整 CoreGraphics 姿态/道具/粒子绘制：
  - 天气环境池 `ambientPool(weather:outsideTempC:)`：车外温度 ≤12℃ 或雪天触发 `.shiverCold`（白雾哈气+搓手+发抖）；雪天 `.snowballFight`（抛物线雪球+溅射）/`.snowmanCos`（雪人身体+纽扣+围巾+胡萝卜鼻+毛线帽）；雨天 `.umbrella`（四瓣伞面+弹开雨滴）；晴天 `.sunnyStretch`（伸懒腰+阳光星）；阴/雾 `.foggyScarf`。天气或温度变化立即切换，之后按池轮播。
  - 无聊原地动作池 `boredomPool`：`.spin`、`.headTilt`、`.lookAround`、`.flutter`、`.hop`、`.bubble`、`.sleepyYawn`，轮播间隙随机穿插，纯动作不弹气泡不发声。
  - 传感器：`CMMotionManager` 加速度计（无需授权，3 秒节流）检测晃动 → `.dizzyStars`（×眼+旋转金星+摇摆）。
  - 互动：`pokeInteraction()` 戳小羊随机 `.tummyHold/.giggle/.jumpJoy/.spin/.sleepyYawn/.heart`，附带趣味气泡与 `.interaction` 分类同音色语音；开屏 `.greeting`；控车结果 `.cheer/.facepalm`。
- 语音开关：`AppSettings` 新增 `voiceEnabled`、`openingVoiceEnabled`、`commandVoiceEnabled`、`otherVoiceEnabled`（默认全开，兼容旧存档）；`VoiceAnnouncementCenter.AnnouncementCategory` 按分类过滤；「我的」新增「语音播报」总开关与三个子开关，保存即发 `.voiceSettingsDidChange` 停止当前播报。主控 toast 归入 `.command`，开屏汇报归入 `.opening`，其他页面与戳小羊归入 `.general/.interaction`。
- 版本 1.34.0(167) → 1.35.0(168)。

## 2026-12-31 1.35.0 春节彩蛋（农历除夕~初七换装 + 分日期同音色祝福）
- 新增 `SpringFestivalEasterEgg.swift`：用系统 `Calendar(identifier: .chinese)` + `Asia/Shanghai` 时区读取农历，自动识别腊月最后一天（29/30 按当月实际天数）为除夕，正月初一 00:00~00:59 为「新年」，初一~初七逐日祝福；闰月不误判，无需联网。
- 新增 9 条同音色神经祝福语音（`spring_chuxi` / `spring_xinnian` / `spring_chuyi` ~ `spring_chuqi`），`zh-CN-XiaoxiaoNeural` +10%/+30Hz，与原 8 条及 350 条短语库完全一致，写入 `voice_phrases.json`（现 359 条），整段命中本地 MP3 零延迟。
- 开屏首次汇报置顶春节祝福文字气泡 + 拜年动作 + 语音（受「开屏语音播报」开关控制）；跨过除夕 0 点 / 逐日切回前台时自动播报当日祝福。
- `MascotSpriteView` 春节整套换装（精致版）：渐变红棉袄（金滚边、斜襟盘扣、胸前菱形金「福」斗方、下摆流苏、蓬松白毛领与白毛袖口、白毛边小红靴）+ 六瓣金线瓜皮帽（帽正、金绒球光芒）+ **左手金轴头「新春平安」春联卷轴** + **右手竹节竹竿与竹叶、三串饱满红金鞭炮与引线火花**；新增 `.coupletWave`（举对联拜年）与 `.firecrackerPop`（鞭炮噼啪+金花红纸屑）动作，并入天气轮播与无聊动作池。
- 预览开关：`AppSettings.springPreviewEnabled`（默认关），「我的」页「春节装扮预览」仅对 `SpringFestivalEasterEgg.isPreviewOwner`（手机号 18595464954）显示并生效，方便节前真机验收春节服装与祝福语音；其他账号不显示入口且不生效，自动换装仍严格只在除夕~初七（每 60 秒核对农历，跨日自动撤装/换装）。

### 1.35.0 构建交付（b52821153737）
- 编译修复 5 处：`wingFlap` 恢复默认扇动初值、`CGFloat(-26) - CGFloat(s) * 0.5` 避免 Int/Double 混算、`CGContext.fillRect` 改为 `addRect + fillPath`、iOS 15 兼容农历闰月判定（改用 `DateFormatter` 农历月份名「闰」前缀，不依赖 iOS 17 的 `isLeapMonth`）。
- 交付 IPA：`/workspace/CarRemote-1.35.0-小羊动作生态+语音播报开关-b52821153737.ipa`（49,950,777 bytes；1.35.0(168)，368 条 MP3 含 9 条春节祝福、`voice_phrases.json`、`EdgeGECToken.js`、`mascot_lamb.png` 全部入包）。
- 同步更新全套源码包：`/workspace/CarRemote-1.35.0-小羊精灵动作与神经语音全套源码.zip`（422 文件，含精致版春节装扮、站主账号专属预览开关与效果预览图）。

## 2026-12-31 1.35.1 小羊表情叠加修复（无五官底图 + 单套重绘）
- 用户反馈：所有动作表情都像在原来的脸上又贴了一层，等于「两个表情」叠加（原图大眼睛/腮红还在，上面又画了一层笑眼/×眼/Zzz）。
- 根因：`mascot_lamb.png` 本身是带完整五官的成品形象图，`drawActionOnBody` 直接在原图上用代码叠画眼睛、腮红、嘴，旧五官从未被擦除。
- 修复：
  - 新增无五官底图 `CarRemote/Resources/mascot_lamb_blank.png`（261×302，对眼睛/腮红/嘴区域做 OpenCV inpaint + 羽化，保留原脸部肤色、轮廓、羊毛与围巾）。
  - `MascotSpriteView.swift`：`MascotCanvas` 加载 `lambBlank`，`act != .idle` 时统一用无五官底图画身体，`drawActionOnBody` 在空白脸上重绘**唯一一套**表情；`.idle` 仍用原图成品脸。
  - 五官基准对齐原图：`faceCX=-1.3`（底图脸略偏左）、`eyeDX=8.2`、`eyeY=-5.2`，腮红 `faceCX±11.2`；新增 `drawSmileMouth`（ω 微笑 / 张嘴笑+小舌头 / 打哈欠）与 `drawRoundEyes`（圆眼高光、视线可左右），`drawSmileEyes` 改为弯弯笑眼。
  - 逐动作配套：寒冷/阴雾/下雨（笑眼+围巾+腮红）；雪人（胡萝卜鼻替代嘴、红围巾、毛线帽）；捂肚子（张嘴笑+搓肚）；害羞（捂脸+张嘴笑）；比心（胸前合手）；晃动（×眼+圆张嘴+腮红）；打哈欠（闭眼弧+张嘴）；捂脸（手盖右眼+左圈眼）；放鞭炮（捂耳朵）；打雪仗；歪头/左顾右盼（圆眼+视线跟随）；其余欢呼/蹦跳/欢迎/伸懒腰/转圈/扑棱/小跳/吹泡泡/拜年（笑眼+对应嘴型）。
- 版本 1.35.0(168) → **1.35.1(169)**；CI `52900069809` 首轮编译通过（Archive + 导出 + 上传产物）。
- 交付 IPA：`/workspace/CarRemote-1.35.1-小羊表情叠加修复-单套五官-b52900069809.ipa`（50,059,905 bytes；1.35.1(169)，`mascot_lamb_blank.png`/`mascot_lamb.png`、368 条 MP3、`voice_phrases.json`、`EdgeGECToken.js` 已核验入包）。

## 2026-12-31 1.36.0 巨魔 / iOS 15.3.1 兼容（小组件下探 15.0 + 控车无执行修复）
- 用户反馈：巨魔用户点控车功能不会执行命令，同时桌面没有小组件，系统 iOS 15.3.1。
- 根因定位：
  1) `project.widget.yml` 里 `CarWidget.deploymentTarget = "16.0"`（1.35.1 IPA 解包已确认 `CarWidget.appex/Info.plist` 的 `MinimumOSVersion = 16.0`），iOS 15.3.1 装完系统根本不识别小组件；
  2) 小组件视图 / Intent 直接引用 iOS 16+ 的 AppIntents、accessory 家族、`.widgetAccentable()`；
  3) iOS 15 上系统 `.alert` 与同视图链多个 `.sheet` 共存时会静默不弹，高危指令确认层消失，看起来像「点控车没反应」；
  4) `DashboardViewModel.run` 在凭据为空时静默 `return`，无任何提示；
  5) 巨魔 / 免签环境没有 App Group、没有共享钥匙串权限，`SharedStore` 原有共享通道全部失效，登录态每次冷启动丢失。
- 修复：
  - `project.widget.yml`：`CarWidget.deploymentTarget` 从 16.0 下探到 **15.0**；`project.yml` 版本升 **1.36.0 (170)**。
  - `CarWidgetBundle.swift`：按 `#available(iOSApplicationExtension 16.0, *)` 注册 `CarQuickControlWidget`；`CarRemoteWidget.supportedFamilies` 在 iOS 15 仅返回主屏 `[.systemSmall, .systemMedium, .systemLarge]`，iOS 16+ 追加锁屏 accessory；`WidgetContainerBackground` 的 accessory 判定加可用性保护。
  - `WidgetViews.swift`：拆 `modernBody`/`legacyBody`；新增 `compatWidgetAccentable()`；`widgetActionButton` 与 `QuickControlButtonsInteractive` 标注 16+；新增 `QuickControlButtonsLink`（iOS 15 五个按钮全部走 `carremote://widget?cmd=` 深链回主 App）；共用 `WidgetSlotLabel` 保持外观一致；所有锁屏专属视图加 `@available(iOSApplicationExtension 16.0, *)`。
  - `WidgetIntents.swift` / `WidgetFullIntents.swift`：9 + 23 个 AppIntent 与 `widgetDialog` 全部标注 `@available(iOSApplicationExtension 16.0, *)`，避免 iOS 15 部署目标下链接高版本 API。
  - 新增 `ConfirmOverlay`（`Components.swift`）：自定义二次确认层替代系统 `.alert`（44pt 触控目标、遮罩取消、`.isModal` 无障碍标记，支持 `showsCancel` 模式）；`DashboardView` 高危指令确认、`CarRemoteApp` 小组件深链确认与执行结果提示全部改用该层，彻底规避 iOS 15 `.alert` 静默失效。
  - `SharedStore.swift`：新增第四通道本机沙盒 `Application Support/CarRemoteLocal`（凭据、设置、车况快照读写与清空），诊断信息新增「本机存储」与「本机存储可读写」；新增 `appendControlLog(_:)` / `controlLogText()` 保留最近 60 条控车链路记录（不记 PIN/令牌）。
  - `DashboardViewModel.swift`：凭据为空不再静默返回，改为明确 toast + 写日志；命令开始、返回、异常均记录控车日志。`AppState.confirmWidgetCommand()` 的小组件深链控车同样记日志。
  - `SettingsView.swift`：`WidgetDiagnosticsPage` 新增「最近控车记录」Section 并随「刷新诊断」同步更新。
  - `README.md` 同步小组件 iOS 15.0+ 支持矩阵、四通道数据共享与巨魔排障说明。
- CI `52964394525` 首轮编译通过（Archive + 导出 + 上传产物）。
- 交付 IPA：`/workspace/CarRemote-1.36.0-巨魔iOS15兼容+控车修复-b52964394525.ipa`（50,078,518 bytes）；解包核验主 App 与 `CarWidget.appex` 均为 `1.36.0 (170)`、`MinimumOSVersion = 15.0`、`com.apple.widgetkit-extension`，368 条 MP3、`voice_phrases.json`、`EdgeGECToken.js`、`mascot_lamb.png`、`mascot_lamb_blank.png` 全部入包，无 `embedded.mobileprovision`（未签名，适合巨魔/全能签重签）。
