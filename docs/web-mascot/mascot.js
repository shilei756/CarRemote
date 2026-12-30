/*!
 * CarRemote 网页版 · 车旁小羊精灵（mascot.js）
 * 与安卓 v3.2.2 / iOS 1.30.0 逐参数对齐（Canvas 2D，无第三方依赖）
 *
 * 用法：
 *   const mascot = new CarMascot({ container: document.getElementById('mascotLayer'), image: 'mascot_lamb.png' });
 *   mascot.start();
 *   mascot.setStatus(S.status);        // 车况对象（可选，字段见 README）
 *   mascot.setWeather('rain');          // 'clear'|'cloudy'|'overcast'|'fog'|'rain'|'snow'
 */
(function (global) {
  'use strict';

  // ===================== 天气枚举与文案池 =====================

  const WEATHER_DESC = {
    clear:    ['晴天', '天气不错，适合兜风咩～'],
    cloudy:   ['多云', '云朵软软的，出发吧～'],
    overcast: ['阴天', '天色阴凉，注意添衣咩～'],
    fog:      ['有雾', '雾气重，开车多留神咩～'],
    rain:     ['下雨', '出门记得带伞咩～'],
    snow:     ['下雪', '路面滑，慢一点开哦～']
  };

  const KEEP_RECENT = 3;          // 避开最近 3 条
  const DEFAULT_TANK = 50;        // 油箱容积兜底（L）
  const FALLBACK_TIP = '咩～今天也要平安出行哦';

  /** 0.## 保留最多两位小数，去掉尾部多余的 0 */
  function fmt(v) {
    if (v === null || v === undefined || isNaN(v)) return '';
    let s = Number(v).toFixed(2);
    if (s.indexOf('.') >= 0) s = s.replace(/0+$/, '').replace(/\.$/, '');
    return s;
  }

  function val(d, keys) {
    if (!d) return null;
    for (const k of keys) {
      const v = d[k];
      if (v !== undefined && v !== null && v !== '') return v;
    }
    return null;
  }

  function nested(d, parent, keys) {
    if (!d) return null;
    const p = d[parent];
    if (p && typeof p === 'object') {
      for (const k of keys) {
        const v = p[k];
        if (v !== undefined && v !== null && v !== '') return v;
      }
    }
    return null;
  }

  function num(v) {
    if (v === null || v === undefined || v === '') return null;
    const n = Number(v);
    return isFinite(n) ? n : null;
  }

  /** 车门/车窗等"开启"语义：1 = 开启（与网页端 fmtOpen 同口径） */
  function isOpen(v) {
    const n = num(v);
    return n !== null && n === 1;
  }

  /** 与首页「一切正常」判定同源：任一项开启/异常都算有动态 */
  function hasAlert(d) {
    if (!d) return false;
    const doorKeys = ['leftFrontDoorStatus', 'rightFrontDoorStatus', 'leftRearDoorStatus',
      'rightRearDoorStatus', 'sunroof', 'trunk', 'hood',
      'leftFrontWindowStatus', 'rightFrontWindowStatus', 'leftRearWindowStatus', 'rightRearWindowStatus'];
    for (const k of doorKeys) if (isOpen(val(d, [k]))) return true;
    // 发动机：fireStatus 0 = 熄火，非 0 = 启动
    const fire = num(val(d, ['fireStatus', 'engineStatus']));
    if (fire !== null && fire !== 0) return true;
    return false;
  }

  // ===================== 文案生成 =====================

  /**
   * 只用真实车况 / 天气数据生成 9 类提示。
   * @param {object} status 车况对象（键名兼容网页端 app.js 已有取值）
   * @param {string|null} weather 天气 kind
   * @param {number} tankCapacityL 油箱容积（L）
   * @returns {{key:string,text:string}[]}
   */
  function buildTips(status, weather, tankCapacityL) {
    const out = [];
    const d = status || {};

    // 1. 今日天气 + 真实车外温度
    const w = weather && WEATHER_DESC[weather] ? weather : null;
    if (w) {
      const desc = WEATHER_DESC[w][0];
      const suffix = WEATHER_DESC[w][1];
      const temp = num(val(d, ['environmentalTemp', 'outsideTemp', 'vehicleTemperature']));
      out.push({
        key: 'weather',
        text: temp !== null
          ? '今天' + desc + '，' + fmt(temp) + '℃，' + suffix
          : '今天' + desc + '，' + suffix
      });
    }

    // 2. 油量（优先升数换算百分比，缺失时直接用百分比字段）
    const liters = num(val(d, ['fuelLeftover', 'fuelLeftLiters', 'oilLeftover', 'remainOil']));
    let pct = null;
    if (liters !== null) {
      pct = liters / (tankCapacityL || DEFAULT_TANK) * 100;
    } else {
      const p = num(val(d, ['fuelLevel', 'oilLevel', 'fuelPercent', 'batteryLevel', 'soc', 'electricity',
        'batterySoc', 'powerBatterySoc', 'batteryCharge']));
      if (p !== null) pct = p;
    }
    if (pct !== null) {
      const clamped = Math.max(0, Math.min(100, pct));
      const pctText = '（' + Math.round(clamped) + '%）';
      const amount = liters !== null ? fmt(liters) + 'L' : '';
      out.push({
        key: 'fuel',
        text: clamped < 20
          ? '油箱还剩 ' + amount + pctText + '，该带我加餐啦咩～'
          : '油箱还有 ' + amount + pctText + '，能量满满～'
      });
    }

    // 3. 续航
    const range = num(val(d, ['drivingRange', 'remainingRange', 'remainedOilMile', 'endurance', 'fuelRange']));
    if (range !== null) {
      const km = fmt(range);
      out.push({
        key: 'range',
        text: range < 80
          ? '续航只剩 ' + km + ' km，记得早点加油哦～'
          : '续航还有 ' + km + ' km，想去哪都妥妥的咩～'
      });
    }

    // 4. 电瓶电压
    const volt = num(val(d, ['batteryVoltage']));
    if (volt !== null) out.push({ key: 'voltage', text: '电瓶 ' + fmt(volt) + 'V，我精神着呢咩～' });

    // 5. 空调温度（网页端优先取 air.temperature 设定温度）
    let ac = num(nested(d, 'air', ['temperature']));
    if (ac === null || ac < 10 || ac > 40) ac = num(val(d, ['airConditioningSetTemperature', 'acSetTemperature']));
    if (ac === null) ac = num(val(d, ['vehicleTemperature', 'cabinTemperature']));
    if (ac !== null) out.push({ key: 'ac', text: '车内空调 ' + fmt(ac) + '℃，舒舒服服～' });

    // 6. 总里程
    const odo = num(val(d, ['mileage', 'totalMileage', 'odometer', 'mileAge', 'totalOdometer']));
    if (odo !== null) out.push({ key: 'odometer', text: '总里程 ' + fmt(odo) + ' km，陪你走了好远好远咩～' });

    // 7. 上次行程 + 油耗
    const trip = num(val(d, ['tripMileage', 'lastTripKm']));
    const oil = num(val(d, ['tripOil', 'lastTripOilLiters']));
    if (trip !== null && oil !== null) {
      out.push({ key: 'trip', text: '上次跑了 ' + fmt(trip) + ' km、油耗 ' + fmt(oil) + ' L，真棒～' });
    }

    // 8. 全关且未启动
    if (status && !hasAlert(status)) {
      out.push({ key: 'allok', text: '车门车窗都关好啦，一切正常咩～' });
    }

    // 9. 时段问候
    const hour = new Date().getHours();
    let greet;
    if (hour < 6) greet = '夜深啦，早点休息哦咩～';
    else if (hour < 11) greet = '早上好呀，今天也要顺顺利利～';
    else if (hour < 14) greet = '中午好咩，记得按时吃饭～';
    else if (hour < 18) greet = '下午好呀，路上慢慢开～';
    else greet = '晚上好咩，今天辛苦啦～';
    out.push({ key: 'greet', text: greet });

    return out;
  }

  // ===================== 主体 =====================

  class CarMascot {
    /**
     * @param {object} opt
     *  container   必填，放置小羊的容器（position:relative，pointer-events:none）
     *  image       小羊 PNG 路径（默认 'mascot_lamb.png'）
     *  status      车况对象
     *  weather     天气 kind
     *  tankCapacityL 油箱容积（L）
     *  theme       'auto' | 'light' | 'dark'
     *  bubbleMs    气泡显示时长（默认 9000）
     *  fadeMs      气泡淡出时长（默认 700）
     *  storageKey  最近提示去重的 localStorage 键
     *  showHotzone 是否启用点击热区（默认 true）
     */
    constructor(opt) {
      opt = opt || {};
      if (!opt.container) throw new Error('CarMascot: 缺少 container');
      this.container = opt.container;
      this.imageUrl = opt.image || 'mascot_lamb.png';
      this.status = opt.status || null;
      this.weather = opt.weather || null;
      this.tankCapacityL = opt.tankCapacityL || DEFAULT_TANK;
      this.themeMode = opt.theme || 'auto';
      this.bubbleMs = opt.bubbleMs || 9000;
      this.fadeMs = opt.fadeMs || 700;
      this.storageKey = opt.storageKey || 'carremote.mascot.tips';
      this.showHotzone = opt.showHotzone !== false;

      // 尺寸（与安卓 dp / iOS pt 对齐）
      this.lambW = 56;
      this.lambH = 65;

      // 动画状态
      this.side = 'left';
      this.anchorX = 0; this.anchorY = 0;
      this.driftX = 10; this.bobY = 4; this.phase = 0;
      this.curX = 0; this.curY = 0;
      this.startTs = 0;
      this.raf = 0;
      this.running = false;

      // 气泡状态
      this.tipText = '';
      this.tipLines = [];
      this.bubbleW = 0; this.bubbleH = 0;
      this.bubbleShownAt = 0;
      this.bubbleAlpha = 1;

      this._buildDom();
      this._loadImage();
      this._bindEvents();
    }

    // ---------- DOM ----------
    _buildDom() {
      const c = this.container;
      c.style.position = c.style.position || 'relative';

      this.canvas = document.createElement('canvas');
      this.canvas.className = 'cr-mascot-canvas';
      Object.assign(this.canvas.style, {
        position: 'absolute', left: '0', top: '0', width: '100%', height: '100%',
        pointerEvents: 'none', zIndex: '5'
      });
      c.appendChild(this.canvas);
      this.ctx = this.canvas.getContext('2d');

      // 点击热区：只有小羊本体可点，其他区域完全穿透（不干扰页面滚动/车模手势）
      if (this.showHotzone) {
        this.hot = document.createElement('div');
        this.hot.className = 'cr-mascot-hot';
        Object.assign(this.hot.style, {
          position: 'absolute', left: '0', top: '0',
          width: (this.lambW * 1.24) + 'px', height: (this.lambH * 1.16) + 'px',
          marginLeft: (-this.lambW * 0.62) + 'px', marginTop: (-this.lambH * 0.58) + 'px',
          pointerEvents: 'auto', cursor: 'pointer', zIndex: '6',
          background: 'transparent'
        });
        this.hot.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); this.nextTip(); });
        c.appendChild(this.hot);
      }
    }

    _loadImage() {
      this.lamb = null;
      const img = new Image();
      img.onload = () => {
        this.lamb = img;
        this.lambH = this.lambW * img.height / img.width;
        this._randomizePosition();
        this._render();
      };
      img.onerror = () => { console.warn('[CarMascot] 小羊图片加载失败：' + this.imageUrl); };
      img.src = this.imageUrl;
    }

    _bindEvents() {
      this._onResize = () => this._resize();
      this._onVisibility = () => {
        if (document.hidden) this._pause();
        else if (this.running) this._resume();
      };
      this._onTheme = () => { if (this.themeMode === 'auto') this._render(); };
      window.addEventListener('resize', this._onResize);
      document.addEventListener('visibilitychange', this._onVisibility);
      if (window.matchMedia) {
        const mq = window.matchMedia('(prefers-color-scheme: dark)');
        if (mq.addEventListener) mq.addEventListener('change', this._onTheme);
        else if (mq.addListener) mq.addListener(this._onTheme);
      }
    }

    // ---------- 生命周期 ----------
    start() {
      if (this.running) return;
      this.running = true;
      this.startTs = performance.now();
      if (!this.bubbleShownAt) this.bubbleShownAt = this.startTs;
      this.setTip(this._pickTip());
      this._resize();
      this._loop();
    }

    stop() {
      this.running = false;
      if (this.raf) cancelAnimationFrame(this.raf);
      this.raf = 0;
    }

    destroy() {
      this.stop();
      window.removeEventListener('resize', this._onResize);
      document.removeEventListener('visibilitychange', this._onVisibility);
      if (this.canvas && this.canvas.parentNode) this.canvas.parentNode.removeChild(this.canvas);
      if (this.hot && this.hot.parentNode) this.hot.parentNode.removeChild(this.hot);
    }

    _pause() { if (this.raf) { cancelAnimationFrame(this.raf); this.raf = 0; } }
    _resume() { if (this.running && !this.raf) this._loop(); }

    _loop() {
      this.raf = requestAnimationFrame(() => {
        this.raf = 0;
        if (!this.running) return;
        this._render();
        this._loop();
      });
    }

    // ---------- 数据 ----------
    setStatus(s) { this.status = s || null; }
    setWeather(w) { this.weather = w || null; }
    setTankCapacity(l) { if (l) this.tankCapacityL = l; }

    /** 取一条新提示并显示 */
    nextTip() {
      this.setTip(this._pickTip());
    }

    _recentKeys() {
      try {
        const raw = localStorage.getItem(this.storageKey) || '';
        return raw.split('|').filter(Boolean).slice(-KEEP_RECENT);
      } catch (e) { return []; }
    }

    _saveRecent(keys) {
      try {
        localStorage.setItem(this.storageKey, keys.slice(-KEEP_RECENT).join('|'));
      } catch (e) { /* 隐私模式忽略 */ }
    }

    _pickTip() {
      const tips = buildTips(this.status, this.weather, this.tankCapacityL);
      if (!tips.length) return FALLBACK_TIP;
      const recent = this._recentKeys();
      const lastKey = recent[recent.length - 1];
      let pool = tips.filter(t => recent.indexOf(t.key) < 0);
      if (!pool.length && tips.length > 1 && lastKey) pool = tips.filter(t => t.key !== lastKey);
      if (!pool.length) pool = tips;
      const picked = pool[Math.floor(Math.random() * pool.length)];
      this._saveRecent(recent.concat([picked.key]));
      return picked.text;
    }

    // ---------- 布局与绘制 ----------
    _resize() {
      const w = this.container.clientWidth || window.innerWidth;
      const h = this.container.clientHeight || window.innerHeight;
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      this.canvas.width = Math.round(w * dpr);
      this.canvas.height = Math.round(h * dpr);
      this.canvas.style.width = w + 'px';
      this.canvas.style.height = h + 'px';
      this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      this.W = w; this.H = h;
      if (w > 1 && h > 1 && !this._positioned) this._randomizePosition();
      this._render();
    }

    _randomizePosition() {
      if (!this.W || !this.H || this.W < 2 || this.H < 2) return;
      this._positioned = true;
      this.side = Math.random() < 0.5 ? 'left' : 'right';
      const half = this.lambW / 2 + 4;
      const leftMin = half + 4;
      const leftMax = Math.max(this.W * 0.28, leftMin + 1);
      const rightMin = Math.min(this.W * 0.72, this.W - half - 4 - 1);
      const rightMax = Math.max(this.W - half - 4, rightMin + 1);

      if (this.side === 'left') {
        this.anchorX = leftMin + Math.random() * (leftMax - leftMin);
        this.anchorY = this.H * (0.10 + Math.random() * 0.30);
        this.driftX = 8 + Math.random() * 7;
      } else {
        this.anchorX = rightMin + Math.random() * (rightMax - rightMin);
        this.anchorY = this.H * (0.36 + Math.random() * 0.24); // 下移避开右上角按钮
        this.driftX = 6 + Math.random() * 6;
      }
      this.bobY = 3 + Math.random() * 3;
      this.phase = Math.random() * 6.28;
      this.curX = this.anchorX;
      this.curY = this.anchorY;
      this._layoutBubble();
    }

    _theme() {
      let dark = false;
      if (this.themeMode === 'dark') dark = true;
      else if (this.themeMode === 'light') dark = false;
      else if (window.matchMedia) dark = window.matchMedia('(prefers-color-scheme: dark)').matches;
      return {
        text: dark ? '#E7EAEF' : '#1E293B',
        bubble: dark ? 'rgba(24,28,35,0.96)' : 'rgba(255,255,255,0.96)',
        stroke: dark ? '#2E3644' : '#E4E9F0'
      };
    }

    _render() {
      const ctx = this.ctx;
      if (!ctx) return;
      ctx.clearRect(0, 0, this.W || 0, this.H || 0);
      if (!this.lamb || !this.W) return;

      const t = (performance.now() - this.startTs) / 1000;
      this.curX = this.anchorX + Math.sin(t * 0.46 + this.phase) * this.driftX;
      this.curY = this.anchorY + Math.sin(t * 1.15 + this.phase * 1.7) * this.bobY;
      const tilt = Math.sin(t * 0.46 + this.phase) * 5.5;      // 摇摆 ±5.5°
      const breath = 1 + 0.022 * Math.sin(t * 2.3 + this.phase); // 呼吸 ±2.2%
      const flap = 12 + 22 * Math.sin(t * 7.4 + this.phase);      // 翅膀 12~34°

      // 柔光（淡青渐变圆）
      const haloR = this.lambW * 0.85;
      const halo = ctx.createLinearGradient(
        this.curX - haloR, this.curY - haloR, this.curX + haloR, this.curY + haloR);
      halo.addColorStop(0, 'rgba(143,216,232,0.12)');
      halo.addColorStop(0.55, 'rgba(143,216,232,0.04)');
      halo.addColorStop(1, 'rgba(143,216,232,0)');
      ctx.fillStyle = halo;
      ctx.beginPath();
      ctx.arc(this.curX, this.curY, haloR, 0, Math.PI * 2);
      ctx.fill();

      // 双翼
      this._drawWing(ctx, this.curX - this.lambW * 0.20, this.curY - this.lambH * 0.06, -1, flap);
      this._drawWing(ctx, this.curX + this.lambW * 0.20, this.curY - this.lambH * 0.06, 1, flap);

      // 主体：呼吸 + 摇摆
      ctx.save();
      ctx.translate(this.curX, this.curY);
      ctx.rotate(tilt * Math.PI / 180);
      ctx.scale(breath, breath);
      ctx.drawImage(this.lamb, -this.lambW / 2, -this.lambH / 2, this.lambW, this.lambH);
      ctx.restore();

      // 气泡
      const age = performance.now() - this.bubbleShownAt;
      if (age < this.bubbleMs) this.bubbleAlpha = 1;
      else if (age < this.bubbleMs + this.fadeMs) this.bubbleAlpha = 1 - (age - this.bubbleMs) / this.fadeMs;
      else this.bubbleAlpha = 0;
      if (this.bubbleAlpha > 0.01 && this.tipText) this._drawBubble(ctx);

      // 热区跟随
      if (this.hot) {
        this.hot.style.transform = 'translate(' + this.curX + 'px,' + this.curY + 'px)';
      }
    }

    _drawWing(ctx, pivotX, pivotY, dir, flapDeg) {
      const wingLen = 24, wingH = 16;
      ctx.save();
      ctx.translate(pivotX, pivotY);
      ctx.rotate((dir < 0 ? -flapDeg : flapDeg) * Math.PI / 180);
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.quadraticCurveTo(dir * wingLen * 0.35, -wingH * 0.95, dir * wingLen, -wingH * 0.72);
      ctx.quadraticCurveTo(dir * wingLen * 0.90, -wingH * 0.12, dir * wingLen * 0.62, wingH * 0.28);
      ctx.quadraticCurveTo(dir * wingLen * 0.38, wingH * 0.55, dir * wingLen * 0.14, wingH * 0.30);
      ctx.quadraticCurveTo(dir * wingLen * 0.04, wingH * 0.14, 0, 0);
      ctx.closePath();
      const g = ctx.createLinearGradient(0, -wingH, dir * wingLen, wingH * 0.4);
      g.addColorStop(0, '#FFFFFF');
      g.addColorStop(0.6, '#E9F9FB');
      g.addColorStop(1, '#C8EDF2');
      ctx.fillStyle = g;
      ctx.fill();
      ctx.strokeStyle = '#9ED8DE';
      ctx.lineWidth = 1.1;
      ctx.lineCap = 'round';
      ctx.stroke();
      // 两道羽纹
      ctx.beginPath();
      ctx.moveTo(dir * wingLen * 0.15, -wingH * 0.12);
      ctx.lineTo(dir * wingLen * 0.72, -wingH * 0.45);
      ctx.moveTo(dir * wingLen * 0.20, wingH * 0.10);
      ctx.lineTo(dir * wingLen * 0.60, -wingH * 0.02);
      ctx.stroke();
      ctx.restore();
    }

    // ---------- 气泡 ----------
    setTip(text) {
      this.tipText = text || '';
      this._layoutBubble();
      this.bubbleShownAt = performance.now();
      this.bubbleAlpha = 1;
      this._render();
    }

    _layoutBubble() {
      const ctx = this.ctx;
      if (!ctx || !this.tipText || !this.W) { this.tipLines = []; return; }
      const th = this._theme();
      const maxBubbleW = Math.min(172, this.W - 16);
      const maxTextW = Math.max(maxBubbleW - 20, 60);
      ctx.font = '11.5px -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", sans-serif';
      this.tipLines = this._wrap(ctx, this.tipText, maxTextW);
      let lineMax = 0;
      for (const l of this.tipLines) lineMax = Math.max(lineMax, ctx.measureText(l).width);
      this.bubbleW = Math.min(maxBubbleW, lineMax + 20);
      this.bubbleH = this.tipLines.length * 11.5 * 1.18 + 14;
      this._tipFont = '11.5px -apple-system, BlinkMacSystemFont, "PingFang SC", "Microsoft YaHei", sans-serif';
      this._tipColor = th.text;
    }

    /** 简易中文/英文混排换行 */
    _wrap(ctx, text, maxWidth) {
      const chars = Array.from(text);
      const lines = [];
      let cur = '';
      for (const ch of chars) {
        const test = cur + ch;
        if (ctx.measureText(test).width > maxWidth && cur) {
          lines.push(cur);
          cur = ch;
        } else {
          cur = test;
        }
      }
      if (cur) lines.push(cur);
      return lines;
    }

    _drawBubble(ctx) {
      const th = this._theme();
      const W = this.W, H = this.H;
      let bx;
      if (this.side === 'left') {
        bx = Math.min(this.curX + this.lambW * 0.42 + 6, W - this.bubbleW - 6);
      } else {
        bx = Math.max(this.curX - this.lambW * 0.42 - 6 - this.bubbleW, 6);
      }
      const by = Math.min(Math.max(this.curY - this.bubbleH - 8, 4), Math.max(H - this.bubbleH - 4, 4));
      const r = 10;
      const a = this.bubbleAlpha;

      ctx.save();
      ctx.globalAlpha = a;

      // 圆角气泡底 + 描边
      roundRect(ctx, bx, by, this.bubbleW, this.bubbleH, r);
      ctx.fillStyle = th.bubble;
      ctx.fill();
      ctx.strokeStyle = th.stroke;
      ctx.lineWidth = 1;
      ctx.stroke();

      // 指向小羊的小尖角
      const tipX = this.side === 'left' ? bx : bx + this.bubbleW;
      const tipDir = this.side === 'left' ? -1 : 1;
      ctx.beginPath();
      ctx.moveTo(tipX, by + this.bubbleH * 0.45);
      ctx.lineTo(tipX + tipDir * 7, by + this.bubbleH * 0.62);
      ctx.lineTo(tipX, by + this.bubbleH * 0.76);
      ctx.closePath();
      ctx.fillStyle = th.bubble;
      ctx.fill();

      // 文字
      ctx.font = this._tipFont;
      ctx.fillStyle = th.text;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      const lh = 11.5 * 1.18;
      const startY = by + 7;
      for (let i = 0; i < this.tipLines.length; i++) {
        ctx.fillText(this.tipLines[i], bx + this.bubbleW / 2, startY + i * lh);
      }
      ctx.restore();
    }
  }

  function roundRect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }

  // ===================== 可选：Open-Meteo 天气 =====================

  /**
   * 免 key 的公开天气接口，WMO 码 → 六种 kind。
   * 不接也行：不调用时小羊会跳过「天气」类文案。
   */
  async function fetchWeather(lat, lon) {
    try {
      const url = 'https://api.open-meteo.com/v1/forecast?latitude=' + lat + '&longitude=' + lon +
        '&current=temperature_2m,weather_code&timezone=auto';
      const r = await fetch(url);
      if (!r.ok) return null;
      const j = await r.json();
      const code = Number(j.current && j.current.weather_code);
      const temp = j.current ? j.current.temperature_2m : null;
      let kind = null;
      if (code === 0) kind = 'clear';
      else if (code === 1 || code === 2) kind = 'cloudy';
      else if (code === 3 || code === 45 || code === 48) kind = code === 3 ? 'overcast' : 'fog';
      else if (code >= 51 && code <= 67 || code >= 80 && code <= 82) kind = 'rain';
      else if (code >= 71 && code <= 77 || code >= 85 && code <= 86) kind = 'snow';
      return { kind: kind, temp: temp };
    } catch (e) {
      return null;
    }
  }

  global.CarMascot = CarMascot;
  global.CarMascotTip = { buildTips: buildTips, fetchWeather: fetchWeather, WEATHER_DESC: WEATHER_DESC };
})(window);
