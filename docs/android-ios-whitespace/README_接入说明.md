# 安卓照 iOS 留白对齐 + 全局界面大小（可选附加）

> **方向澄清（本版已重做）**：以 **iOS CarRemote 1.30.0 的留白为唯一基准**，把安卓往「留白更大、更舒展」的方向改。
> 上一版把「全局缩小」放主位、还缩小了天空层（`340dp→318dp`）、隐藏提示、压缩顶部留白，方向不对，本版已全部纠正：
> - **天空层 340dp 保持不动**（iOS 同为 340pt，绝不再缩）
> - **car3dHint 保留**，顶部 `marginTop 8dp` 保留，不压缩任何留白
> - **全局界面大小降级为独立可选附加项**，默认 100% 就是 iOS 留白基准；即使开启 80%，车模区/天空层也按逻辑屏高重算，视觉留白比例仍恒等于 iOS 100%
> - 本包**不改 iOS**，不把 iOS 往安卓的紧凑比例拉

对照见 `03_效果对照/iOS留白基准与安卓现状对照.png`。

---

## 一、iOS 留白基准 vs 安卓现状 vs 本包目标

基线：iOS iPhone 15 Pro `393×852pt`；安卓 `1080×2400 → 360×800dp`。

| 项目 | iOS 基准 | 安卓 v3.2.2 现状 | 本包目标（照 iOS 加大留白） |
|---|---|---|---|
| 车模舞台高度 | `366pt` = **42.96%** 屏高 | `carGLView 150dp` / `cloudCarView 170dp` = **18.8% / 21.3%** | `逻辑屏高 × 0.43`（800dp 屏 → **344dp**） |
| 车模本体视觉高度 | ≈ 舞台 × **0.55**（约 200pt），上下留白各 ≈ 22.5% | 几乎贴满 150/170dp 小框，留白很小 | **保持 ≈ 舞台 × 0.55**，相机按 `baseH=358` 补偿，舞台多出的高度全部变留白 |
| 天气天空层 | `340pt` | `340dp` | **340dp 保持不动**（不得缩小） |
| 车模横向 | 全幅出血 = 屏宽；内层 `screen - 24pt` | 被外层 16dp padding 夹住 | `carModelFrame` 左右 `-16dp` 全幅出血；小羊内缩 `16dp` |
| 车模顶部留白 | `.padding(.top, 4)` | `marginTop 8dp` | **保持 8dp**，不压缩 |
| 车模提示 `car3dHint` | 无 | 有，占一行 | **保留原样**，不靠隐藏它来腾空间 |
| 状态胶囊 | 距车模 `+10pt`，内边距 `h10/v6` | `minHeight 20dp`、无上边距 | `marginTop 10dp`、`minHeight 26dp` |
| 卡片竖向间距 | `VStack(spacing: 12)` | 6dp / 8dp 混用 | 统一 **12dp** |
| 卡片内上下 padding | 快捷 14pt / 更多控车 16pt | 6dp / 10dp / 12dp | 车况 **14dp** / 快捷 **14dp** / 其余 **16dp** |
| 卡片大标题 | 14pt Bold | 17sp Bold | **15sp Bold**（贴近 iOS 14pt） |

**最关键的一点**：车模舞台从 170dp 提到 344dp 时，**车模本体不能跟着放大 2 倍**，否则留白比例完全没变。
iOS 用 `stageBaseHeight = 358` 做相机距离补偿（`DashboardView.swift:426-438`），舞台加大后车模视觉尺寸恒定，多出的空间变成上下留白。
安卓侧由 `IosWhitespaceMetrics.carViewportParams()` 输出 `&baseH=358&fit=0.55&carH=...`，供云端 three.js URL 或原生 GL 相机使用。

---

## 二、接入 A：照 iOS 留白对齐（主改动，约 10 分钟）

### 文件清单

| 文件 | 作用 |
|---|---|
| `01_照iOS留白对齐/参数/ios_whitespace_metrics.json` | iOS 基准 / 安卓现状 / 安卓目标全部数值 |
| `01_照iOS留白对齐/源码/IosWhitespaceMetrics.kt` | 按逻辑屏高设置车模区 43%、天空层 340dp 不动、相机取景补偿、全幅出血、小羊内缩 |
| `01_照iOS留白对齐/接入片段/fragment_home_xml_修改.diff` | 对原版 `fragment_home.xml` 的精确留白改动集 |
| `01_照iOS留白对齐/接入片段/fragment_home_照iOS留白版.xml` | 已改好的完整版，可直接替换对照 |
| `01_照iOS留白对齐/接入片段/fragment_home_原版.xml` | 安卓 v3.2.2 原版备份，便于 diff |
| `01_照iOS留白对齐/接入片段/HomeFragment_留白适配.kt` | `onViewCreated` 接线与相机参数注入 |
| `04_iOS原版参数/iOS_原版缩放与车模区.swift` | iOS 原版代码与数值对照 |

### 接入步骤

1. 按 `fragment_home_xml_修改.diff` 改 `res/layout/fragment_home.xml`（或直接对照 `fragment_home_照iOS留白版.xml`）：
   - `carGLView` / `cloudCarView`：`150dp / 170dp → 344dp`，`carFallbackImg`：`90dp → 189dp`
   - `weatherSkyView`：**保持 `340dp` 不动**
   - `carModelFrame`：左右 `-16dp` 全幅出血，`marginTop 8dp` 不变，`clipChildren="false"`
   - `mascotSprite`：左右 `16dp` 内缩
   - `car3dHint`：**保留不动**
   - `carStateTags`：`marginTop 10dp`、`minHeight 26dp`
   - 各卡片 `marginTop → 12dp`、`paddingVertical → 14/14/16dp`、大标题 `17sp → 15sp`
2. 拷入 `IosWhitespaceMetrics.kt`，在 `HomeFragment.onViewCreated` 末尾按 `HomeFragment_留白适配.kt` 接线：
   - `root.doOnLayout { applyAll() }`
   - 把 `carViewportParams()` 的 `&baseH=358&fit=0.55` 追加到云端 three.js 加载 URL；原生 GL 则据此设相机距离，使车模投影高度 ≈ 舞台高 × 0.55。
3. 验收：车模区视觉占比 ≈ 43%，车模本体不变大、上下留白明显增加，天空层 340dp 覆盖头部与车模区，与 iOS 观感一致。

---

## 三、接入 B：全局界面大小（iOS 同构功能，可选附加，约 15 分钟）

与 iOS「我的 → 界面大小」完全同构：100% / 95% / 90% / 85% / 80% 五档，即时生效、持久化、重启恢复、底部 TabBar 始终可点。

- **原理**：iOS `applyUIScale` 把 `window.bounds` 放大到 `screen/scale`，再用 `transform` 等比缩回，`center` 固定屏幕中心；安卓 `ScaleHostFrameLayout` 在 `onMeasure` 把逻辑尺寸除以 `scale`，再设 `scaleX=scaleY=scale`、`pivot=(0,0)`。**只缩放不改测量尺寸会四周留黑边且一屏内容不变多。**
- **与留白的关系**：缩放档位变化时 `IosWhitespaceMetrics.apply()` 按 `host.height / density`（缩放后的逻辑屏高）重算车模区，所以 80% 时视觉占比仍是 iOS 的 43%，不会把留白压小；天空层始终 `340dp × 1/scale` 逻辑补偿。

| 文件 | 作用 |
|---|---|
| `02_全局界面大小_可选附加/源码/UiScaleController.kt` | 5 档、0.5~1.5 夹取、SharedPreferences 持久化、订阅 |
| `02_全局界面大小_可选附加/源码/ScaleHostFrameLayout.kt` | 缩放宿主：测量放大 + 等比缩回 + 安全区 `1/scale` 补偿 |
| `02_全局界面大小_可选附加/源码/UiScaleSettingsPage.kt` | 「界面大小」设置页，文案与 iOS 逐字一致 |
| `02_全局界面大小_可选附加/参数/ui_scale_options.json` | 全部参数 |
| `02_全局界面大小_可选附加/接入片段/Activity_自动包壳接入.kt` | BaseActivity 自动包壳，不改任何现有 XML 根节点 |
| `02_全局界面大小_可选附加/接入片段/我的页入口.kt` | 「我的」页入口行代码 |

若暂时不想加全局缩放：只接入 A 即可，`HomeFragment_留白适配.kt` 里去掉 `UiScaleController.observe(...)` 一行。

---

## 四、验收清单

- [ ] 控车页默认 100% 时车模区 ≈ 43% 屏高，车模本体大小与改前接近，**上下留白明显比改前大**
- [ ] 天空层仍为 340dp，无矩形补丁/断层；`car3dHint` 仍在；顶部 8dp 留白未压缩
- [ ] 卡片间距统一 12dp，车况/快捷/其余卡片内边距分别为 14/14/16dp，大标题 15sp
- [ ] 小羊在车旁随机落位，左右内缩 16dp，不挡车模手势
- [ ] （可选）「我的 → 界面大小」5 档生效，切 80% 后车模区视觉占比仍 ≈ 43%，底部 TabBar 可见可点，杀进程重开保持档位
