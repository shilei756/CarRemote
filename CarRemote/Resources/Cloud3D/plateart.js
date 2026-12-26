// 车牌绘制引擎（参照「岁岁长安」v1.37 GA36 牌面方案，与 3D 贴图共用）
// 设计画布 1024×326，预览与 1536×489 贴图笔触比例一致。
// 蓝牌：蓝底白字；新能源绿牌：绿渐变底黑字。
// ---------------- 车牌绘制（预览和 3D 贴图共用） ----------------
// 蓝牌：蓝底白字；新能源绿牌：绿渐变底黑字。
// cfg = { type: 'blue' | 'green', prov: '京', num: 'A12345' }
window.PlateArt = (function () {
    const PROV = '京津冀沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼';
    function text(cfg) {
        const prov = (cfg && cfg.prov) || '京';
        const num = (cfg && cfg.num) || '';
        return prov + num;
    }
    function display(cfg) {
        const t = text(cfg);
        return t.length > 2 ? t.slice(0, 2) + '·' + t.slice(2) : t;
    }
    function roundRect(g, x, y, w, h, r) {
        g.beginPath();
        g.moveTo(x + r, y);
        g.arcTo(x + w, y, x + w, y + h, r);
        g.arcTo(x + w, y + h, x, y + h, r);
        g.arcTo(x, y + h, x, y, r);
        g.arcTo(x, y, x + w, y, r);
        g.closePath();
    }
    // 反光膜颗粒：预生成一张噪点反复平铺，比逐点 fillRect 快得多
    let _grain = null;
    function grain(g) {
        if (_grain) return _grain;
        const S = 128;
        const cv = document.createElement('canvas');
        cv.width = cv.height = S;
        const cg = cv.getContext('2d');
        const id = cg.createImageData(S, S);
        for (let i = 0; i < id.data.length; i += 4) {
            const v = 118 + ((Math.random() * 137) | 0);
            id.data[i] = id.data[i + 1] = id.data[i + 2] = v;
            id.data[i + 3] = 14;
        }
        cg.putImageData(id, 0, 0);
        _grain = g.createPattern(cv, 'repeat');
        return _grain;
    }

    function draw(canvas, cfg) {
        // 内部统一按 1024×326 作图，再整体缩放到实际画布，
        // 这样预览（1024）和 3D 贴图（1536/2048）笔触比例完全一致。
        const CW = canvas.width || 1024, CH = canvas.height || 326;
        const g = canvas.getContext('2d');
        const green = cfg && cfg.type === 'green';
        g.setTransform(1, 0, 0, 1, 0, 0);
        g.globalAlpha = 1;
        g.globalCompositeOperation = 'source-over';
        g.clearRect(0, 0, CW, CH);
        g.setTransform(CW / 1024, 0, 0, CH / 326, 0, 0);
        const W = 1024, H = 326;
        const px = CW / 1024;          // 设备像素换算：阴影类属性不吃 transform

        if (!cfg || cfg.type === 'none' || cfg.on === false) {
            roundRect(g, 4, 4, W - 8, H - 8, 22);
            g.fillStyle = 'rgba(255,255,255,.05)'; g.fill();
            g.lineWidth = 4; g.strokeStyle = 'rgba(255,255,255,.16)'; g.stroke();
            g.fillStyle = 'rgba(255,255,255,.35)';
            g.font = '500 62px "Noto Sans SC","PingFang SC",sans-serif';
            g.textAlign = 'center'; g.textBaseline = 'middle';
            g.fillText('不显示车牌', W / 2, H / 2);
            return;
        }

        const ink = green ? '#08230f' : '#ffffff';

        /* ---------------- 1. 底板：底色 → 受光 → 反光膜 ---------------- */
        g.save();
        roundRect(g, 4, 4, W - 8, H - 8, 22);
        g.clip();

        // 底色：上沿偏深、中段受光、下沿收暗，模拟微弧牌面的漫反射
        // 1.28.7：加深蓝底（原先偏浅），并把叠加的白光整体压低，
        // 让蓝牌在车身上颜色更纯、白字对比更强。
        const base = g.createLinearGradient(0, 0, 0, H);
        if (green) {
            base.addColorStop(0, '#e8fce2');
            base.addColorStop(.28, '#b0f090');
            base.addColorStop(.60, '#63cf66');
            base.addColorStop(.86, '#33a449');
            base.addColorStop(1, '#1e7c37');
        } else {
            base.addColorStop(0, '#0a4396');
            base.addColorStop(.12, '#083a8c');
            base.addColorStop(.42, '#06317e');
            base.addColorStop(.74, '#052768');
            base.addColorStop(1, '#031b4b');
        }
        g.fillStyle = base;
        g.fillRect(0, 0, W, H);

        // 中央提亮 + 四周收暗 → 弧面感（1.28.7：中央白光减半，避免冲淡蓝底）
        const glow = g.createRadialGradient(W * .48, H * .28, H * .05, W * .5, H * .54, W * .58);
        glow.addColorStop(0, green ? 'rgba(255,255,255,.28)' : 'rgba(70,140,255,.05)');
        glow.addColorStop(.42, 'rgba(255,255,255,.02)');
        glow.addColorStop(1, 'rgba(0,0,0,.20)');
        g.fillStyle = glow;
        g.fillRect(0, 0, W, H);

        // 顶灯在牌面上的横向光带：上亮下暗，是真实车牌最明显的反光特征
        // （1.28.7：光带强度减半，白字不再被洗掉）
        const hb = g.createLinearGradient(0, 0, 0, H * .78);
        hb.addColorStop(0, 'rgba(255,255,255,.015)');
        hb.addColorStop(.20, 'rgba(255,255,255,.055)');
        hb.addColorStop(.36, 'rgba(255,255,255,.035)');
        hb.addColorStop(.62, 'rgba(255,255,255,.015)');
        hb.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = hb;
        g.fillRect(0, 0, W, H);

        // 一条边缘较紧的斜向镜面光，模拟灯管在反光膜上的成像（1.28.7：减半）
        g.save();
        g.translate(W * .015, 0);
        g.rotate(-.19);
        const bw = W * .085;
        const mg = g.createLinearGradient(0, 0, bw, 0);
        mg.addColorStop(0, 'rgba(255,255,255,0)');
        mg.addColorStop(.30, 'rgba(255,255,255,.035)');
        mg.addColorStop(.45, 'rgba(255,255,255,.085)');
        mg.addColorStop(.55, 'rgba(255,255,255,.07)');
        mg.addColorStop(.74, 'rgba(255,255,255,.025)');
        mg.addColorStop(1, 'rgba(255,255,255,0)');
        g.fillStyle = mg;
        g.fillRect(0, -H, bw, H * 3);
        g.restore();

        // 反光膜的细纹（极淡的 45° 规则纹，凑近才有）（1.28.7：再减淡一半）
        g.save();
        g.globalAlpha = .018;
        g.strokeStyle = '#ffffff';
        g.lineWidth = 1;
        for (let i = -H; i < W + H; i += 13) {
            g.beginPath(); g.moveTo(i, 0); g.lineTo(i + H, H); g.stroke();
        }
        g.restore();

        // 颗粒（金属反光膜的微小漫反射）
        g.save();
        g.globalCompositeOperation = 'overlay';
        g.fillStyle = grain(g);
        g.fillRect(0, 0, W, H);
        g.restore();

        // 左上到右下的整体明暗，避免牌面像纯色块（1.28.7：左上提亮减半）
        const dg = g.createLinearGradient(0, 0, W, H);
        dg.addColorStop(0, 'rgba(255,255,255,.03)');
        dg.addColorStop(.55, 'rgba(255,255,255,0)');
        dg.addColorStop(1, 'rgba(0,0,0,.12)');
        g.fillStyle = dg;
        g.fillRect(0, 0, W, H);

        // 四周内暗角：牌面像一块有厚度的铝板
        const vg = g.createRadialGradient(W / 2, H / 2, H * .34, W / 2, H / 2, W * .60);
        vg.addColorStop(0, 'rgba(0,0,0,0)');
        vg.addColorStop(.74, 'rgba(0,0,0,.05)');
        vg.addColorStop(1, 'rgba(0,0,0,.17)');
        g.fillStyle = vg;
        g.fillRect(0, 0, W, H);
        g.restore();

    // 汉字笔画密度（0~1）：量一次缓存，用来决定描边补多少
    const _ratioCache = Object.create(null);
    function inkRatio(c) {
        if (_ratioCache[c] != null) return _ratioCache[c];
        let r = 0.32;
        try {
            const S = 72;
            const cv = document.createElement('canvas');
            cv.width = cv.height = S;
            const cg = cv.getContext('2d');
            cg.font = '700 56px "GA36Lat","GA36Han",sans-serif';
            cg.textAlign = 'center';
            cg.textBaseline = 'middle';
            cg.fillStyle = '#fff';
            cg.fillText(c, S / 2, S / 2);
            const px2 = cg.getImageData(0, 0, S, S).data;
            let n = 0;
            for (let q = 3; q < px2.length; q += 4) if (px2[q] > 40) n++;
            r = n / (S * S);
        } catch (e) { }
        _ratioCache[c] = r;
        return r;
    }

        /* ---------------- 2. 字符：等宽槽位，笔画粗细统一 ---------------- */
        // 真牌几何：440×140mm，字符 45×90mm，字间距 12mm，序号前空 34mm。
        const chars = [...text(cfg)];
        const FONT = '"GA36Lat","GA36Han","Noto Sans CJK SC",sans-serif';
        const fontOf = s => '700 ' + Math.round(s) + 'px ' + FONT;
        const SLOT = 104.7, GAP = 27.9, EXTRA = 51.3;     // px（1024 宽底板）
        // GA36 汉字字身高度并不齐（晋 185、赣 197），固定字号会让京、吉这类字显小。
        // 先按 200px 探针量出墨迹高，再反推字号，让所有字的墨迹一样高。
        const PROBE = 200, INK_H_HAN = 220, INK_H_LAT = 203;
        const isHan = c => /[\u4e00-\u9fa5]/.test(c);

        const total = SLOT * chars.length + GAP * (chars.length - 1) + (chars.length > 2 ? EXTRA : 0);
        const k = Math.min(1, (W - 80) / total);
        const x0 = (W - total * k) / 2;
        // 各字符槽中心；第 3 个字符起额外让出分隔点的位置
        const centerOf = i => x0 + (SLOT / 2 + i * (SLOT + GAP) + (i >= 2 ? EXTRA : 0)) * k;

        g.textAlign = 'center';
        g.textBaseline = 'alphabetic';
        g.lineJoin = 'round';
        g.miterLimit = 2;

        chars.forEach((c, i) => {
            const han = isHan(c);
            const cx = centerOf(i);
            g.font = fontOf(PROBE);
            const p0 = g.measureText(c);
            const inkH0 = Math.max(1, p0.actualBoundingBoxAscent + p0.actualBoundingBoxDescent);
            const fs = (han ? INK_H_HAN : INK_H_LAT) * k * PROBE / inkH0;
            g.font = fontOf(fs);
            const m = g.measureText(c);
            const asc = m.actualBoundingBoxAscent;
            const desc = m.actualBoundingBoxDescent;
            const inkW = Math.max(1, m.actualBoundingBoxLeft + m.actualBoundingBoxRight);
            // 汉字笔画密度差很多：吉、川这种稀疏字看着小要补粗，鲁、黑这种密字补粗就糊
            const ratio = han ? inkRatio(c) : 0;
        // 1.28.7：字符加粗、减少横向压缩、减弱阴影 → 白字在小尺寸下不糊
        // 横向压到真牌的瘦长字身（只压不拉），1.28.7 适当放宽让笔画更饱满
        const cap = (han ? (ratio < .33 ? 114 : 108) : 101) * k;
            const sx = Math.min(1, cap / inkW);
            const dx = -(m.actualBoundingBoxRight - m.actualBoundingBoxLeft) / 2;

            g.save();
            g.translate(cx, H / 2);
            g.scale(sx, 1);
            // 压印感：字下方一层很浅的投影（1.28.7：模糊减半，避免边缘发虚）
            g.shadowColor = green ? 'rgba(255,255,255,.20)' : 'rgba(0,0,0,.26)';
            g.shadowBlur = 0.9 * k * px;
            g.shadowOffsetY = 1.0 * k * px;
            g.fillStyle = ink;
            const yy = (asc - desc) / 2;
            g.fillText(c, dx, yy);
            // 压扁后笔画会变细，描边补回浓度：稀疏字补得多、密集字几乎不补
            // （1.28.7：整体加粗，白字边缘更实、更清晰）
            g.shadowColor = 'transparent'; g.shadowBlur = 0; g.shadowOffsetY = 0;
            g.strokeStyle = ink;
            g.lineWidth = han
                ? fs * (ratio >= .36 ? .011 : ratio >= .33 ? .030 : .044)
                : fs * (inkW > cap * .45 ? .013 : .027) / Math.max(.55, sx);
            g.strokeText(c, dx, yy);
            g.restore();
        });

        // 分隔点：严格落在第 2、3 字符槽的正中间（无论几位号码）
        if (chars.length > 2) {
            const mx = (centerOf(1) + centerOf(2)) / 2;
            const r = 12.6 * k;
            g.save();
            g.shadowColor = green ? 'rgba(255,255,255,.20)' : 'rgba(0,0,0,.26)';
            g.shadowBlur = 0.9 * k * px;
            g.shadowOffsetY = 1.0 * k * px;
            g.fillStyle = ink;
            g.beginPath();
            g.arc(mx, H / 2, r, 0, Math.PI * 2);
            g.fill();
            g.restore();
        }

        /* ---------------- 3. 折边、白边与牌缘 ---------------- */
        // 上沿受光、下沿背光，交代牌子的厚度
        g.save();
        roundRect(g, 5, 5, W - 10, H - 10, 21);
        g.clip();
        g.strokeStyle = 'rgba(255,255,255,.28)'; g.lineWidth = 3;
        g.beginPath(); g.moveTo(18, 7.5); g.lineTo(W - 18, 7.5); g.stroke();
        g.strokeStyle = 'rgba(0,0,0,.38)'; g.lineWidth = 3.5;
        g.beginPath(); g.moveTo(18, H - 7.5); g.lineTo(W - 18, H - 7.5); g.stroke();
        g.restore();

        // （1.28.7：白边收窄、透明度略降，避免牌缘发虚抢白字的视觉重心）
        g.lineWidth = 5.5;
        g.strokeStyle = green ? 'rgba(255,255,255,.82)' : 'rgba(248,251,255,.72)';
        roundRect(g, 13, 13, W - 26, H - 26, 13);
        g.stroke();
        g.lineWidth = 3;
        g.strokeStyle = green ? 'rgba(0,40,10,.22)' : 'rgba(0,0,0,.36)';
        roundRect(g, 4.5, 4.5, W - 9, H - 9, 22);
        g.stroke();

        /* ---------------- 4. 铆钉 ---------------- */
        const screw = (sx, sy) => {
            // 凹坑
            g.beginPath(); g.arc(sx, sy, 10.4, 0, Math.PI * 2);
            const hole = g.createRadialGradient(sx - 2.6, sy - 3.4, 1, sx, sy, 10.4);
            hole.addColorStop(0, 'rgba(255,255,255,.24)');
            hole.addColorStop(.55, 'rgba(0,0,0,.20)');
            hole.addColorStop(1, 'rgba(0,0,0,.44)');
            g.fillStyle = hole; g.fill();
            // 钉头
            g.beginPath(); g.arc(sx, sy, 6.3, 0, Math.PI * 2);
            const head = g.createRadialGradient(sx - 2, sy - 2.6, .5, sx, sy, 7);
            head.addColorStop(0, '#ffffff');
            head.addColorStop(.45, green ? '#f2f5f0' : '#e2e9f6');
            head.addColorStop(1, green ? '#9aa89c' : '#8d99ac');
            g.fillStyle = head; g.fill();
            // 顶部一点锐利高光
            g.beginPath(); g.arc(sx - 1.9, sy - 2.2, 2, 0, Math.PI * 2);
            g.fillStyle = 'rgba(255,255,255,.92)'; g.fill();
        };
        screw(44, 42); screw(W - 44, 42); screw(44, H - 42); screw(W - 44, H - 42);

        // 夜间：路灯/车灯是 LED 冷白，反光膜会整体偏青蓝，顶灯那一块更亮
        // （1.28.7：冷白叠加大幅减弱，否则夜间蓝牌会整块泛青发浅）
        if (cfg && cfg.night) {
            g.save();
            g.globalCompositeOperation = 'overlay';
            g.fillStyle = 'rgba(96,168,214,.18)';
            g.fillRect(0, 0, W, H);
            g.globalCompositeOperation = 'source-over';
            const nb = g.createLinearGradient(0, 0, 0, H * .55);
            nb.addColorStop(0, 'rgba(196,228,255,.11)');
            nb.addColorStop(1, 'rgba(196,228,255,0)');
            g.fillStyle = nb;
            g.fillRect(0, 0, W, H);
            g.restore();
        }
    }
    return { draw, text, display, PROV };
})();

// GA36 子集字体加载完成后通知使用方重绘，避免首帧用回退字形
(function () {
  if (!document.fonts || !document.fonts.load) return;
  Promise.all([
    document.fonts.load('700 100px "GA36Lat"'),
    document.fonts.load('700 100px "GA36Han"')
  ]).then(function () {
    window.__PLATE_FONT_READY = true;
    window.dispatchEvent(new Event('platefontready'));
  }).catch(function () {});
})();
