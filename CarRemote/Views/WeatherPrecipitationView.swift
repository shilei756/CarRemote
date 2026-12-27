import SwiftUI
import UIKit
import Combine

/// 车况栏卡片在全局坐标的 frame（顶沿 Y + 左右边界），作为水花/积雪落点
struct WeatherImpactRectKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let v = nextValue()
        if v.width > 0 { value = v }   // 取有效卡片 frame
    }
}

/// 1.28.9：滚动时车况卡 frame 每帧变化，若走 @State 会每帧重算整个控车页 body。
/// 改为非 ObservableObject 共享引用，preference 回调只写属性，不触发 SwiftUI 更新。
final class WeatherImpactStore {
    var rect: CGRect = .zero
}

// =============================================================
//  1.16.4 全屏降水前景层
//  · 雨丝 / 六角雪花贯穿整屏，一直落到车况栏顶沿（滚动时照常播放，不停）。
//  · 雨滴落到车况栏卡片顶沿（impactRect）溅起水花 + 涟漪 + 流动水膜。
//  · 雪落在车况栏卡片顶沿堆积成波浪白带，厚度有上限（cap），不遮挡卡片内容。
//  · 性能：限 30fps + 粒子数按屏幕宽度自适应（小屏更少），滚动不卡。
// =============================================================

struct WeatherPrecipitationView: UIViewRepresentable {
    let weather: String
    /// 车况栏卡片在全局坐标的 frame（水花/积雪落点 + 横向范围），非 SwiftUI 状态通道
    let impactStore: WeatherImpactStore
    @Environment(\.scrollMonitor) private var scrollMonitor

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PrecipView {
        let v = PrecipView()
        v.weather = weather
        v.impactStore = impactStore
        context.coordinator.view = v
        v.setNeedsDisplay()
        ensureLink(context: context)
        return v
    }

    func updateUIView(_ v: PrecipView, context: Context) {
        v.weather = weather
        v.impactStore = impactStore
        if isActive {
            ensureLink(context: context)
            context.coordinator.link?.isPaused = (scrollMonitor?.isScrolling ?? false)
        } else {
            // 晴天：不跑 CADisplayLink、不逐帧全屏清空，彻底零主线程重绘
            context.coordinator.stop()
            v.setNeedsDisplay()
        }
    }

    private var isActive: Bool { weather == "rain" || weather == "snow" }

    private func ensureLink(context: Context) {
        guard isActive, let v = context.coordinator.view else { return }
        let coordinator = context.coordinator
        guard coordinator.link == nil else { return }
        let link = CADisplayLink(target: v, selector: #selector(PrecipView.tick(_:)))
        // 1.16.4：限 30fps，雨雪动画无需 60fps（120Hz 设备上同样不占满主线程）
        if #available(iOS 15.0, *) { link.preferredFramesPerSecond = 30 }
        link.isPaused = (scrollMonitor?.isScrolling ?? false)
        link.add(to: .main, forMode: .common)
        coordinator.link = link
        // 滚动期间暂停雨雪重绘，把 120Hz 合成带宽全部让给 ScrollView
        if let monitor = scrollMonitor {
            coordinator.cancellable = monitor.$isScrolling.sink { [weak link] scrolling in
                link?.isPaused = scrolling
            }
        }
    }

    static func dismantleUIView(_ v: PrecipView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        var link: CADisplayLink?
        var cancellable: AnyCancellable?
        weak var view: PrecipView?
        func stop() {
            link?.invalidate()
            link = nil
            cancellable?.cancel()
            cancellable = nil
        }
    }

    final class PrecipView: UIView {
        var weather: String = ""
        var impactStore: WeatherImpactStore?
        private var t: TimeInterval = 0

        // 1.16.4：预渲染一张白色六角雪花图（一次性），每帧 drawImage 代替逐线绘制
        private lazy var flakeImage: UIImage = makeFlakeImage()
        private func makeFlakeImage() -> UIImage {
            let side: CGFloat = 28
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = UIScreen.main.scale
            fmt.opaque = false
            return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { r in
                let c = r.cgContext
                let ctr = side / 2, r0 = side / 2 - 3
                c.setLineWidth(1.3)
                c.setLineCap(.round)
                c.setStrokeColor(UIColor.white.cgColor)
                for k in 0..<6 {
                    let ang = CGFloat(k) * .pi / 3
                    c.beginPath()
                    c.move(to: CGPoint(x: ctr, y: ctr))
                    c.addLine(to: CGPoint(x: ctr + cos(ang) * r0, y: ctr + sin(ang) * r0))
                    c.strokePath()
                    let bx = ctr + cos(ang) * r0 * 0.6, by = ctr + sin(ang) * r0 * 0.6
                    for s in [-1, 1] as [Int] {
                        let b2 = ang + CGFloat(s) * 0.6
                        c.beginPath()
                        c.move(to: CGPoint(x: bx, y: by))
                        c.addLine(to: CGPoint(x: bx + cos(b2) * r0 * 0.3, y: by + sin(b2) * r0 * 0.3))
                        c.strokePath()
                    }
                }
                c.setFillColor(UIColor.white.cgColor)
                c.fillEllipse(in: CGRect(x: ctr - 2, y: ctr - 2, width: 4, height: 4))
            }
        }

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

        private func rnd(_ seed: Int) -> CGFloat {
            let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
            return CGFloat(x - floor(x))
        }

        override func draw(_ rect: CGRect) {
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            let w = rect.width, h = rect.height
            ctx.clear(rect)
            guard w > 1, h > 1 else { return }
            let impactRect = impactStore?.rect ?? .zero

            if weather == "rain" {
                drawRain(ctx, w, h)
                if impactRect.width > 40 { drawSplash(ctx, impactRect) }
            } else if weather == "snow" {
                drawSnow(ctx, w, h)
                if impactRect.width > 40 { drawSnowPile(ctx, impactRect) }
            }
        }

        // MARK: 雨：斜向雨丝贯穿整屏
        private func drawRain(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            let n = 160
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            for i in 0..<n {
                let x0 = rnd(i) * (w + 60) - 30
                let speed = 440 + rnd(i + 100) * 420
                let len = 18 + rnd(i + 200) * 24
                let period = h + len + 80
                let yy = (CGFloat(t) * speed + rnd(i + 300) * period).truncatingRemainder(dividingBy: period)
                let y = yy - len
                let a = 0.28 + rnd(i + 400) * 0.42
                ctx.setStrokeColor(UIColor(red: 0.70, green: 0.84, blue: 1.0, alpha: a).cgColor)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x0, y: y))
                ctx.addLine(to: CGPoint(x: x0 - 8, y: y + len))
                ctx.strokePath()
            }
        }

        // MARK: 雨砸车况栏顶沿：流动水膜 + 水花溅起 + 涟漪（限制在卡片宽度内）
        private func drawSplash(_ ctx: CGContext, _ rect: CGRect) {
            let x0 = rect.minX + 4
            let cardW = rect.width - 8
            let y = rect.minY

            // 顶沿流动水膜：细高光带 + 下方渐淡水痕，随相位横向流动
            ctx.setLineWidth(2)
            ctx.setStrokeColor(UIColor(red: 0.74, green: 0.87, blue: 1.0, alpha: 0.28).cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: x0, y: y))
            ctx.addLine(to: CGPoint(x: x0 + cardW, y: y))
            ctx.strokePath()
            for k in 0..<3 {
                let phase = (CGFloat(t) * 0.25 + rnd(k + 900)).truncatingRemainder(dividingBy: 1)
                let hx = x0 + phase * cardW
                ctx.setLineWidth(1)
                ctx.setStrokeColor(UIColor(red: 0.8, green: 0.9, blue: 1.0, alpha: 0.16).cgColor)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: hx, y: y + 1))
                ctx.addLine(to: CGPoint(x: hx + 26, y: y + 1))
                ctx.strokePath()
            }

            // 溅起的水花：每个落点按相位上升再消散
            let drops = max(8, Int(cardW / 26))
            for i in 0..<drops {
                let x = x0 + rnd(i + 5) * cardW
                let phase = (CGFloat(t) * 1.9 + rnd(i + 50)).truncatingRemainder(dividingBy: 1)
                let rise = phase * (13 + rnd(i + 80) * 17)
                let spread = 3 + phase * (8 + rnd(i + 110) * 7)
                let a = (1 - phase) * 0.85
                // 水冠弧线
                ctx.setLineWidth(1.2)
                ctx.setStrokeColor(UIColor(red: 0.8, green: 0.9, blue: 1.0, alpha: a).cgColor)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x - spread, y: y))
                ctx.addQuadCurve(to: CGPoint(x: x + spread, y: y),
                                 control: CGPoint(x: x, y: y - rise))
                ctx.strokePath()
                // 溅出的小水珠
                for k in 0..<3 {
                    let dx = (CGFloat(k) - 1) * spread * 0.7
                    let dy = y - rise * (0.6 + rnd(i * 7 + k) * 0.4)
                    ctx.setFillColor(UIColor(red: 0.84, green: 0.93, blue: 1.0, alpha: a).cgColor)
                    ctx.fillEllipse(in: CGRect(x: x + dx - 1.5, y: dy - 1.5, width: 3, height: 3))
                }
                // 涟漪椭圆
                let ripple = phase * (11 + rnd(i + 140) * 11)
                ctx.setLineWidth(0.9)
                ctx.setStrokeColor(UIColor(red: 0.72, green: 0.86, blue: 1.0, alpha: (1 - phase) * 0.45).cgColor)
                ctx.strokeEllipse(in: CGRect(x: x - ripple, y: y - ripple * 0.3,
                                             width: ripple * 2, height: ripple * 0.6))
            }
        }

        // MARK: 雪：六角雪花贯穿整屏，缓慢下落 + 横向摆动 + 自转
        // 1.16.4：用预渲染雪花图 drawImage，代替每片 18 条线的逐线绘制（视觉一致、开销大降）
        private func drawSnow(_ ctx: CGContext, _ w: CGFloat, _ h: CGFloat) {
            let n = 88
            let img = flakeImage
            let base = img.size.width   // point 尺寸（=28）
            for i in 0..<n {
                let x0 = rnd(i) * w
                let speed = 32 + rnd(i + 100) * 52
                let period = h + 40
                let y = (CGFloat(t) * speed + rnd(i + 200) * period).truncatingRemainder(dividingBy: period) - 20
                let sway = sin(CGFloat(t) * 0.8 + rnd(i + 300) * 6.283) * 18
                let r: CGFloat = 3.2 + rnd(i + 400) * 3.8
                let a: CGFloat = 0.7 + rnd(i + 500) * 0.3
                let side = base * (r / 11)   // 预渲染图半径约 11pt，缩放到目标半径
                ctx.saveGState()
                ctx.translateBy(x: x0 + sway, y: y)
                ctx.rotate(by: CGFloat(t) * 0.3 + rnd(i + 50) * 6.283)
                ctx.setAlpha(a)
                img.draw(in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
                ctx.restoreGState()
            }
        }

        // MARK: 雪堆积在车况栏卡片顶沿：波浪白带，厚度有上限（限制在卡片宽度内）
        private func drawSnowPile(_ ctx: CGContext, _ rect: CGRect) {
            let cap: CGFloat = 9   // 积雪厚度上限，不遮挡卡片内容
            let x0 = rect.minX + 2
            let cardW = rect.width - 4
            let y = rect.minY

            let path = CGMutablePath()
            path.move(to: CGPoint(x: x0, y: y + cap * 0.35))
            var x: CGFloat = x0
            while x <= x0 + cardW {
                let wave = sin(x / 20 + rnd(Int(x) % 23) * 6.283) * 2
                         + sin(x / 7 + t * 0.6) * 0.9
                path.addLine(to: CGPoint(x: x, y: y - cap * 0.7 - wave))
                x += 5
            }
            path.addLine(to: CGPoint(x: x0 + cardW, y: y + cap * 0.35))
            path.closeSubpath()
            ctx.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            // 顶部高光边
            ctx.setLineWidth(1.2)
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.96).cgColor)
            ctx.strokePath()
            // 蓬松颗粒闪烁
            for i in 0..<Int(cardW / 12) {
                let sx = x0 + rnd(i + 700) * cardW
                let sy = y - cap * 0.7 - rnd(i + 800) * cap * 0.5
                let tw = 0.35 + 0.35 * (1 + sin(CGFloat(t) * 2 + rnd(i + 600) * 6.283)) / 2
                ctx.setFillColor(UIColor.white.withAlphaComponent(tw).cgColor)
                ctx.fillEllipse(in: CGRect(x: sx - 1, y: sy - 1, width: 2, height: 2))
            }
        }
    }
}
