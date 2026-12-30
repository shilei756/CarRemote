# 车旁小羊精灵 · 网页版移植包（CarRemote Web）

与安卓 v3.2.2 / iOS 1.30.0 **逐参数对齐**的网页版实现：Canvas 2D 绘制，零第三方依赖，单文件 `mascot.js` + 一张 `mascot_lamb.png` 即可运行。

---

## 1. 效果与原理

| 元素 | 实现 | 参数（与安卓/iOS 一致） |
|---|---|---|
| 小羊本体 | `mascot_lamb.png` 原版素材，按比例绘制 | 宽 56px，高按原图比例（≈65px） |
| 淡青柔光 | 径向感线性渐变填充圆 | 半径 0.85×56 = 47.6px，色 `rgba(143,216,232,.12/.04/0)`，停靠点 0 / .55 / 1 |
| 双翼 | 代码绘制：3 片圆润羽片（二次贝塞尔）+ 描边 + 两道羽纹 | 24×16px，渐变 `#FFFFFF→#E9F9FB→#C8EDF2`，描边 `#9ED8DE` 1.1px，扇动 12°~34° |
| 呼吸/摇摆 | `scale` + `rotate` | 呼吸 ±2.2%（2.3 rad/s），摇摆 ±5.5°（0.46 rad/s） |
| 水平漂移 | `sin` | 幅度 8~15px（左侧）/ 6~12px（右侧），频率 0.46 rad/s |
| 上下浮动 | `sin` | 幅度 3~6px，频率 1.15 rad/s |
| 落位 | 每次打开随机左/右安全区 | 左区 x∈[32, 0.28W]，y∈[10%,40%]；右区 x∈[0.72W, W-32]，y∈[36%,60%]（下移避让右上按钮） |
| 气泡 | 圆角矩形 + 指向小羊的小尖角 | 圆角 10px，底 `rgba(255,255,255,.96)`（夜间 `rgba(24,28,35,.96)`），描边 `#E4E9F0`，字号 11.5px，行高 1.18，最大宽 172px |
| 气泡时序 | 9 秒后 700ms 淡出，点击小羊换一句 | 同安卓 |
| 点击判定 | 仅命中本体矩形才消费事件，其余穿透 | ±0.62×宽、±0.58×高 |

---

## 2. 文件清单

```
CarRemote-Web小羊精灵-移植包/
├── mascot.js                 ← 核心实现（唯一必需文件）
├── mascot_lamb.png           ← 原版小羊素材（安卓 drawable-nodpi 同款）
├── README_接入说明.md         ← 本文件
├── 接入片段/
│   ├── index.html_插入片段.html   ← 页面里要加的两行
│   └── app.js_调用片段.js         ← 业务代码里要加的几行
└── 参考源码/
    ├── Android/MascotSpriteView.kt     ← 安卓原版（Canvas 绘制）
    ├── Android/MascotTipProvider.kt    ← 安卓原版（文案池）
    └── iOS/MascotSpriteView.swift      ← iOS 1.30.0 原版（UIGraphics 绘制）
```

---

## 3. 接入步骤（三步）

### 第 1 步：把文件放进站点目录

```
你的站点/
├── index.html
├── app.js
├── mascot.js            ← 复制进去
└── mascot_lamb.png      ← 复制进去
```

### 第 2 步：index.html 加一个图层容器

在 `</body>` 之前、`<script src="app.js">` 之前插入（见 `接入片段/index.html_插入片段.html`）：

```html
<!-- 车旁小羊精灵图层：覆盖整个 App，pointer-events:none 不挡任何操作 -->
<div id="mascotLayer" class="mascot-layer"></div>
```

并在 `<head>` 里加样式（也可写进 style.css）：

```css
.mascot-layer {
  position: fixed;
  inset: 0;                      /* 覆盖整个视口 */
  pointer-events: none;          /* 不拦截滚动/点击 */
  z-index: 60;                   /* 盖在卡片之上、弹层之下，按需调整 */
}
```

> 若只想让小羊出现在「控车页」，把 `position: fixed` 改为 `position: absolute`，并把容器放进控车页 section 内部（需该 section 有 `position: relative`）。

### 第 3 步：app.js 里初始化并喂数据

```js
// 1) 初始化（登录进入 App 之后即可）
const mascot = new CarMascot({
  container: document.getElementById('mascotLayer'),
  image: 'mascot_lamb.png',
  theme: 'auto',                 // auto 跟随系统深浅色
  tankCapacityL: 50              // 油箱容积(L)，用于把「升」换算成百分比
});
mascot.start();

// 2) 车况刷新后同步给小羊
//    在你现有的 renderStatus() / renderFuelMaint() 末尾调用：
mascot.setStatus(S.status);

// 3) 可选：接天气（没有天气模块就不接，小羊会自动跳过天气类文案）
CarMascotTip.fetchWeather(39.9042, 116.4074).then(w => {
  if (w) mascot.setWeather(w.kind);
});

// 4) 可选：油箱容积按车型覆盖
// mascot.setTankCapacity(55);
```

完整片段见 `接入片段/app.js_调用片段.js`。

---

## 4. API

| 方法 | 说明 |
|---|---|
| `new CarMascot(opt)` | `opt`：`container`(必填)、`image`、`status`、`weather`、`tankCapacityL`、`theme`(`auto/light/dark`)、`bubbleMs`(9000)、`fadeMs`(700)、`storageKey`(`carremote.mascot.tips`)、`showHotzone`(true) |
| `.start()` / `.stop()` / `.destroy()` | 启动 / 暂停 / 销毁（销毁会移除 DOM 与监听） |
| `.setStatus(obj)` | 更新车况，立即影响后续文案 |
| `.setWeather('rain')` | `clear / cloudy / overcast / fog / rain / snow` |
| `.setTankCapacity(l)` | 油箱容积（L） |
| `.nextTip()` | 手动换一条气泡文案（点击小羊内部已自动调用） |
| `CarMascotTip.buildTips(status, weather, tank)` | 单独取文案数组，便于调试 |
| `CarMascotTip.fetchWeather(lat, lon)` | 可选：Open-Meteo 免 key 天气，返回 `{kind, temp}` |

---

## 5. 车况字段映射（网页端 → 文案）

小羊文案**只用真实车况**，缺字段就少说一条，不会瞎编。字段名兼容你 `app.js` 里已经在用的取值：

| 文案 | 依赖字段（按顺序取第一个有效值） |
|---|---|
| 天气 | `environmentalTemp` / `outsideTemp` / `vehicleTemperature` |
| 油量 | 优先 `fuelLeftover` / `fuelLeftLiters` / `oilLeftover`（升，用 `tankCapacityL` 换算 %）；否则 `fuelLevel` / `oilLevel` / `fuelPercent` / `soc` / `batterySoc` 等（已是 %） |
| 续航 | `drivingRange` / `remainingRange` / `remainedOilMile` / `endurance` / `fuelRange` |
| 电瓶 | `batteryVoltage` |
| 空调 | `air.temperature` → `airConditioningSetTemperature` / `acSetTemperature` → `vehicleTemperature` |
| 总里程 | `mileage` / `totalMileage` / `odometer` / `mileAge` |
| 上次行程 | `tripMileage` + `tripOil`（两个都有才出） |
| 一切正常 | 无任何车门/车窗/机盖/后备箱/天窗开启，且 `fireStatus`=0（熄火） |
| 时段问候 | 无需数据，按当前小时 |

「一切正常」的判定字段：`leftFrontDoorStatus`、`rightFrontDoorStatus`、`leftRearDoorStatus`、`rightRearDoorStatus`、`sunroof`、`trunk`、`hood`、`leftFrontWindowStatus`、`rightFrontWindowStatus`、`leftRearWindowStatus`、`rightRearWindowStatus`、`fireStatus`。
> 判定口径与你车况页 `fmtOpen` 一致：**1 = 开启**。

---

## 6. 文案池（与安卓逐字一致）

| key | 文案 |
|---|---|
| weather | 今天晴天/多云/阴天/有雾/下雨/下雪，{温度}℃，+ 天气后缀 |
| fuel | 油箱还剩 X（Y%），该带我加餐啦咩～ / 油箱还有 X（Y%），能量满满～ |
| range | 续航只剩 X km，记得早点加油哦～ / 续航还有 X km，想去哪都妥妥的咩～ |
| voltage | 电瓶 X V，我精神着呢咩～ |
| ac | 车内空调 X℃，舒舒服服～ |
| odometer | 总里程 X km，陪你走了好远好远咩～ |
| trip | 上次跑了 X km、油耗 X L，真棒～ |
| allok | 车门车窗都关好啦，一切正常咩～ |
| greet | 夜深啦 / 早上好呀 / 中午好咩 / 下午好呀 / 晚上好咩 |

去重规则：把已用过的 key 存 `localStorage`（默认键 `carremote.mascot.tips`，只留最近 3 条），下次优先从未出现过的里抽；全部用完则避开上一条。默认兜底文案：`咩～今天也要平安出行哦`。

---

## 7. 性能与交互要点

1. **不挡操作**：画布 `pointer-events:none`；只有小羊本体上方有一个透明热区（`pointer-events:auto`）跟着移动，点击才换文案，页面滚动、下拉刷新、按钮全部不受影响。
2. **离开页面自动暂停**：`document.visibilitychange` 隐藏时 `cancelAnimationFrame`，回来再恢复，不占后台资源。
3. **DPR 上限 2**：`canvas` 按 `min(devicePixelRatio, 2)` 放大，兼顾清晰与开销。
4. **每帧只重绘一处**：整页 clear + 画柔光/翅膀/主体/气泡，元素量小，实测 60fps 无压力。
5. **深色模式**：`theme:'auto'` 跟随 `prefers-color-scheme`，文字 `#E7EAEF`、气泡 `rgba(24,28,35,.96)`、描边 `#2E3644`；也可手动传 `'light'/'dark'`。
6. **位置只随机一次**：窗口尺寸变化时按新宽度重算落点，避免拉伸变形。

---

## 8. 常见问题

- **小羊不显示**：确认 `mascot_lamb.png` 与页面同目录（或给对路径）；看控制台是否有「小羊图片加载失败」。
- **被弹层遮住**：`z-index` 调大，或在 sheet 打开时调用 `mascot.stop()`。
- **点不到**：热区 `pointer-events:auto`；若父容器是 `pointer-events:none`，热区仍可点（逐元素判定），但父级不能有 `overflow:hidden` 裁掉。
- **油量百分比不对**：网页端若拿不到「升」，直接给百分比字段即可；若要按升算，务必传对 `tankCapacityL`。
- **想要更多文案**：改 `mascot.js` 里 `buildTips()`，照现有 `out.push({key, text})` 加即可，key 保持唯一。

---

## 9. 与安卓/iOS 的差异（只有这些，其余完全一致）

| 项 | 安卓/iOS | 网页版 |
|---|---|---|
| 绘制 | Android Canvas / iOS UIGraphics | HTML5 Canvas 2D |
| 动画驱动 | ValueAnimator / CADisplayLink | requestAnimationFrame |
| 单位 | dp / pt | CSS px（56px 与 56dp 同视觉） |
| 最近提示存储 | SharedPreferences / UserDefaults | localStorage |
| 天气来源 | 内置天气服务 | 默认不接；可选 Open-Meteo 免 key 接口 |
