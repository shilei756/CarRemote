// ===== Compatibility.swift — applyUIScale（窗口级等比缩放） =====
// 来源：CarRemote/Views/Compatibility.swift:42-75


// MARK: 界面整体缩放（#7 界面大小）

/// 通过窗口 transform 整体等比缩放 App：scale < 1 时一页可显示更多内容。
/// scale = 1.0 为原始大小。取值夹在 0.5~1.5，默认由 AppSettings.uiScale 提供。
///
/// 关键修正：**不能同时设置 `window.frame` 与 `window.transform`**。
/// 当 transform 非 identity 时，frame 表示「变换后的包围盒」，把 frame 设成
/// screen/scale 会让 UIKit 反算出 bounds = screen/scale² —— 界面反而被放大并
/// 向右下溢出，右侧内容被裁、底部 TabBar 直接跑到屏幕外，用户再也无法切回
/// 设置页把大小改回来。
///
/// 正确做法：把 bounds 放大到 screen/scale（布局按更大的逻辑尺寸排布，所以一页
/// 能显示更多内容），再用 transform 缩回，并把 center 固定在屏幕中心，使缩放后
/// 的视觉包围盒恰好等于屏幕 —— 不偏移、不裁切、底部标签栏始终可见可点。
func applyUIScale(_ scale: CGFloat) {
    let clamped = min(max(scale, 0.5), 1.5)
    guard let window = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow }) else { return }
    let screen = window.screen.bounds
    if abs(clamped - 1.0) < 0.001 {
        window.transform = .identity
        window.bounds = screen
    } else {
        window.bounds = CGRect(origin: .zero,
                               size: CGSize(width: screen.width / clamped,
                                            height: screen.height / clamped))
        window.transform = CGAffineTransform(scaleX: clamped, y: clamped)
    }
    // transform 以 center 为锚点，固定到屏幕中心才能避免整体右下偏移
    window.center = CGPoint(x: screen.midX, y: screen.midY)
}




// ===== ExtraPages.swift — UIScalePage（界面大小设置页） =====
// 来源：CarRemote/Views/ExtraPages.swift:329-407


/// 整体等比缩放 App 画面：通过窗口 transform 实现，缩小后一页可显示更多内容。
/// 选项即时生效并持久化到 AppSettings.uiScale，App 启动时会按保存值恢复。
struct UIScalePage: View {
    @State private var settings: AppSettings = SharedStore.loadSettings()

    private let options: [ScaleOption] = [
        ScaleOption(scale: 1.0,  percent: "100%", desc: "原始大小"),
        ScaleOption(scale: 0.95, percent: "95%",  desc: "略微紧凑"),
        ScaleOption(scale: 0.9,  percent: "90%",  desc: "紧凑"),
        ScaleOption(scale: 0.85, percent: "85%",  desc: "更紧凑"),
        ScaleOption(scale: 0.8,  percent: "80%",  desc: "最紧凑")
    ]

    var body: some View {
        Form {
            // 一键恢复：无论当前缩放到哪一档，随时可退回原始大小
            Section {
                Button {
                    select(1.0)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 14, weight: .semibold))
                        Text("恢复默认大小（100%）")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        if abs(settings.uiScale - 1.0) < 0.001 {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundStyle(WebTheme.blue)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("恢复默认界面大小 100%")
            } footer: {
                Text("觉得显示不舒服就点这里一键还原。底部标签栏始终可用，可随时回到本页调整。")
            }
            Section {
                ForEach(options) { opt in
                    Button {
                        select(opt.scale)
                    } label: {
                        HStack(spacing: 12) {
                            Text(opt.percent)
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(WebTheme.txt)
                            Text(opt.desc)
                                .font(.system(size: 12))
                                .foregroundStyle(WebTheme.muted)
                            Spacer()
                            if abs(settings.uiScale - opt.scale) < 0.001 {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WebTheme.blue)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("界面大小 \(opt.percent) \(opt.desc)")
                }
            } header: {
                Text("界面大小")
            } footer: {
                Text("缩小整体界面可在一页内显示更多内容。修改后立即生效，重启 App 后按保存值自动恢复。底部标签栏始终保持可见可点，可随时切回本页调回 100%。")
            }
        }
        .hideScrollBackground()
        .inlineTitle("界面大小")
    }

    private func select(_ scale: Double) {
        guard abs(settings.uiScale - scale) > 0.001 else { return }
        settings.uiScale = scale
        SharedStore.saveSettings(settings)
        applyUIScale(CGFloat(scale))
    }
}



// ===== CarRemoteApp.swift — 启动/激活恢复缩放 =====
// 来源：CarRemote/CarRemoteApp.swift:36-50


                        // 站主刚发过公告时，用户切回前台就能看到（内部 20 秒节流）
                        await announcementCenter.check()
                    }
                }
                // 系统偶尔会重置 window.bounds（旋转 / 状态栏变化 / 键盘弹出），
                // 每次激活重新套用缩放，避免界面变形或底部标签栏错位。
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    DispatchQueue.main.async {
                        applyUIScale(CGFloat(SharedStore.loadSettings().uiScale))
                        VehicleAlertService.clearAppBadge()
                        // 1.21：回前台刷新小组件车模图（隐藏 window 离屏渲染，带当前车皮）
                        WidgetCarRenderer.shared.requestRender()
                        NotificationCenter.default.post(name: SharedStore.didRequestWidgetCarCapture, object: nil)
                    }
                }



// ===== DashboardView.swift — 全幅车模舞台 + carStage 留白 =====
// 来源：CarRemote/Views/DashboardView.swift:428-480


    private func fullBleedCarStage(status: CarStatus) -> some View {
        let style = settings.carModelStyle
        let activeGLB = style.model3DName ?? "c211.glb"
        return CarVisual3DStage(
            style: style,
            doorsAndWindows: status.doorsAndWindows,
            vehicleStarted: status.isVehicleStarted,
            wheelsRolling: status.shouldRollWheels,
            car3DEnabled: true,
            fullBleed: true,
            stageBaseHeight: 358
        )
        // 1.28.9：开场动画已移除，去掉每帧上报舞台坐标的 GeometryReader（120Hz 滑动掉帧源）
        .id("car-stage-\(style.rawValue)-\(activeGLB)-\(appState.mythTheme?.rawValue ?? "base")")
    }

    private func carStage(status: CarStatus) -> some View {
        VStack(spacing: 0) {
            // 1.27.5：3D 舞台已铺满整个上半区，这里只保留等高占位（不拦截触摸，
            // 让拖动 / 捏合直接落到下层的全幅 WebView 上）。
            // 1.30.0：车旁小羊精灵（与安卓 v3.2.2 同素材同参数），
            // 覆盖在车模之上，仅小羊本体矩形消费点击，其余手势穿透给车模。
            Color.clear
                .frame(height: 366)
                .allowsHitTesting(false)
                .overlay(
                    MascotSpriteView(
                        status: status,
                        weather: weatherService.kind ?? .clear,
                        paused: scrollMonitor.isScrolling
                    )
                    .frame(width: UIScreen.main.bounds.width - 32, height: 366)
                    .allowsHitTesting(true)
                )

            // 车况状态徽章（网页版 carStateTags）：1.15.7 改为多条横向排布，
            // 有异常时把所有状态（车门未锁/车窗未关/天窗未关/已启动）并排显示，全部正常才显示绿色胶囊。
            let flags = status.stateFlags.flags
            HStack(spacing: 6) {
                if flags.isEmpty {
                    statusPill(text: "车辆正常", key: "ok")
                } else {
                    ForEach(flags, id: \.text) { flag in
                        statusPill(text: flag.text, key: flag.key)
                    }
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("车辆状态：" + (flags.isEmpty ? "车辆正常" : flags.map { $0.text }.joined(separator: "、")))
        }
        .padding(.top, 4)
    }



// ===== DashboardView.swift — 车宽钉死屏幕 point 宽（防缩放压扁） =====
// 来源：CarRemote/Views/DashboardView.swift:502-508


    /// 车模 + 椭圆阴影。
    /// 宽度钉死为屏幕 point 宽度（UIScreen.main.bounds 不随窗口缩放变化），
    /// 这样窗口级「界面大小」缩放时，车模的宽与高按同一比例一起缩小，
    /// 不会出现「自适应宽度不缩、固定 200pt 高度缩了」导致车模被压扁。
    private func carModelContent(status: CarStatus, isCockpit: Bool) -> some View {
        let stageWidth = UIScreen.main.bounds.width - 24
        let style = settings.carModelStyle



// ===== WebTheme.swift — 壁纸随缩放补偿 1/scale =====
// 来源：CarRemote/Theme/WebTheme.swift:459-468



    /// 壁纸铺满尺寸：界面缩放会把 window.bounds 放大到 屏幕/scale，
    /// 这里同步把壁纸放大 1/scale，缩放后视觉尺寸才恰好等于屏幕、不露边。
    /// 固定尺寸（而非 scaledToFill 的理想尺寸）是为了不撑大父级 ZStack 坐标系。
    private var wallpaperSize: (CGFloat, CGFloat) {
        let s = CGFloat(min(max(SharedStore.loadSettings().uiScale, 0.5), 1.5))
        let b = UIScreen.main.bounds
        return (b.width / s, b.height / s)
    }




// ===== SettingsView.swift — 设置入口 =====
// 来源：CarRemote/Views/SettingsView.swift:450-458


            }
            rowDivider
            // 界面大小（#7）
            linkRow(symbol: "arrow.up.left.and.arrow.down.right", tint: WebTheme.purple,
                    title: "界面大小", subtitle: "整体缩放以一页显示更多内容") {
                UIScalePage()
            }
            rowDivider
            // 手机信息（#8）

