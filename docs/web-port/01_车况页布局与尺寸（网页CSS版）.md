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
