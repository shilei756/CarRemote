import SwiftUI
import CarCore

// MARK: - 1.22 个性车皮（12 款内置 + 云端在线追加 + 轮毂 + 刹车钳）
/// 对标截图：纯色车身 + 车门/引擎盖大图案贴花。本地 RealityKit 与云端 three.js
/// 共用 CarWrapStyle 定义与同名贴图，切换后两端车模同步更新。
/// 1.28 起支持在线车皮：清单与贴图由仓库 wraps/catalog.json 下发，新增车皮无需出包。
/// 车身 / 轮毂 / 卡钳三大块可折叠。
struct CarWrapView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedWrap: String = CarWrapStyle.safeWrapID(SharedStore.loadCarWrap())
    @State private var selectedWheel: String = SharedStore.loadWheelStyle()
    @State private var selectedCaliper: String = SharedStore.loadCaliperColor()
    /// 1.28：内置 + 在线合并后的车皮列表
    @State private var wraps: [CarWrapStyle.Wrap] = CarWrapStyle.all
    @State private var downloadingID: String? = nil
    @State private var catalogRefreshing = false
    @State private var loadError: String? = nil
    /// 1.28.3：刷新成功后的明确反馈（此前点刷新没有任何提示，像"没反应"）
    @State private var catalogMessage: String? = nil
    /// 贴图下载完成后递增，触发缩略图重绘
    @State private var textureRev = 0

    // 折叠状态：默认展开车身，收起轮毂与卡钳，避免一屏太长不好找
    @State private var expandBody = true
    @State private var expandWheel = false
    @State private var expandCaliper = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 说明
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(WebTheme.blue)
                    Text("选择涂装后，云端车模会实时切换。车皮全部由云端下发，新增 / 改色无需更新安装包；首次联网会自动下载，之后离线也能用。")
                        .font(.system(size: 12))
                        .foregroundStyle(WebTheme.faint)
                }
                if let loadError {
                    Text(loadError)
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.amber)
                }
                if let catalogMessage {
                    Text(catalogMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.blue)
                }

                // 车身涂装（可折叠，1.28 起含云端在线追加款）
                foldSection(title: "车身涂装", system: "car.fill",
                            isExpanded: $expandBody,
                            badge: "\(wraps.count) 款") {
                    wrapGrid(wraps)
                }

                // 轮毂配色（可折叠）
                foldSection(title: "轮毂配色", system: "circle.grid.cross",
                            isExpanded: $expandWheel, badge: "\(CarWrapStyle.wheels.count) 色") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(CarWrapStyle.wheels) { wheel in wheelCard(wheel) }
                    }
                }

                // 刹车钳配色（可折叠）
                foldSection(title: "刹车钳配色", system: "circle",
                            isExpanded: $expandCaliper, badge: "\(CarWrapStyle.calipers.count) 色") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(CarWrapStyle.calipers) { caliper in caliperCard(caliper) }
                    }
                }

                Spacer(minLength: 30)
            }
            .padding(16)
        }
        .navigationTitle("个性车皮")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: CompatToolbarPlacement.topTrailing) {
                HStack(spacing: 12) {
                    Button {
                        Task { await reloadCatalog() }
                    } label: {
                        if catalogRefreshing {
                            ProgressView().scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .disabled(catalogRefreshing)
                    .foregroundStyle(WebTheme.blue)
                    .accessibilityLabel("刷新在线车皮清单")
                    Button("完成") { dismiss() }
                        .foregroundStyle(WebTheme.blue)
                }
            }
        }
        .task { await reloadCatalog() }
        .onReceive(NotificationCenter.default.publisher(for: CarWrapStyle.didChangeOnlineCatalog)) { _ in
            wraps = CarWrapStyle.all
            textureRev &+= 1
        }
    }

    private func reloadCatalog() async {
        catalogRefreshing = true
        let result = await CarWrapCatalogService.refresh(force: true)
        await MainActor.run {
            wraps = CarWrapStyle.all
            textureRev &+= 1
            catalogRefreshing = false
            if result.ok {
                let online = wraps.filter { $0.isOnline }.count
                loadError = nil
                catalogMessage = online > 0
                    ? "在线车皮已同步 · 共 \(online) 款在线款可用"
                    : "在线车皮已是最新"
                VoiceAnnouncementCenter.shared.speak(catalogMessage ?? "")
            } else {
                loadError = "暂时连接不上在线车皮目录，已显示内置车皮"
                VoiceAnnouncementCenter.shared.speak(loadError ?? "")
            }
        }
    }

    private func selectWrap(_ wrap: CarWrapStyle.Wrap) {
        if wrap.isOnline && !CarWrapCatalogService.hasTexture(for: wrap) {
            downloadingID = wrap.id
            Task {
                let ok = await CarWrapCatalogService.ensureTexture(for: wrap)
                await MainActor.run {
                    downloadingID = nil
                    if ok {
                        textureRev &+= 1
                        selectedWrap = wrap.id
                        SharedStore.saveCarWrap(wrap.id)
                    } else {
                        loadError = "在线车皮「\(wrap.name)」下载失败，请检查网络后重试"
                    }
                }
            }
            return
        }
        selectedWrap = wrap.id
        SharedStore.saveCarWrap(wrap.id)
    }

    // MARK: 涂装网格
    private func wrapGrid(_ items: [CarWrapStyle.Wrap]) -> some View {
        let _ = textureRev  // 贴图缓存就绪后触发缩略图重绘
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(items) { wrap in wrapCard(wrap) }
        }
    }

    // MARK: 可折叠大分组（车身 / 轮毂 / 卡钳）
    private func foldSection<Content: View>(title: String, system: String,
                                            isExpanded: Binding<Bool>,
                                            badge: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: system)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WebTheme.blue)
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(WebTheme.txt)
                    Spacer()
                    Text(badge)
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.faint)
                    Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WebTheme.faint)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)，\(isExpanded.wrappedValue ? "已展开" : "已收起")")
            if isExpanded.wrappedValue { content() }
        }
    }

    // MARK: 可折叠子分组（经典赛道 / 个性潮流）
    private func subSection<Content: View>(title: String, system: String,
                                           isExpanded: Binding<Bool>,
                                           @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: system)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WebTheme.blue.opacity(0.85))
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WebTheme.txt.opacity(0.9))
                    Spacer()
                    Image(systemName: isExpanded.wrappedValue ? "chevron.up.circle.fill" : "chevron.down.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(WebTheme.faint)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(WebTheme.card2.opacity(0.7))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)，\(isExpanded.wrappedValue ? "已展开" : "已收起")")
            if isExpanded.wrappedValue { content() }
        }
    }

    // MARK: 涂装卡片
    private func wrapCard(_ wrap: CarWrapStyle.Wrap) -> some View {
        let selected = selectedWrap == wrap.id
        let downloading = downloadingID == wrap.id
        return Button {
            selectWrap(wrap)
        } label: {
            VStack(spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    if wrap.textureName.isEmpty {
                        Rectangle()
                            .fill(LinearGradient(colors: [WebTheme.card2, WebTheme.bg0],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: "car.fill").font(.system(size: 30)).foregroundStyle(WebTheme.faint))
                    } else if let img = CarWrapCatalogService.image(for: wrap) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle().fill(WebTheme.card2)
                            .overlay(
                                VStack(spacing: 4) {
                                    if downloading {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.down.circle")
                                            .font(.system(size: 22))
                                            .foregroundStyle(WebTheme.faint)
                                    }
                                    Text(downloading ? "下载中" : "点击下载")
                                        .font(.system(size: 10))
                                        .foregroundStyle(WebTheme.faint)
                                }
                            )
                    }
                    // 1.28：在线车皮角标
                    if wrap.isOnline {
                        Text("在线")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(WebTheme.blue.opacity(0.9))
                            .clipShape(Capsule())
                            .padding(.leading, 6)
                            .padding(.top, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(WebTheme.blue)
                            .padding(6)
                    }
                }
                .frame(height: 92)
                .clipped()

                VStack(spacing: 2) {
                    Text(wrap.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WebTheme.txt)
                    Text(wrap.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(WebTheme.faint)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
            }
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? WebTheme.blue : WebTheme.border, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("车身涂装：\(wrap.name)，\(wrap.subtitle)\(selected ? "，已选中" : "")")
    }

    private func wheelCard(_ wheel: CarWrapStyle.Wheel) -> some View {
        let selected = selectedWheel == wheel.id
        return Button {
            selectedWheel = wheel.id
            SharedStore.saveWheelStyle(wheel.id)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(wheel.tint.map { Color(uiColor: $0) } ?? Color.gray.opacity(0.5))
                        .frame(width: 40, height: 40)
                    Circle()
                        .stroke(Color.white.opacity(0.25), lineWidth: 2)
                        .frame(width: 40, height: 40)
                    Image(systemName: "circle.grid.cross")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                Text(wheel.name)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? WebTheme.blue : WebTheme.txt)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.blue)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? WebTheme.blue : WebTheme.border, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("轮毂配色：\(wheel.name)\(selected ? "，已选中" : "")")
    }

    private func caliperCard(_ caliper: CarWrapStyle.Caliper) -> some View {
        let selected = selectedCaliper == caliper.id
        let color = Color(uiColor: UIColor(red: CGFloat((caliper.hex >> 16) & 0xFF) / 255,
                                           green: CGFloat((caliper.hex >> 8) & 0xFF) / 255,
                                           blue: CGFloat(caliper.hex & 0xFF) / 255, alpha: 1))
        return Button {
            selectedCaliper = caliper.id
            SharedStore.saveCaliperColor(caliper.id)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if caliper.id == "factory" {
                        Circle().fill(Color.gray.opacity(0.4)).frame(width: 34, height: 34)
                        Image(systemName: "slash.circle").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
                    } else {
                        RoundedRectangle(cornerRadius: 6).fill(color).frame(width: 44, height: 22)
                    }
                }
                .frame(height: 34)
                Text(caliper.name)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? WebTheme.blue : WebTheme.txt)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(WebTheme.blue)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(WebTheme.card2)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? WebTheme.blue : WebTheme.border, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("刹车钳配色：\(caliper.name)\(selected ? "，已选中" : "")")
    }
}
