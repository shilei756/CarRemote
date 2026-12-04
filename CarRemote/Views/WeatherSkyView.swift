import SwiftUI
import UIKit

// =============================================================
//  1.16.2 原生全屏天气天空层（重做渲染引擎）
//  · 修复 radialFill：原实现用 components.count>=3 判断，而
//    white.withAlphaComponent 是灰阶色彩空间只有 2 个分量，直接 return，
//    导致白云/雪花根本没画出来——这是「晴天只有太阳」「下雪看不见雪花」的根因。
//  · 晴天只有太阳（按用户要求去云）；多云太阳+白云；阴/雨/雪暗云；雾朦胧随风飘动。
//  · 雨雪粒子移到全屏前景层 WeatherPrecipitationView，贯穿到车况栏/控车栏。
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

            switch weather {
            case "fog":
                drawFog(ctx, w, h)
            case "clear":
                drawSun(ctx, w, h, dim: false)   // 晴天：只要太阳，无云（用户要求）
            case "cloudy":
                drawSun(ctx, w, h, dim: true)
                drawClouds(ctx, w, h, dark: false)
            case "overcast":
                drawClouds(ctx, w, h, dark: true)
            case "rain", "snow":
                drawClouds(ctx, w, h, dark: true) // 雨雪粒子交给全屏前景层
            default:
                break
            }
        }

        // MARK: 太阳：核心 + 多层辉光 + 缓慢旋转的光芒 + 镜头光带
        private func drawSun(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat, dim: Bool) {
            let cx = w - 52
            let cy: CGFloat = 62
            let halo: CGFloat = dim ? 48 : 70

            // 外层大光晕
            let haloComps: [CGFloat] = dim
                ? [1, 0.94, 0.68, 0.30, 1, 0.87, 0.50, 0.13, 1, 0.82, 0.38, 0]
                : [1, 0.98, 0.82, 0.55, 1, 0.91, 0.55, 0.28, 1, 0.84, 0.40, 0]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: haloComps, locations: [0, 0.34, 1], count: 3) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 2,
                                       endCenter: CGPoint(x: cx, y: cy), endRadius: halo, options: [])
            }

            // 水平镜头光带
            ctx.saveGState()
            ctx.setLineWidth(dim ? 4 : 7)
            ctx.setStrokeColor(UIColor(red: 1, green: 0.9, blue: 0.6, alpha: dim ? 0.06 : 0.12).cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx - halo * 2.2, y: cy))
            ctx.addLine(to: CGPoint(x: cx + halo * 1.6, y: cy))
            ctx.strokePath()
            ctx.restoreGState()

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
                                         alpha: dim ? 0.14 : 0.30).cgColor)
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
                let drift = sin(CGFloat(t) * 0.09 + phase) * 16
                let span = w * 0.9
                let baseX = rnd(i + 11) * span + drift - 10
                let cy: CGFloat = 58 + CGFloat(i % 2) * 20 + rnd(i + 31) * 12
                let s: CGFloat = 0.72 + rnd(i + 51) * 0.62
                drawCloudPuff(ctx, baseX, cy, s, dark: dark)
            }
        }

        private func drawCloudPuff(_ ctx: CGContext, _ cx: CGFloat, _ cy: CGFloat,
                                   _ s: CGFloat, dark: Bool) {
            let blobs: [(CGFloat, CGFloat, CGFloat)] = [
                (-30, 5, 21), (-10, -7, 27), (14, -9, 25),
                (36, 4, 19), (4, 9, 23), (-18, 11, 18)
            ]
            if dark {
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 5 * s, r = b.2 * s * 1.18
                    radialFill(ctx, x, y, r, UIColor(red: 0.28, green: 0.32, blue: 0.38, alpha: 0.42))
                }
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s, r = b.2 * s
                    radialFill(ctx, x, y, r, UIColor(red: 0.56, green: 0.60, blue: 0.66, alpha: 0.74))
                }
                // 云底压暗一点，营造阴云层次
                for b in blobs where b.1 > 0 {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 8 * s, r = b.2 * s * 0.9
                    radialFill(ctx, x, y, r, UIColor(red: 0.20, green: 0.24, blue: 0.30, alpha: 0.30))
                }
            } else {
                // 灰蓝轮廓底（浅色壁纸下也能看清）
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 4 * s, r = b.2 * s * 1.32
                    radialFill(ctx, x, y, r, UIColor(red: 0.40, green: 0.48, blue: 0.60, alpha: 0.48))
                }
                // 底部冷灰阴影
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s + 6 * s, r = b.2 * s * 1.12
                    radialFill(ctx, x, y, r, UIColor(red: 0.56, green: 0.62, blue: 0.70, alpha: 0.38))
                }
                // 白色云体
                for b in blobs {
                    let x = cx + b.0 * s, y = cy + b.1 * s - 1.5 * s, r = b.2 * s
                    radialFill(ctx, x, y, r, UIColor(red: 1, green: 1, blue: 1, alpha: 0.98))
                }
                // 顶部高光
                for b in blobs where b.1 < 0 {
                    let x = cx + b.0 * s - 3 * s, y = cy + b.1 * s - 5 * s, r = b.2 * s * 0.72
                    radialFill(ctx, x, y, r, UIColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 0.92))
                }
            }
        }

        // MARK: 雾：朦胧随风飘动——低透明度雾层 + 多层不同速度飘动雾团 + 底部淡出
        private func drawFog(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            // 底层柔雾：顶部略浓，往下渐隐到透明（杜绝硬切色块）
            let comps: [CGFloat] = [0.82, 0.86, 0.91, 0.20,
                                    0.84, 0.88, 0.93, 0.09,
                                    0.86, 0.90, 0.95, 0.0]
            if let g = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                                  colorComponents: comps, locations: [0, 0.5, 1], count: 3) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: 0),
                                       end: CGPoint(x: 0, y: h), options: [])
            }
            // 三层不同速度、不同大小的雾团，形成随风流动视差
            for layer in 0..<3 {
                let speed = 0.035 + CGFloat(layer) * 0.022
                let alpha: CGFloat = 0.13 - CGFloat(layer) * 0.025
                let baseR: CGFloat = 80 + CGFloat(layer) * 40
                for i in 0..<5 {
                    let seed = layer * 10 + i
                    let drift = sin(CGFloat(t) * speed + rnd(seed + 9) * 6.283) * 46
                    let x = rnd(seed) * (w + 160) - 80 + drift
                    let y = 30 + rnd(seed + 20) * (h * 0.7)
                    let r = baseR + rnd(seed + 30) * 70
                    radialFill(ctx, x, y, r,
                               UIColor(red: 0.88, green: 0.92, blue: 0.96, alpha: alpha))
                }
            }
        }

        // MARK: 工具：径向渐变填充（圆心不透明 → 边缘透明）
        // 关键修复：用 getRed 提取 RGBA，兼容灰阶 UIColor（white.withAlphaComponent）。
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
    }
}
