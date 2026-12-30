# 安卓全局缩小 + 控车页布局对齐（对齐 iOS CarRemote 1.30.0）

这份包给安卓端补两件事，**互不依赖、可按顺序分别接入**：

1. **全局界面大小**：与 iOS「我的 → 界面大小」完全同构的 100% / 95% / 90% / 85% / 80% 五档缩放，即时生效、持久化、重启恢复、底部 TabBar 始终可点。
2. **控车页布局整理**：解决「iOS 车模区留白大、安卓小」——把安卓车模区从 `150/170dp（≈21% 屏高）` 提到 `逻辑屏高 × 0.43（≈43%，与 iOS 366pt/852pt 一致）`，并统一卡片间距、留白与全幅出血。

效果对照见 `03_效果对照/iOS与安卓比例对照.png`。

---

## 一、量化的双端差异

基线：iOS iPhone 15 Pro `393×852pt`；安卓 `1080×2400 → 360×800dp`。

| 项目 | iOS 现状 | 安卓 v3.2.2 现状 | 目标（本包） |
|---|---|---|---|
| 车模舞台高度 | `366pt` = **42.96%** 屏高（fullBleed 358pt） | `carGLView 150dp` / `cloudCarView 170dp` = **18.8% / 21.3%** | `逻辑屏高 × 0.43`（800dp 屏 → 344dp；缩到 80% → 430dp） |
| 车模横向 | 全幅出血 = 屏宽；内层 `screen - 24pt` | `match_parent`，但被外层 16dp padding 夹住 | `carModelFrame` 左右 `-16dp` 全幅出血，小羊内缩 `16dp` |
| 天气天空层 | `340pt`（比车模区少 26pt） | `340dp`（固定值，缩到 80% 后比例失调） | `车模区 - 26dp`，随逻辑屏高动态重算 |
| 车模下方提示 | 无（直接状态胶囊） | `car3dHint` 11sp 占一行 | 隐藏，回收约 17dp |
| 状态标注 | 距车模区 `+10pt`，胶囊 `h10/v6`，文字 11pt、圆点 6pt | `minHeight 20dp`、无上边距 | `marginTop 10dp`、`minHeight 26dp` |
| 卡片竖向间距 | `VStack(spacing: 12)` | `marginTop 6dp / 8dp` 混用 | 统一 `12dp` |
| 卡片内上下 padding | 车况 16pt / 快捷 14pt / 更多控车 16pt | 6dp / 10dp / 12dp | 10dp / 14dp / 14dp |
| 卡片大标题 | 14pt Bold | 17sp Bold | 15sp Bold |
| 全局缩小 | 5 档，窗口 bounds/transform | 无 | 5 档，`ScaleHostFrameLayout` 与 iOS 同构 |

---

## 二、接入 A：全局界面大小（约 15 分钟）

### 原理（与 iOS 严格同构）

iOS 的写法（`Compatibility.swift:56`）：

```swift
window.bounds = CGRect(origin: .zero,
                       size: CGSize(width: screen.width / clamped,
                                    height: screen.height / clamped))
window.transform = CGAffineTransform(scaleX: clamped, y: clamped)
window.center = CGPoint(x: screen.midX, y: screen.midY)
```

安卓对应实现（`01_全局缩放/源码/ScaleHostFrameLayout.kt`）：

```kotlin
override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
    val logicalW = (MeasureSpec.getSize(widthMeasureSpec) / scale).roundToInt()
    val logicalH = (MeasureSpec.getSize(heightMeasureSpec) / scale).roundToInt()
    scaleX = scale; scaleY = scale; pivotX = 0f; pivotY = 0f
    super.onMeasure(
        MeasureSpec.makeMeasureSpec(logicalW, MeasureSpec.EXACTLY),
        MeasureSpec.makeMeasureSpec(logicalH, MeasureSpec.EXACTLY)
    )
}
```

> **核心坑**：只设置 `scaleX/scaleY` 而不放大 `onMeasure` 尺寸，缩小后四周会留黑边、一屏显示内容不会变多；反过来只改尺寸不缩放则会溢出屏幕。两者必须成对，且 `pivot` 固定 `(0, 0)` 才不会右下偏移、底部 TabBar 不会被推出屏幕。

### 文件清单

| 文件 | 作用 |
|---|---|
| `01_全局缩放/源码/UiScaleController.kt` | 单例：5 档、夹取 0.5~1.5、SharedPreferences 持久化、订阅通知 |
| `01_全局缩放/源码/ScaleHostFrameLayout.kt` | 缩放宿主：测量放大 + 等比缩回 + 系统安全区 `1/scale` 补偿 |
| `01_全局缩放/源码/UiScaleSettingsPage.kt` | 「界面大小」设置页，纯代码构建，文案/选项与 iOS 逐字一致 |
| `01_全局缩放/参数/ui_scale_options.json` | 全部参数 |
| `01_全局缩放/接入片段/Activity_自动包壳接入.kt` | 在 Application / BaseActivity 里一次性自动包壳的样板 |
| `01_全局缩放/接入片段/我的页入口.kt` | 「我的」页入口行代码 |
| `04_iOS原版关键代码/iOS_原版缩放与车模区.swift` | iOS 原版代码对照 |

### 接入步骤

1. 把 `01_全局缩放/源码/` 下 3 个 Kotlin 文件拷到 `com.changan.kongche.ui.scale` 包。
2. `Application.onCreate` 调 `UiScaleController.init(this)`。
3. 按 `Activity_自动包壳接入.kt` 在 BaseActivity / MainActivity 覆写两个 `setContentView`，自动把现有内容搬进 `ScaleHostFrameLayout`（**不用改任何现有 XML 根节点**）。
4. 在「我的」页加一行入口（见 `我的页入口.kt`）：标题「界面大小」，副标题「整体缩放以一页显示更多内容 · 当前 XX%」。
5. 点进去展示 `UiScaleSettingsPage.create(context)`，即完成。

### 必须注意的三个坑

- **安全区补偿**：`ScaleHostFrameLayout` 默认 `compensateInsets = true`，会把系统栏 inset 除以 `scale` 再分发，否则缩到 80% 时顶部标题会被状态栏压住（等价于 iOS 的 safeAreaInsets 随 window.bounds 放大）。依赖 `androidx.core:core-ktx ≥ 1.7`；若你的工程更老且出现兼容问题，把它设 `false` 并给主页顶部补 `statusBarHeight` padding。
- **独立窗口不受影响**：Dialog / PopupWindow / Toast 走独立 Window，不会跟着 content 一起缩小，这是正常现象（iOS 同理，除非单独处理 dialog 的 decorView）。
- **不要二次缩放**：宿主已经做了一次 `scaleX/Y`，页面内不要再给根布局设缩放。

---

## 三、接入 B：控车页布局整理（约 10 分钟）

### 文件清单

| 文件 | 作用 |
|---|---|
| `02_控车页布局对齐/参数/car_stage_metrics.json` | iOS / 安卓改前 / 安卓目标全部数值 |
| `02_控车页布局对齐/源码/CarStageMetrics.kt` | 按**缩放后的逻辑屏高**动态设置车模区、天空层、全幅出血、小羊内缩 |
| `02_控车页布局对齐/接入片段/fragment_home_xml_修改.diff` | 对现有 `fragment_home.xml` 的精确改动集 |
| `02_控车页布局对齐/接入片段/fragment_home_调整后.xml` | 已改好的完整版本，可直接替换对照 |
| `02_控车页布局对齐/接入片段/HomeFragment_车模区适配.kt` | `onViewCreated` 中调用与缩放联动的接线代码 |

### 接入步骤

1. 按 `fragment_home_xml_修改.diff` 改 `res/layout/fragment_home.xml`（或直接对照 `fragment_home_调整后.xml`）：
   - `weatherSkyView`：`340dp → 318dp`（运行时会按 `stageH - 26dp` 覆盖）
   - `carGLView` / `cloudCarView`：`150dp / 170dp → 344dp`
   - `carFallbackImg`：`90dp → 189dp`
   - `carModelFrame`：左右 `-16dp`、`marginTop 4dp`、`clipChildren="false"`
   - `mascotSprite`：左右 `16dp` 内缩（与 iOS `screenWidth - 32` 一致）
   - `car3dHint`：`visibility="gone"`
   - `carStateTags`：`marginTop 10dp`、`minHeight 26dp`
   - 各卡片 `marginTop → 12dp`、`paddingVertical → 10/14dp`、大标题 `17sp → 15sp`
2. 拷入 `CarStageMetrics.kt`，在 `HomeFragment.onViewCreated` 末尾按 `HomeFragment_车模区适配.kt` 接线：
   - `host.doOnLayout { CarStageMetrics.apply(...) }`
   - `UiScaleController.observe { ... }` 让缩放档位切换时重新按逻辑屏高取景
3. 若使用 3D 云车模，建议把 WebGL 渲染分辨率上限提到 `2.0×`，保持与 iOS 1.26.2 之后的高清档一致。

### 为什么车模区必须随「逻辑屏高」而不是物理屏高

缩到 80% 时，`ScaleHostFrameLayout` 的逻辑高度从 800dp 变为 1000dp，`resources.displayMetrics.heightPixels / density` 仍返回物理 800dp。若按物理高度算死 344dp，缩放后车模区视觉占比会变成 344×0.8 / 800 = 34.4%，和 iOS 的 43% 对不上。`CarStageMetrics` 用 `host.height / density`（逻辑 dp），保证任意档位下视觉占比恒为 43%。

---

## 四、验收清单

- [ ] 「我的 → 界面大小」显示 100/95/90/85/80% 五档与「恢复默认大小（100%）」，当前档有勾选
- [ ] 切到 80% 后：一屏能看到车模 + 车况卡 + 快捷控车 + 更多控车 + 车辆位置，底部 5 个 Tab 全部可见可点，没有右下偏移或裁切
- [ ] 状态栏没有被压住；旋转屏幕后依然铺满、无黑边
- [ ] 杀进程重开仍保持 80%；点「恢复默认大小」立即回到 100%
- [ ] 控车页车模区留白与 iOS 接近（约 43% 屏高）；小羊仍在车旁随机落位，不挡车模手势
- [ ] 120Hz 设备上滚动控车页不掉帧（缩放是静态 transform，不引入每帧开销）
