import SwiftUI
import UIKit

// =============================================================
//  1.16.0 原生全屏天气天空层
//  彻底从车模 WebView（FOV 10 窄视锥）剥离：天气直接画在主页上方，
//  云在顶部、太阳在右上、雨雪从天而降，离车模远、不被小框限制，
//  且独立于车模加载（进页面即渲染，不等 3MB glb）。
//  用 CoreGraphics 程序化真实渲染：多层辉光太阳（带光芒）、
//  体积蓬松云（明暗分层）、GPU 级粒子雨丝/雪花、渐变浓雾。
// =============================================================

struct WeatherSkyView: UIViewRepresentable {
    let weather: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SkyView {
        let v = SkyView()
        v.weather = weather
        let link = CADisplayLink(target: v, selector: #selector(SkyView.tick(_:)))
        link.add(to: .main, forMode: .common)
        context.coordinator.link = link
        return v
    }

    func updateUIView(_ v: SkyView, context: Context) {
        v.weather = weather
    }

    static func dismantleUIView(_ v: SkyView, coordinator: Coordinator) {
        coordinator.link?.invalidate()
    }

    final class Coordinator { var link: CADisplayLink? }

    // MARK: - 绘制视图
    final class SkyView: UIView {
        var weather: String = "clear"
        private var t: TimeInterval = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) {
            super.init(coder: coder)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false
        }

        @objc func tick(_ link: CADisplayLink) {
            t = link.timestamp
            setNeedsDisplay()
        }

        // 确定性伪随机：同一 seed 每帧位置稳定，避免粒子跳动断裂
        private func rnd(_ seed: Int) -> CGFloat {
            let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
            return CGFloat(x - floor(x))
        }

        override func draw(_ rect: CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            let w = rect.width, h = rect.height
            ctx.clear(rect)
            if w < 1 || h < 1 { return }

            let dark = ["overcast", "rain", "snow", "fog"].contains(weather)

            if weather == "fog" {
                drawFog(ctx, w, h)
                return
            }
            if weather == "clear" || weather == "cloudy" {
                drawSun(ctx, w, h, dim: weather == "cloudy")
            }
            drawClouds(ctx, w, h, dark: dark)
            if weather == "rain" { drawRain(ctx, w, h) }
            else if weather == "snow" { drawSnow(ctx, w, h) }
        }

        // MARK: 太阳：核心 + 多层辉光 + 缓慢旋转的光芒
        private func drawSun(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, dim: Bool) {
            let cx = w - 52
            let cy: CGFloat = 62
            let halo: CGFloat = dim ? 48 : 66

            // 外层大光晕（三层渐变：暖白→金→透明）
            let haloComps: [CGFloat] = dim
                ? [1, 0.94, 0.68, 0.30, 1, 0.87, 0.50, 0.13, 1, 0.82, 0.38, 0]
                : [1, 0.98, 0.82, 0.55, 1, 0.91, 0.55, 0.28, 1, 0.84, 0.40, 0]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: haloComps, locations: [0, 0.34, 1], count: 3) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 2,
                                       endCenter: CGPoint(x: cx, y: cy), endRadius: halo, options: [])
            }

            // 光芒：12 道细长三角，缓慢旋转
            ctx.saveGState()
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: CGFloat(t) * 0.05)
            for i in 0..<12 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * .pi / 6)
                let p = CGMutablePath()
                p.move(to: CGPoint(x: 0, y: -13))
                p.addLine(to: CGPoint(x: -1.7, y: -halo * 0.9))
                p.addLine(to: CGPoint(x: 1.7, y: -halo * 0.9))
                p.closeSubpath()
                ctx.setFillColor(UIColor(red: 1, green: 0.9, blue: 0.52,
                                         alpha: dim ? 0.14 : 0.28).cgColor)
                ctx.addPath(p)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.restoreGState()

            // 日核：过曝白心 + 金黄边
            let core: CGFloat = dim ? 12 : 15
            let coreComps: [CGFloat] = [1, 1, 0.97, 1, 1, 0.94, 0.66, 1, 1, 0.86, 0.44, 0.9]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: coreComps, locations: [0, 0.5, 1], count: 3) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                                       endCenter: CGPoint(x: cx, y: cy), endRadius: core, options: [])
            }
        }

        // MARK: 云：多团蓬松体积云，明暗分层、缓慢飘移
        private func drawClouds(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, dark: Bool) {
            let count = dark ? 6 : 5
            for i in 0..<count {
                let phase = rnd(i + 1) * 6.283
                let drift = sin(CGFloat(t) * 0.11 + phase) * 12
                let span = w * 0.9
                let baseX = rnd(i + 11) * span + drift - 10
                let cy: CGFloat = 58 + CGFloat(i % 2) * 20 + rnd(i + 31) * 12
                let s: CGFloat = 0.72 + rnd(i + 51) * 0.62
                drawCloudPuff(ctx, baseX, cy, s, dark: dark)
            }
        }

        private func drawCloudPuff(_ ctx: CGContext, _ cx: CGFloat, _ cy: CGFloat,
                                   _ s: CGFloat, dark: Bool) {
            // 一朵云由 6 个圆团错落构成。
            // 阴/雨/雪：深灰体积云；晴/多云：白净体积云 + 灰蓝轮廓底，
            // 否则纯白云铺在浅色壁纸上会融进背景，只剩太阳（真机反馈的问题）。
            let blobs: [(CGFloat, CGFloat, CGFloat)] = [
                (-30, 5, 21), (-10, -7, 27), (14, -9, 25),
                (36, 4, 19), (4, 9, 23), (-18, 11, 18)
            ]
            if dark {
                // 深灰云：底影 + 受光层
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 5 * s, r = b.2 * s * 1.18
                    radialFill(ctx, x, y, r, UIColor(red: 0.28, green: 0.32, blue: 0.38, alpha: 0.40))
                }
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s, r = b.2 * s
                    radialFill(ctx, x, y, r, UIColor(red: 0.56, green: 0.60, blue: 0.66, alpha: 0.72))
                }
            } else {
                // 1) 灰蓝轮廓底：比白团大一圈，让云在浅色壁纸上露出清晰边缘
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 4 * s, r = b.2 * s * 1.32
                    radialFill(ctx, x, y, r, UIColor(red: 0.40, green: 0.48, blue: 0.60, alpha: 0.46))
                }
                // 2) 底部冷灰阴影，增加体积感
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 6 * s, r = b.2 * s * 1.12
                    radialFill(ctx, x, y, r, UIColor(red: 0.56, green: 0.62, blue: 0.70, alpha: 0.38))
                }
                // 3) 白色云体（略上移，让下缘露出轮廓底）
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s - 1.5 * s, r = b.2 * s
                    radialFill(ctx, x, y, r, UIColor.white.withAlphaComponent(0.98))
                }
                // 4) 顶部冷白高光，提升蓬松层次
                for b in blobs where b.1 < 0 {
                    let x = cx + b.0 * s - 3 * s, y = cy + b.1 * s - 5 * s, r = b.2 * s * 0.72
                    radialFill(ctx, x, y, r, UIColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 0.92))
                }
            }
        }

        // MARK: 雨：斜向雨丝粒子，长度/速度/透明度各异
        private func drawRain(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            let n = 96
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            for i in 0..<n {
                let x0 = rnd(i) * (w + 40) - 20
                let speed = 300 + rnd(i + 100) * 300
                let len = 12 + rnd(i + 200) * 18
                let period = h + len + 60
                let yy = (CGFloat(t) * speed + rnd(i + 300) * period).truncatingRemainder(dividingBy: period)
                let y = yy - len
                let a = 0.22 + rnd(i + 400) * 0.42
                ctx.setStrokeColor(UIColor(red: 0.62, green: 0.76, blue: 0.94, alpha: a).cgColor)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x0, y: y))
                ctx.addLine(to: CGPoint(x: x0 - 6, y: y + len))
                ctx.strokePath()
            }
        }

        // MARK: 雪：柔和雪花，缓慢下落 + 横向摆动
        private func drawSnow(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            let n = 70
            for i in 0..<n {
                let x0 = rnd(i) * w
                let speed = 26 + rnd(i + 100) * 42
                let period = h + 40
                let y = (CGFloat(t) * speed + rnd(i + 200) * period).truncatingRemainder(dividingBy: period) - 10
                let sway = sin(CGFloat(t) * 0.9 + rnd(i + 300) * 6.283) * 14
                let r: CGFloat = 2 + rnd(i + 400) * 3.5
                radialFill(ctx, x0 + sway, y, r,
                           UIColor.white.withAlphaComponent(0.55 + rnd(i + 500) * 0.4))
            }
        }

        // MARK: 雾：全屏渐变雾 + 飘动雾团，能见度降低
        private func drawFog(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            let comps: [CGFloat] = [0.87, 0.90, 0.94, 0.80,
                                    0.84, 0.88, 0.93, 0.60,
                                    0.81, 0.86, 0.92, 0.84]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: comps, locations: [0, 0.5, 1], count: 3) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0),
                                       end: CGPoint(x: 0, y: h), options: [])
            }
            for i in 0..<5 {
                let x = rnd(i) * w + sin(CGFloat(t) * 0.08 + rnd(i + 9) * 6.283) * 24
                let y = 40 + rnd(i + 20) * (h - 60)
                radialFill(ctx, x, y, 70 + rnd(i + 30) * 50,
                           UIColor.white.withAlphaComponent(0.24))
            }
        }

        // MARK: 工具：径向渐变填充（圆心不透明 → 边缘透明）
        private func radialFill(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat,
                                _ r: CGFloat, _ color: UIColor) {
            guard let c = color.cgColor.components, c.count >= 3, r > 0 else { return }
            let a = color.cgColor.alpha
            let comps: [CGFloat] = [c[0], c[1], c[2], a,
                                    c[0], c[1], c[2], a * 0.82,
                                    c[0], c[1], c[2], 0]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: comps, locations: [0, 0.55, 1], count: 3) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0,
                                       endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
            }
        }
    }
}
