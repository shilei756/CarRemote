import SwiftUI
import UIKit

// =============================================================
//  1.16.4 原生全屏天气天空层（性能重构）
//  · 旧版用 CADisplayLink 每帧 CoreGraphics 全屏重绘：天空层每帧新建 100+ 个
//    CGGradient（每个云团/雾团一个），滚动时与 UI 合成争抢主线程 → 控车页卡顿。
//  · 新版：天气元素一次性预渲染成 UIImage，用 CoreAnimation（GPU 合成）做
//    太阳旋转 / 云飘移 / 雾飘动。滚动时动画照常播放，主线程零重绘，彻底流畅。
//  · 晴天只有太阳（无云）；多云太阳+白云；阴/雨/雪暗云；雾朦胧随风飘动。
//  · 雨雪粒子在 WeatherPrecipitationView（前景层），不在此处。
// =============================================================

struct WeatherSkyView: UIViewRepresentable {
    let weather: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SkyView {
        let v = SkyView()
        v.weather = weather
        return v
    }

    func updateUIView(_ v: SkyView, context: Context) {
        v.weather = weather
    }

    static func dismantleUIView(_ v: SkyView, coordinator: Coordinator) {
        v.tearDown()
    }

    final class Coordinator {}

    // MARK: - 绘制视图（纯 CoreAnimation，无逐帧重绘）
    final class SkyView: UIView {
        var weather: String = "clear" {
            didSet { if oldValue != weather { rebuild() } }
        }
        private var animLayers: [CALayer] = []
        private var lastSize: CGSize = .zero
        /// 1.28.10：18:00–06:00 夜间模式，每分钟检查是否跨过昼夜边界
        private var nightCheckTimer: Timer?
        private var lastNight = false

        /// 18:00–06:00 为夜，其余为昼
        private static var currentIsNight: Bool {
            let hour = Calendar.current.component(.hour, from: Date())
            return hour >= 18 || hour < 6
        }
        private var isNight: Bool { Self.currentIsNight }

        private func setupNightCheck() {
            lastNight = Self.currentIsNight
            nightCheckTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                guard let self else { return }
                let night = Self.currentIsNight
                guard night != self.lastNight else { return }
                self.lastNight = night
                self.rebuild()
            }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false
            setupNightCheck()
        }
        required init?(coder: NSCoder) {
            super.init(coder: coder)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false
            setupNightCheck()
        }

        deinit { nightCheckTimer?.invalidate() }

        override func layoutSubviews() {
            super.layoutSubviews()
            // 尺寸真正变化才重建，避免滚动时反复重建
            if bounds.size != lastSize, bounds.width > 1, bounds.height > 1 {
                lastSize = bounds.size
                rebuild()
            }
        }

        func tearDown() {
            animLayers.forEach { $0.removeAllAnimations(); $0.removeFromSuperlayer() }
            animLayers.removeAll()
        }

        // MARK: 确定性伪随机
        private func rnd(_ seed: Int) -> CGFloat {
            let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
            return CGFloat(x - floor(x))
        }

        // MARK: 预渲染工具：把一段 CG 绘制烘焙成 UIImage（仅重建时调用一次）
        private func bake(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = UIScreen.main.scale
            fmt.opaque = false
            return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
                draw(ctx.cgContext)
            }
        }

        private func radialFill(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat,
                                _ r: CGFloat, _ color: UIColor) {
            var cr: CGFloat = 1, cg: CGFloat = 1, cb: CGFloat = 1, ca: CGFloat = 1
            guard r > 0, color.getRed(&cr, green: &cg, blue: &cb, alpha: &ca) else { return }
            let comps: [CGFloat] = [cr, cg, cb, ca,
                                    cr, cg, cb, ca * 0.82,
                                    cr, cg, cb, 0]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: comps, locations: [0, 0.55, 1], count: 3) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                       endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
            }
        }

        // MARK: 夜空底：深蓝渐变，仅 18:00–06:00 叠加（白天完全透明）
        private func nightSkyImage(_ size: CGSize) -> UIImage {
            bake(size) { ctx in
                let comps: [CGFloat] = [0.04, 0.07, 0.16, 0.62,
                                        0.07, 0.11, 0.24, 0.38,
                                        0.10, 0.15, 0.29, 0.0]
                if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                      colorComponents: comps, locations: [0, 0.55, 1], count: 3) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0),
                                           end: CGPoint(x: 0, y: size.height), options: [])
                }
            }
        }

        // MARK: 月亮：银白月盘 + 浅环形山 + 柔光晕（烘焙成一张图）
        private func moonImage() -> UIImage {
            let side: CGFloat = 220
            let cx = side / 2, cy = side / 2
            return bake(CGSize(width: side, height: side)) { ctx in
                radialFill(ctx, cx, cy, 84, UIColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 0.30))
                let r: CGFloat = 26
                ctx.setFillColor(UIColor(red: 0.98, green: 0.98, blue: 0.92, alpha: 1).cgColor)
                ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                let craters: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (-8, -6, 6, 0.10), (9, -3, 5, 0.09), (2, 9, 7, 0.08), (-5, 8, 3.5, 0.10)
                ]
                for c in craters {
                    ctx.setFillColor(UIColor(red: 0.62, green: 0.68, blue: 0.78, alpha: c.3).cgColor)
                    ctx.fillEllipse(in: CGRect(x: cx + c.0 - c.2, y: cy + c.1 - c.2,
                                               width: c.2 * 2, height: c.2 * 2))
                }
            }
        }

        // MARK: 星空：一次性烘焙 28 颗星，仅 GPU 透明度呼吸，零逐帧重绘
        private func addStars(w: CGFloat, h: CGFloat) {
            let img = bake(CGSize(width: w, height: h)) { ctx in
                for i in 0..<28 {
                    let x = self.rnd(i + 101) * w
                    let y = self.rnd(i + 201) * (h * 0.85) + 8
                    let r: CGFloat = 0.9 + self.rnd(i + 301) * 1.3
                    let a: CGFloat = 0.35 + self.rnd(i + 401) * 0.6
                    ctx.setFillColor(UIColor(red: 1, green: 1, blue: 0.96, alpha: a).cgColor)
                    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
            }
            let l = addImage(img, frame: CGRect(x: 0, y: 0, width: w, height: h))
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.65
            twinkle.toValue = 1.0
            twinkle.duration = 3.2
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity
            l.add(twinkle, forKey: "twinkle")
        }

        // MARK: 太阳：核心 + 多层辉光 + 12 道光芒 + 镜头光带（烘焙成一张图）
        private func sunImage(dim: Bool) -> UIImage {
            let pad: CGFloat = dim ? 60 : 84
            let halo: CGFloat = dim ? 48 : 70
            let side = (halo + pad) * 2
            let cx = side / 2, cy = side / 2
            return bake(CGSize(width: side, height: side)) { ctx in
                let haloComps: [CGFloat] = dim
                    ? [1, 0.94, 0.68, 0.30, 1, 0.87, 0.50, 0.13, 1, 0.82, 0.38, 0]
                    : [1, 0.98, 0.82, 0.55, 1, 0.91, 0.55, 0.28, 1, 0.84, 0.40, 0]
                if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                      colorComponents: haloComps, locations: [0, 0.34, 1], count: 3) {
                    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 2,
                                           endCenter: CGPoint(x: cx, y: cy), endRadius: halo, options: [])
                }
                ctx.saveGState()
                ctx.setLineWidth(dim ? 4 : 7)
                ctx.setStrokeColor(UIColor(red: 1, green: 0.9, blue: 0.6, alpha: dim ? 0.06 : 0.12).cgColor)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: cx - halo * 2.2, y: cy))
                ctx.addLine(to: CGPoint(x: cx + halo * 1.6, y: cy))
                ctx.strokePath()
                ctx.restoreGState()
                for i in 0..<12 {
                    ctx.saveGState()
                    ctx.translateBy(x: cx, y: cy)
                    ctx.rotate(by: CGFloat(i) * .pi / 6)
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: 0, y: -13))
                    p.addLine(to: CGPoint(x: -1.7, y: -halo * 0.9))
                    p.addLine(to: CGPoint(x: 1.7, y: -halo * 0.9))
                    p.closeSubpath()
                    ctx.setFillColor(UIColor(red: 1, green: 0.9, blue: 0.52,
                                             alpha: dim ? 0.14 : 0.30).cgColor)
                    ctx.addPath(p)
                    ctx.fillPath()
                    ctx.restoreGState()
                }
                let core: CGFloat = dim ? 12 : 15
                let coreComps: [CGFloat] = [1, 1, 0.97, 1, 1, 0.94, 0.66, 1, 1, 0.86, 0.44, 0.9]
                if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                      colorComponents: coreComps, locations: [0, 0.5, 1], count: 3) {
                    ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                                           endCenter: CGPoint(x: cx, y: cy), endRadius: core, options: [])
                }
            }
        }

        // MARK: 一朵云：烘焙成一张图（含明暗层次）
        private func cloudImage(dark: Bool, scale: CGFloat) -> UIImage {
            let blobs: [(CGFloat, CGFloat, CGFloat)] = [
                (-30, 5, 21), (-10, -7, 27), (14, -9, 25),
                (36, 4, 19), (4, 9, 23), (-18, 11, 18)
            ]
            let side: CGFloat = 200 * scale
            let cx = side / 2, cy = side / 2
            return bake(CGSize(width: side, height: side)) { ctx in
                if dark {
                    for b in blobs {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale + 5 * scale,
                                   b.2 * scale * 1.18, UIColor(red: 0.28, green: 0.32, blue: 0.38, alpha: 0.42))
                    }
                    for b in blobs {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale,
                                   b.2 * scale, UIColor(red: 0.56, green: 0.60, blue: 0.66, alpha: 0.74))
                    }
                    for b in blobs where b.1 > 0 {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale + 8 * scale,
                                   b.2 * scale * 0.9, UIColor(red: 0.20, green: 0.24, blue: 0.30, alpha: 0.30))
                    }
                } else {
                    for b in blobs {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale + 4 * scale,
                                   b.2 * scale * 1.32, UIColor(red: 0.40, green: 0.48, blue: 0.60, alpha: 0.48))
                    }
                    for b in blobs {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale + 6 * scale,
                                   b.2 * scale * 1.12, UIColor(red: 0.56, green: 0.62, blue: 0.70, alpha: 0.38))
                    }
                    for b in blobs {
                        radialFill(ctx, cx + b.0 * scale, cy + b.1 * scale - 1.5 * scale,
                                   b.2 * scale, UIColor(red: 1, green: 1, blue: 1, alpha: 0.98))
                    }
                    for b in blobs where b.1 < 0 {
                        radialFill(ctx, cx + b.0 * scale - 3 * scale, cy + b.1 * scale - 5 * scale,
                                   b.2 * scale * 0.72, UIColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 0.92))
                    }
                }
            }
        }

        // MARK: 一团雾：烘焙成一张图
        private func fogImage(radius: CGFloat) -> UIImage {
            let side = radius * 2
            return bake(CGSize(width: side, height: side)) { ctx in
                radialFill(ctx, radius, radius, radius,
                           UIColor(red: 0.88, green: 0.92, blue: 0.96, alpha: 0.16))
            }
        }

        // MARK: 雾底：顶部略浓、往下渐隐的柔雾（烘焙成一张图）
        private func fogBaseImage(_ size: CGSize) -> UIImage {
            bake(size) { ctx in
                let comps: [CGFloat] = [0.82, 0.86, 0.91, 0.20,
                                        0.84, 0.88, 0.93, 0.09,
                                        0.86, 0.90, 0.95, 0.0]
                if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                      colorComponents: comps, locations: [0, 0.5, 1], count: 3) {
                    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0),
                                           end: CGPoint(x: 0, y: size.height), options: [])
                }
            }
        }

        // MARK: 加一个图片图层到视图并返回
        @discardableResult
        private func addImage(_ img: UIImage, frame: CGRect) -> CALayer {
            let l = CALayer()
            l.contents = img.cgImage
            l.frame = frame
            l.contentsScale = UIScreen.main.scale
            layer.addSublayer(l)
            animLayers.append(l)
            return l
        }

        // MARK: 无限左右飘移动画（GPU）
        private func addDrift(_ l: CALayer, fromX: CGFloat, toX: CGFloat, duration: CFTimeInterval) {
            let a = CABasicAnimation(keyPath: "position.x")
            a.fromValue = fromX
            a.toValue = toX
            a.duration = duration
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            l.add(a, forKey: "drift")
        }

        // MARK: 无限旋转动画（GPU）
        private func addSpin(_ l: CALayer, duration: CFTimeInterval) {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = 2 * Double.pi
            a.duration = duration
            a.repeatCount = .infinity
            l.add(a, forKey: "spin")
        }

        // MARK: 重建天气图层（仅天气切换/尺寸变化时调用）
        private func rebuild() {
            tearDown()
            let w = bounds.width, h = bounds.height
            guard w > 1, h > 1 else { return }

            let night = isNight
            if night {
                // 夜间（18:00–06:00）：深蓝夜空 + 星星 + 月亮，白天完全不叠
                addImage(nightSkyImage(CGSize(width: w, height: h)),
                         frame: CGRect(x: 0, y: 0, width: w, height: h))
                addStars(w: w, h: h)
                let moon = moonImage()
                let mside = moon.size.width
                let ml = addImage(moon, frame: CGRect(x: w - mside / 2 - 52, y: 62 - mside / 2,
                                                      width: mside, height: mside))
                addSpin(ml, duration: 240)
            }

            switch weather {
            case "clear":
                // 白天晴天：只要太阳，缓慢自转；夜间已画月亮，不画太阳
                if !night {
                    let img = sunImage(dim: false)
                    let side = img.size.width   // img.size 已是 point 尺寸
                    let l = addImage(img, frame: CGRect(x: w - side / 2 - 52, y: 62 - side / 2,
                                                        width: side, height: side))
                    addSpin(l, duration: 90)
                }

            case "cloudy":
                if !night {
                    let simg = sunImage(dim: true)
                    let sside = simg.size.width   // point 尺寸
                    addImage(simg, frame: CGRect(x: w - sside / 2 - 52, y: 62 - sside / 2,
                                                 width: sside, height: sside))
                }
                for i in 0..<5 {
                    let s: CGFloat = 0.72 + rnd(i + 51) * 0.62
                    let img = cloudImage(dark: night, scale: s)
                    let side = img.size.width   // img.size 已是 point 尺寸
                    let baseX = rnd(i + 11) * (w * 0.9) - 10
                    let cy = 58 + CGFloat(i % 2) * 20 + rnd(i + 31) * 12
                    let l = addImage(img, frame: CGRect(x: baseX - side / 2, y: cy - side / 2,
                                                        width: side, height: side))
                    let drift = 12 + rnd(i + 71) * 10
                    addDrift(l, fromX: l.position.x - drift, toX: l.position.x + drift,
                             duration: 16 + rnd(i + 91) * 10)
                }

            case "overcast", "rain", "snow":
                for i in 0..<6 {
                    let s: CGFloat = 0.72 + rnd(i + 51) * 0.62
                    let img = cloudImage(dark: true, scale: s)
                    let side = img.size.width   // img.size 已是 point 尺寸
                    let baseX = rnd(i + 11) * (w * 0.9) - 10
                    let cy = 58 + CGFloat(i % 2) * 20 + rnd(i + 31) * 12
                    let l = addImage(img, frame: CGRect(x: baseX - side / 2, y: cy - side / 2,
                                                        width: side, height: side))
                    let drift = 12 + rnd(i + 71) * 10
                    addDrift(l, fromX: l.position.x - drift, toX: l.position.x + drift,
                             duration: 18 + rnd(i + 91) * 12)
                }

            case "fog":
                // 底层柔雾
                addImage(fogBaseImage(CGSize(width: w, height: h)), frame: CGRect(x: 0, y: 0, width: w, height: h))
                // 三层不同速度、不同大小的雾团，形成随风流动视差
                for layer in 0..<3 {
                    let r: CGFloat = 80 + CGFloat(layer) * 40
                    let img = fogImage(radius: r)
                    for i in 0..<5 {
                        let seed = layer * 10 + i
                        let baseX = rnd(seed) * (w + 160) - 80
                        let y = 30 + rnd(seed + 20) * (h * 0.7)
                        let l = addImage(img, frame: CGRect(x: baseX - r, y: y - r,
                                                            width: r * 2, height: r * 2))
                        let drift = 30 + rnd(seed + 40) * 24
                        addDrift(l, fromX: l.position.x - drift, toX: l.position.x + drift,
                                 duration: 12 + CGFloat(layer) * 4 + rnd(seed + 60) * 8)
                    }
                }

            default:
                break
            }
        }
    }
}
