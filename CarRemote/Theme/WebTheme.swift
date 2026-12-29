import SwiftUI
import UIKit
import CarCore

// MARK: - 网页版设计规范（照搬 https://a9db267525c1cf6b2.app.workbuddy.host/ 控制台）

/// 控制台浅色主题（与网页版 /user_info 的 :root CSS 变量一一对应）
/// 夜间模式取值来自网页版 `html.dark` 规则块（--bg0:#101318 等）
/// 神兽主题激活时整套配色切换为神兽调色板（网页版 html.glass.myth-* 规则块）
///
/// 1.10.0 关键修复：所有色值改为 **UIKit 动态色**（UIColor dynamicProvider）。
/// 之前是 `static var` 里读 UserDefaults 求值的「快照色」，只有 SwiftUI body
/// 重算才会刷新；而 TabBar / Form / `.secondary` 等系统语义色由 UIKit trait
/// 自动驱动，两者不同源，手机深色时就出现「只黑了贴片」的割裂。
/// 动态色与系统语义色共用同一个 `userInterfaceStyle` trait，系统切换深浅时
/// 自动重解析，无需任何视图重算，从此整体一起变深 / 一起变浅。
enum WebTheme {
    /// 当前深色是否生效（与动态色闭包、preferredColorScheme 共用同一 trait 判定）
    /// 1.11.2：深色科技主题（neon/aurora/cyber）无论系统深浅都按深色语义渲染
    static var isDark: Bool {
        if let myth { return myth.isDark }
        return UITraitCollection.current.userInterfaceStyle == .dark
    }

    /// 当前神兽主题（nil = 经典默认）
    static var myth: MythTheme? { SharedStore.loadMythTheme() }

    /// 是否需要深色：**只依赖 trait**。
    /// trait 由 AppearanceRoot 的 preferredColorScheme 统一钉死（跟随系统 or 强制浅色），
    /// 与 TabBar / Form / `.secondary` 等系统语义色看到的是同一个 trait，
    /// 因此绝不会再出现「系统控件黑了、自定义白卡还是白的」的割裂。
    private static func prefersDark(_ trait: UITraitCollection) -> Bool {
        if let myth = SharedStore.loadMythTheme() { return myth.isDark }
        return trait.userInterfaceStyle == .dark
    }

    private static func uiColor(_ hex: UInt) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    /// 深浅自适应色：trait 变化时 UIKit 自动重新解析，不依赖 SwiftUI 重绘
    private static func adaptive(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { trait in
            prefersDark(trait) ? uiColor(dark) : uiColor(light)
        })
    }

    /// 1.30.0 贴片透明度：仅视频壁纸 + 非夜间时按档位生效，其余强制 1.0。
    /// 与安卓 255 / 36 / 8 对齐 → 1.000 / 0.141 / 0.031。
    static var videoWallpaperActive: Bool {
        SharedStore.loadWallpaperMode() == "video"
            && SharedStore.videoWallpaperURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
            && !nightActive
    }

    static var nightActive: Bool {
        if let myth = SharedStore.loadMythTheme() { return myth.isDark }
        // 1.30.0：不能用 ThemeManager.shared.theme（@MainActor 隔离，非隔离上下文引用会编译报错）；
        // 直接读同一份持久化数据，ThemeManager 的写入也会同步到这里。
        return SharedStore.loadAppTheme() == .dark
    }

    static var tileOpacity: Double {
        guard videoWallpaperActive else { return 1.0 }
        switch SharedStore.loadTileOpacityMode() {
        case "solid": return 1.0
        case "transparent": return 8.0 / 255.0
        default: return 36.0 / 255.0
        }
    }

    /// 圆形控车按钮与功能格描边：视频壁纸下最低 alpha 0.745、1.5pt，
    /// 保证按键圈在任意视频画面上清晰可辨，不受贴片透明度削弱。
    static var controlOutline: Color {
        if videoWallpaperActive {
            return adaptive(light: 0xc5cad4, dark: 0x636366).opacity(190.0 / 255.0)
        }
        return border
    }
    static var controlOutlineWidth: CGFloat { videoWallpaperActive ? 1.5 : 1 }

    // 背景与卡片
    static var bg0: Color {
        if let myth { return Color(hex: myth.bgHex) }
        return adaptive(light: 0xedf0f4, dark: 0x101318)
    }
    static var card: Color {
        // 神兽水墨主题：白卡；1.11.2 深色科技主题：深色玻璃卡；漫画：米白纸卡；其余跟随系统
        let base: Color
        if let myth {
            if myth.isComic { base = Color(hex: 0xfffdf3) }
            else if myth.isDark { base = Color(hex: 0x141a24).opacity(0.92) }
            else { base = Color(hex: 0xffffff) }
        } else {
            base = adaptive(light: 0xffffff, dark: 0x181c23)
        }
        return base.opacity(tileOpacity)
    }
    static var card2: Color {
        let base: Color
        if let myth {
            if myth.isDark { base = Color(hex: myth.deepHex).opacity(0.72) }
            else { base = Color(hex: myth.bgHex).opacity(0.55) }
        } else {
            base = adaptive(light: 0xf1f4f8, dark: 0x20252e)
        }
        return base.opacity(tileOpacity)
    }
    static var border: Color {
        if let myth { return Color(hex: myth.mainHex).opacity(0.22) }
        return adaptive(light: 0xe4e9f0, dark: 0x2a3038)
    }
    static var track: Color {
        if let myth { return Color(hex: myth.mainHex).opacity(0.15) }
        return adaptive(light: 0xe8edf3, dark: 0x2a3038)
    }

    // 文字
    static var txt: Color {
        if let myth { return Color(hex: myth.txtHex) }
        return adaptive(light: 0x1e293b, dark: 0xe7eaef)
    }
    static var muted: Color {
        if let myth { return Color(hex: myth.mutedHex) }
        return adaptive(light: 0x64748b, dark: 0x9aa3b2)
    }
    static var faint: Color {
        if let myth { return Color(hex: myth.faintHex) }
        return adaptive(light: 0x94a3b8, dark: 0x64748b)
    }

    // 语义色（网页版 --blue/--green/--amber/--red/--purple）
    // 主题下全部语义色染成主题色系 —— QQ 式全局换肤的核心：
    // 按键填充 / 描边 / 图标 / 底栏 / 进度条用的都是这几个语义色，
    // 它们一起变，界面才会「连按键都替换」，而不只是换背景。
    static var blue: Color {
        if let myth { return Color(hex: myth.mainHex) }
        return Color(hex: 0x3b82f6)
    }
    static var green: Color {
        if let myth { return Color(hex: myth.mainHex) }
        return Color(hex: 0x22c55e)
    }
    static var amber: Color {
        if let myth { return Color(hex: myth.goldHex) }
        return Color(hex: 0xf59e0b)
    }
    static var red: Color {
        if let myth { return Color(hex: myth.goldHex) }
        return Color(hex: 0xef4444)
    }
    static var purple: Color {
        if let myth { return Color(hex: myth.deepHex) }
        return Color(hex: 0x7c3aed)
    }

    // 大按钮描边色（.cbig.lock / .cbig.unlock）
    static var lockBorder: Color {
        if let myth { return Color(hex: myth.mainHex).opacity(0.45) }
        return adaptive(light: 0xcbd5e1, dark: 0x3a424d)
    }

    // 导航胶囊渐变（.nav-btn：linear-gradient(135deg,#8b5cf6,#6366f1)）
    // 神兽主题下换为 深→主 的主题渐变
    static var navGradient: LinearGradient {
        if let myth {
            return LinearGradient(
                colors: [Color(hex: myth.deepHex), Color(hex: myth.mainHex)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color(hex: 0x8b5cf6), Color(hex: 0x6366f1)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // 卡片：白底 + 圆角 20 + 阴影 0 2px 10px rgba(15,23,42,.04) + 1px 边框
    static let cardRadius: CGFloat = 20
    static var cardShadow: Color {
        Color(uiColor: UIColor { trait in
            prefersDark(trait)
                ? UIColor.black.withAlphaComponent(0.3)
                : UIColor(red: 15/255, green: 23/255, blue: 42/255, alpha: 0.04)
        })
    }
}

// MARK: - 登录页暗色主题（与网页版首页 :root 变量一一对应）

enum WebLoginTheme {
    static let bg0 = Color(hex: 0x05070d)
    static let card = Color(red: 148/255, green: 163/255, blue: 184/255).opacity(0.07)
    static let card2 = Color(red: 148/255, green: 163/255, blue: 184/255).opacity(0.12)
    static let border = Color(red: 148/255, green: 163/255, blue: 184/255).opacity(0.15)
    static let txt = Color(hex: 0xe2e8f0)
    static let muted = Color(hex: 0x7d8aa3)
    static let faint = Color(hex: 0x4b5871)

    // 主色：珊瑚红 → 红（网页版 --cyan: #ff5a52 / --blue: #ef4444）
    static let cyan = Color(hex: 0xff5a52)
    static let blue = Color(hex: 0xef4444)
    static let green = Color(hex: 0x34d399)
    static let amber = Color(hex: 0xfbbf24)
    static let indigo = Color(hex: 0x6366f1)

    // logo 徽标：linear-gradient(135deg,#ff5a52,#ef4444 60%,#dc2626)
    static var logoGradient: LinearGradient {
        LinearGradient(
            colors: [cyan, blue, Color(hex: 0xdc2626)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // 主按钮：linear-gradient(135deg,#fb923c,#ef4444 70%,#b91c1c)
    static var primaryGradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: 0xfb923c), blue, Color(hex: 0xb91c1c)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Color hex 扩展

extension Color {
    init(hex: UInt, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}

// MARK: - 网页版卡片修饰符

/// 控制台白卡：白底 + 1px 边框 + 圆角 + 轻阴影（.card），圆角可定制
struct WebCardStyle: ViewModifier {
    var radius: CGFloat = WebTheme.cardRadius

    func body(content: Content) -> some View {
        let comic = WebTheme.myth?.isComic == true
        content
            .background(WebTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(comic ? Color(hex: 0x1a1a1a) : WebTheme.border,
                                  lineWidth: comic ? 2.5 : 1)
            )
            // 漫画硬阴影：不模糊、右下偏移，营造美式漫画贴纸感
            .shadow(color: comic ? Color(hex: 0x1a1a1a).opacity(0.9) : WebTheme.cardShadow,
                    radius: comic ? 0 : 10, x: comic ? 4 : 0, y: comic ? 4 : 2)
    }
}

extension View {
    /// 应用网页版控制台卡片样式
    func webCard(radius: CGFloat = WebTheme.cardRadius) -> some View {
        modifier(WebCardStyle(radius: radius))
    }
}

extension View {
    /// 控车栏样式：iOS 26 用液态玻璃（Liquid Glass），旧系统回退网页版白卡。
    /// 配合自定义壁纸时，玻璃栏会透出壁纸，质感最佳。
    /// 注意：glassEffect 默认形状是胶囊，控车栏本就是胶囊形，故不传形状。
    @ViewBuilder
    func controlBarStyle() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect()
        } else {
            self.webCard()
        }
    }

    /// 卡片液态玻璃：iOS 26 用 Liquid Glass 圆角矩形（整卡上玻璃，与控车栏同质感），
    /// 旧系统回退网页版白卡。矩形卡片必须显式指定圆角矩形，
    /// 否则 glassEffect 默认胶囊形会把卡片挤成胶囊。
    @ViewBuilder
    func glassCard(radius: CGFloat = WebTheme.cardRadius) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.webCard(radius: radius)
        }
    }

    /// 1.14.5 独立按键液态玻璃：圆角矩形贴片（对齐参考图，不用胶囊两端全圆）。
    /// iOS 26 用 Liquid Glass 圆角矩形，旧系统回退半透明白卡 + 描边。
    @ViewBuilder
    func liquidGlassPill() -> some View {
        let r: CGFloat = 18
        if #available(iOS 26.0, *) {
            self.glassEffect(in: RoundedRectangle(cornerRadius: r, style: .continuous))
        } else {
            self.background(WebTheme.card.opacity(0.9))
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(WebTheme.controlOutline, lineWidth: WebTheme.controlOutlineWidth))
                .shadow(color: WebTheme.cardShadow, radius: 8, x: 0, y: 2)
        }
    }
}

// MARK: - 等宽数字（.num: font-variant-numeric: tabular-nums）

extension View {
    /// 网页版 .num 数字字体：等宽数字 + 圆体（iOS 15 兼容见 Compatibility.swift）
    func webNum() -> some View {
        font(.webNumFont)
            .monospacedDigit()
    }
}

// MARK: - 网页版动效

/// 车图浮动（car-float：translateY ±6px 循环）+ 阴影呼吸（carShadow：scaleX/opacity 循环）
struct CarFloatModifier: ViewModifier {
    @State private var floating = false

    func body(content: Content) -> some View {
        content
            .offset(y: floating ? -6 : 6)
            .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: floating)
            .onAppear { floating = true }
    }
}

extension View {
    func carFloat() -> some View {
        modifier(CarFloatModifier())
    }
}

/// 樱花花瓣飘落（网页版 card-snow petalSnow 15s linear infinite 的轻量版）
struct SakuraPetal: Identifiable {
    let id = UUID()
    var x: CGFloat          // 水平位置（0~1）
    var size: CGFloat       // 花瓣尺寸
    var delay: Double       // 延迟
    var duration: Double    // 下落时长
    var drift: CGFloat      // 水平漂移幅度
    var opacity: Double
}

/// 卡片顶部花瓣层：8 片花瓣循环飘落（花瓣形 = 旋转的小椭圆）
struct SakuraOverlay: View {
    var count = 8
    var tint: Color = Color(red: 1.0, green: 0.72, blue: 0.80)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(petals(in: geo.size)) { petal in
                    Circle()
                        .fill(tint.opacity(petal.opacity))
                        .frame(width: petal.size, height: petal.size * 0.75)
                        .position(
                            x: geo.size.width * petal.x + (petal.drift * geo.size.width),
                            y: geo.size.height + 20
                        )
                        .modifier(
                            PetalFallModifier(
                                travel: geo.size.height + 40,
                                delay: petal.delay,
                                duration: petal.duration,
                                drift: petal.drift * geo.size.width
                            )
                        )
                }
            }
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: WebTheme.cardRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private func petals(in size: CGSize) -> [SakuraPetal] {
        (0..<count).map { i in
            SakuraPetal(
                x: CGFloat.random(in: 0.05...0.95),
                size: CGFloat.random(in: 3.5...6.5),
                delay: Double(i) * 1.9 + Double.random(in: 0...1.2),
                duration: Double.random(in: 5.5...9.5),
                drift: CGFloat.random(in: -0.06...0.06),
                opacity: Double.random(in: 0.5...0.85)
            )
        }
    }
}

/// 单片花瓣的下落动画
private struct PetalFallModifier: ViewModifier {
    let travel: CGFloat
    let delay: Double
    let duration: Double
    let drift: CGFloat

    @State private var falling = false

    func body(content: Content) -> some View {
        content
            .offset(x: falling ? drift : 0, y: falling ? -travel : 0)
            .opacity(falling ? 0.9 : 0)
            .animation(
                .linear(duration: duration)
                .repeatForever(autoreverses: false)
                .delay(delay),
                value: falling
            )
            .onAppear { falling = true }
    }
}

// MARK: - 页面背景（网页版 body 光晕的 SwiftUI 等价）

/// 控制台浅色背景：#edf0f4 + 右上蓝光晕 + 左中绿光晕
/// 神兽主题：底色换神兽 --bg0，光晕换主题色，右侧探出神兽水墨图腾（网页版 body::after + #mythWatermark）
/// 自定义壁纸：用户从相册上传的图片优先整页铺底（适配 iOS 26 液态玻璃控车栏）
struct WebConsoleBackground: View {
    /// 用户自定义壁纸（相册上传）；非空时整页铺该图，忽略默认渐变
    @State private var customImage: UIImage?
    /// 1.30.0：夜间模式切换时立即收起视频层、恢复纯色底
    @ObservedObject private var themeManager = ThemeManager.shared
    /// 1.30.0：壁纸模式/贴片透明度变化后触发 body 重算
    @State private var wallpaperRevision = 0

    init() {
        if let data = SharedStore.loadCustomWallpaper(), let img = UIImage(data: data) {
            _customImage = State(initialValue: Self.cappedImage(img))
        }
    }

    /// 1.18.2：位图解码后按屏幕物理尺寸封顶降采样。
    /// 即使历史大图没被 downscale 压到位，也能杜绝超大位图参与渲染造成坐标系膨胀/内存飙升。
    private static func cappedImage(_ img: UIImage) -> UIImage {
        let maxSide = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) * UIScreen.main.scale * 2
        let longest = max(img.size.width, img.size.height)
        guard longest > maxSide, maxSide > 0 else { return img }
        let scale = maxSide / longest
        let target = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in img.draw(in: CGRect(origin: .zero, size: target)) }
    }

    /// 壁纸铺满尺寸：界面缩放会把 window.bounds 放大到 屏幕/scale，
    /// 这里同步把壁纸放大 1/scale，缩放后视觉尺寸才恰好等于屏幕、不露边。
    /// 固定尺寸（而非 scaledToFill 的理想尺寸）是为了不撑大父级 ZStack 坐标系。
    private var wallpaperSize: (CGFloat, CGFloat) {
        let s = CGFloat(min(max(SharedStore.loadSettings().uiScale, 0.5), 1.5))
        let b = UIScreen.main.bounds
        return (b.width / s, b.height / s)
    }

    var body: some View {
        _ = wallpaperRevision // 1.30.0：模式/档位变化时强制重算
        _ = themeManager.theme // 1.30.0：夜间模式切换立即收起视频层
        return ZStack {
            if WebTheme.videoWallpaperActive {
                // 1.30.0：动态视频壁纸由全局唯一 AVPlayerLayer 铺满五个 Tab 底层，
                // 这里必须透明让视频透出；夜间模式时 videoWallpaperActive=false，
                // 回纯色 WebTheme.bg0，杜绝灰影残留。
                Color.clear
            } else if let customImage {
                // 自定义壁纸：整页铺满，叠一层轻量压暗保证卡片/文字可读。
                // 关键：scaledToFill 的图片理想尺寸会撑大父级 ZStack 坐标系，
                // 把内容推进状态栏区导致顶部按钮点不到。这里把尺寸钉死为屏幕 point
                // 尺寸并裁切，背景就只铺满、不再影响任何兄弟视图的布局。
                Image(uiImage: customImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: wallpaperSize.0, height: wallpaperSize.1)
                    .clipped()
                    .ignoresSafeArea()
                LinearGradient(
                    colors: [Color.black.opacity(0.16), Color.black.opacity(0.30)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            } else {
                WebTheme.bg0
                if let myth = WebTheme.myth {
                    if myth.isComic {
                        // 1.14.6 漫画主题：纸黄底 + 放射速度线 + 网点
                        ComicBackdrop()
                    } else if myth.isTech {
                        // 1.11.2 酷炫科技主题：深色底 + 主/辅色强霓虹光晕 + 发光网格
                        TechBackdrop(mainHex: myth.mainHex, goldHex: myth.goldHex)
                    } else {
                        // 神兽主题：主题色光晕（网页版：右上主色雾 + 左下鎏金雾）
                        RadialGradient(
                            colors: [Color(hex: myth.mainHex).opacity(0.16), .clear],
                            center: .init(x: 0.88, y: 0.06),
                            startRadius: 0,
                            endRadius: 300
                        )
                        RadialGradient(
                            colors: [Color(hex: myth.goldHex).opacity(0.12), .clear],
                            center: .init(x: 0.04, y: 0.94),
                            startRadius: 0,
                            endRadius: 280
                        )
                        // 神兽图腾：右上探出（网页版 #mythWatermark）
                        Image(myth.imageName)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 340)
                            .rotationEffect(.degrees(-6))
                            .opacity(0.16)
                            .position(x: UIScreen.main.bounds.width * 0.78, y: 130)
                            .allowsHitTesting(false)
                    }
                } else {
                    RadialGradient(
                        colors: [WebTheme.blue.opacity(0.06), .clear],
                        center: .init(x: 0.8, y: -0.05),
                        startRadius: 0,
                        endRadius: 260
                    )
                    RadialGradient(
                        colors: [WebTheme.green.opacity(0.05), .clear],
                        center: .init(x: 0.0, y: 0.3),
                        startRadius: 0,
                        endRadius: 300
                    )
                }
            }
        }
        .ignoresSafeArea()
        // 1.18.2：壁纸新增/移除后即时重读。此前只在 init 读一次，
        // 用户在壁纸页选完图返回主页，背景仍是旧值 → 表现为「壁纸用不了」。
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeCustomWallpaper)) { _ in
            if let data = SharedStore.loadCustomWallpaper(), let img = UIImage(data: data) {
                customImage = Self.cappedImage(img)
            } else {
                customImage = nil
            }
            wallpaperRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeWallpaperMode)) { _ in
            wallpaperRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedStore.didChangeTileOpacity)) { _ in
            wallpaperRevision += 1
        }
    }
}

// MARK: - 1.14.6 漫画主题视觉组件

/// 漫画网点（半调圆点阵列），用 Canvas 画，轻量可复用。
struct ComicDots: View {
    var spacing: CGFloat = 8
    var radius: CGFloat = 1.6
    var color: Color = .black
    var body: some View {
        Canvas { ctx, size in
            var x: CGFloat = 0
            while x <= size.width + spacing {
                var y: CGFloat = 0
                while y <= size.height + spacing {
                    let r = CGRect(x: x - radius, y: y - radius,
                                   width: radius * 2, height: radius * 2)
                    ctx.fill(Path(ellipseIn: r), with: .color(color))
                    y += spacing
                }
                x += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

/// 漫画主题背景：纸黄底 + 放射速度线 + 网点 + 漫画红/黄撞色块。
struct ComicBackdrop: View {
    var body: some View {
        ZStack {
            Color(hex: 0xfff6cc)
            // 放射速度线（从右上发散）
            ComicSpeedLines()
                .stroke(Color(hex: 0xe63329).opacity(0.10), lineWidth: 2)
                .allowsHitTesting(false)
            // 网点：左上 + 右下各一块
            ComicDots(spacing: 9, radius: 1.5, color: Color(hex: 0x1a1a1a).opacity(0.12))
                .frame(width: 220, height: 220)
                .position(x: 30, y: 60)
            ComicDots(spacing: 9, radius: 1.5, color: Color(hex: 0xe63329).opacity(0.12))
                .frame(width: 260, height: 260)
                .position(x: UIScreen.main.bounds.width - 20, y: UIScreen.main.bounds.height - 120)
        }
    }
}

/// 放射线路径（速度线），从右上一点向外发散
private struct ComicSpeedLines: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let origin = CGPoint(x: rect.width * 0.92, y: rect.height * 0.02)
        let count = 28
        for i in 0..<count {
            let angle = Double(i) / Double(count) * .pi * 2
            let len = max(rect.width, rect.height) * 1.4
            let end = CGPoint(x: origin.x + cos(angle) * len,
                              y: origin.y + sin(angle) * len)
            p.move(to: origin)
            p.addLine(to: end)
        }
        return p
    }
}

// MARK: - 1.11.2 酷炫科技主题背景（QQ 式全局换肤的视觉核心）

/// 深色科技主题背景：呼吸霓虹光晕 + 发光网格 + 斜向扫光。
/// 所有元素 allowsHitTesting(false)，纯装饰不拦截任何交互。
struct TechBackdrop: View {
    let mainHex: UInt
    let goldHex: UInt
    @State private var breathe = false
    @State private var sweep = false

    private var main: Color { Color(hex: mainHex) }
    private var gold: Color { Color(hex: goldHex) }

    var body: some View {
        ZStack {
            // 1) 双色呼吸光晕（对角铺开，慢速明暗呼吸）
            RadialGradient(colors: [main.opacity(breathe ? 0.30 : 0.18), .clear],
                           center: .init(x: 0.86, y: 0.02), startRadius: 0, endRadius: 360)
            RadialGradient(colors: [gold.opacity(breathe ? 0.26 : 0.14), .clear],
                           center: .init(x: 0.06, y: 0.92), startRadius: 0, endRadius: 320)
            // 2) 发光网格线：细网格 + 主色低透明度，营造科技 HUD 质感
            TechGrid(color: main)
                .opacity(0.16)
            // 3) 斜向扫光：一条宽光带从左下扫到右上，循环
            GeometryReader { geo in
                LinearGradient(
                    colors: [.clear, main.opacity(0.10), gold.opacity(0.14), .clear],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: geo.size.width * 0.9)
                .rotationEffect(.degrees(-24))
                .offset(x: sweep ? geo.size.width * 1.2 : -geo.size.width * 1.2)
                .blur(radius: 6)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                breathe = true
            }
            withAnimation(.linear(duration: 7).repeatForever(autoreverses: false)) {
                sweep = true
            }
        }
    }
}

/// 科技网格：横竖等距细线，用 GeometryReader + Path 绘制，避免图片资源
private struct TechGrid: View {
    let color: Color
    private let spacing: CGFloat = 42
    var body: some View {
        GeometryReader { geo in
            Path { path in
                var x: CGFloat = 0
                while x <= geo.size.width {
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: geo.size.height))
                    x += spacing
                }
                var y: CGFloat = 0
                while y <= geo.size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    y += spacing
                }
            }
            .stroke(color, lineWidth: 0.6)
        }
    }
}

/// 登录页暗色背景：#05070d + 珊瑚红光晕 + 红光晕 + 底部靛蓝光晕
struct WebLoginBackground: View {
    var body: some View {
        ZStack {
            WebLoginTheme.bg0
            RadialGradient(
                colors: [WebLoginTheme.cyan.opacity(0.10), .clear],
                center: .init(x: 0.85, y: -0.05),
                startRadius: 0,
                endRadius: 300
            )
            RadialGradient(
                colors: [WebLoginTheme.blue.opacity(0.11), .clear],
                center: .init(x: -0.10, y: 0.25),
                startRadius: 0,
                endRadius: 340
            )
            RadialGradient(
                colors: [WebLoginTheme.indigo.opacity(0.08), .clear],
                center: .init(x: 0.5, y: 1.15),
                startRadius: 0,
                endRadius: 250
            )
        }
        .ignoresSafeArea()
    }
}
