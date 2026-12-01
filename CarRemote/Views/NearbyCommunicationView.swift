import SwiftUI
import AVKit
import CarCore

// =============================================================
// 近程通信 · 行车记录仪（智慧云控风格）
// 顶部分类：循环 / 紧急 / 辅助驾驶 / 图片 / 本地
// 选中分类 → 网格浏览缩略图 → 点开下载/导出
// =============================================================

struct NearbyCommunicationView: View {
    @ObservedObject private var svc = NearbyCommunicationService.shared
    @State private var selected: DVRCategory = .loop
    @State private var files: [DVRFile] = []
    @State private var loading = false
    @State private var showShare = false
    @State private var shareURLs: [URL] = []
    @State private var showGatewayEditor = false
    @State private var gatewayDraft = NearbyCommunicationService.shared.gateway
    @State private var previewFile: DVRFile?
    @State private var showDiagnostics = false
    @State private var playingItem: IdentifiableURL?
    @State private var savedItem: IdentifiableURL?

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavStack {
            ScrollView {
                VStack(spacing: 14) {
                    categoryBar
                    if files.isEmpty && !loading {
                        emptyHint
                    } else {
                        fileGrid
                    }
                    connectBar
                    if showDiagnostics { diagnosticsCard }
                }
                .padding(14)
            }
            .background(WebConsoleBackground().ignoresSafeArea())
            .navigationTitle("近程通信")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showDiagnostics.toggle() } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                            .foregroundStyle(WebTheme.muted)
                    }
                }
            }
            .sheet(isPresented: $showShare) { ShareSheet(items: shareURLs) }
            .fullScreenCover(item: $playingItem) { item in
                VideoPlayerView(url: item.url)
            }
            .sheet(item: $savedItem) { item in
                SavedFileSheet(url: item.url) {
                    shareURLs = [item.url]
                    savedItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showShare = true }
                }
            }
            .sheet(item: $previewFile) { f in
                // 详情默认以半屏弹出，不撑满；可上拉到全屏
                if #available(iOS 16.0, *) {
                    filePreview(f)
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                } else {
                    filePreview(f)
                }
            }
            .alert("车机网关地址", isPresented: $showGatewayEditor) {
                TextField("192.168.43.1:7788", text: $gatewayDraft)
                    .autocapitalization(.none).keyboardType(.URL)
                Button("取消", role: .cancel) { }
                Button("保存") { svc.gateway = gatewayDraft.trimmingCharacters(in: .whitespaces) }
            } message: {
                Text("实测为 192.168.43.1:7788（端口已内置），一般无需修改")
            }
            .task { await load(selected) }
        }
    }

    // MARK: 分类标签（一屏 5 个均分 + 透明毛玻璃）
    private var categoryBar: some View {
        HStack(spacing: 6) {
            ForEach(DVRCategory.allCases) { cat in
                Button {
                    selected = cat
                    Task { await load(cat) }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: cat.icon)
                            .font(.system(size: 11, weight: .semibold))
                        Text(cat.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 2).padding(.vertical, 9)
                    .background {
                        ZStack {
                            Capsule().fill(.ultraThinMaterial)
                            Capsule().fill(selected == cat ? WebTheme.blue.opacity(0.88) : Color.clear)
                        }
                    }
                    .foregroundStyle(selected == cat ? Color.white : WebTheme.txt)
                    .overlay(
                        Capsule().strokeBorder(
                            selected == cat ? WebTheme.blue.opacity(0.9) : WebTheme.border.opacity(0.7),
                            lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cat.rawValue)
                .accessibilityAddTraits(selected == cat ? .isSelected : [])
            }
        }
    }

    // MARK: 空态提示
    private var emptyHint: some View {
        VStack(spacing: 12) {
            Image(systemName: selected.icon).font(.system(size: 44))
                .foregroundStyle(WebTheme.faint)
            Text("暂无\(selected.rawValue)文件").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WebTheme.muted)
            Text(selected == .local ? "下载过的文件会保存在这里" : "点下方「读取列表」刷新记录仪")
                .font(.system(size: 12)).foregroundStyle(WebTheme.faint)
            if selected != .local {
                Button { Task { await load(selected) } } label: {
                    Text("读取列表").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 20).padding(.vertical, 9)
                        .background(WebTheme.blue.opacity(0.15))
                        .foregroundStyle(WebTheme.blue).clipShape(Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
    }

    // MARK: 文件网格
    private var fileGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("\(selected.rawValue)（\(files.count)）", systemImage: "square.grid.2x2")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(WebTheme.txt)
                Spacer()
                if selected != .local && !files.isEmpty {
                    Button("全部导出") {
                        Task {
                            var urls: [URL] = []
                            for f in files.prefix(12) {
                                if let u = await svc.download(f) { urls.append(u) }
                            }
                            await MainActor.run { shareURLs = urls; showShare = !urls.isEmpty }
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(WebTheme.blue)
                }
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(files) { f in fileCell(f) }
            }
        }
    }

    private func fileCell(_ f: DVRFile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                thumbView(f)
                    .frame(height: 92).clipped()
                if f.isVideo {
                    Image(systemName: "play.circle.fill").font(.system(size: 20))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .padding(6)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.system(size: 10)).foregroundStyle(WebTheme.txt)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(f.time ?? "").font(.system(size: 9)).foregroundStyle(WebTheme.muted)
                    Spacer()
                    Text("\(f.size/1024/1024)MB").font(.system(size: 9)).foregroundStyle(WebTheme.faint)
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 6)
        }
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WebTheme.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { previewFile = f }
        .accessibilityLabel("\(f.name)，\(f.time ?? "")")
    }

    @ViewBuilder
    private func thumbView(_ f: DVRFile) -> some View {
        if let urlStr = f.thumbPath.isEmpty ? (f.isVideo ? nil : f.path) : f.thumbPath,
           let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFill()
                default:
                    ZStack { WebTheme.card2; Image(systemName: f.isVideo ? "video" : "photo") }
                        .foregroundStyle(WebTheme.faint)
                }
            }
        } else {
            ZStack { WebTheme.card2; Image(systemName: f.isVideo ? "video" : "photo") }
                .foregroundStyle(WebTheme.faint)
        }
    }

    // MARK: 详情大图（scaledToFit + 固定上限，绝不撑满）
    @ViewBuilder
    private func previewImageView(_ f: DVRFile) -> some View {
        if let urlStr = f.thumbPath.isEmpty ? (f.isVideo ? nil : f.path) : f.thumbPath,
           let url = URL(string: urlStr) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 260)
                        .clipped()
                default:
                    ZStack { WebTheme.card2; Image(systemName: f.isVideo ? "video" : "photo") }
                        .foregroundStyle(WebTheme.faint).frame(height: 200)
                }
            }
        } else {
            ZStack { WebTheme.card2; Image(systemName: f.isVideo ? "video" : "photo") }
                .foregroundStyle(WebTheme.faint).frame(height: 200)
        }
    }

    // MARK: 连接/读取操作条
    private var connectBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    Task { await svc.probe() }
                } label: {
                    HStack(spacing: 6) {
                        if svc.isConnecting { ProgressView().scaleEffect(0.7) }
                        Image(systemName: "wifi")
                        Text(svc.isConnecting ? "探测中" : "探测连接")
                    }.font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(WebTheme.card2).foregroundStyle(WebTheme.txt)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }.disabled(svc.isConnecting)

                Button {
                    Task { await load(selected) }
                } label: {
                    HStack(spacing: 6) {
                        if loading { ProgressView().scaleEffect(0.7) }
                        Image(systemName: "arrow.clockwise")
                        Text("读取列表")
                    }.font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(WebTheme.blue.opacity(0.85)).foregroundStyle(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                }.disabled(loading || svc.isConnecting)
            }
            Button { gatewayDraft = svc.gateway; showGatewayEditor = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "server.rack")
                    Text("网关 \(svc.gateway)").font(.system(size: 10))
                }.foregroundStyle(WebTheme.faint)
            }
            if let err = svc.lastError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(err).font(.system(size: 11))
                }.foregroundStyle(WebTheme.red)
            }
            Text("首次使用请连车机 CHANGAN 热点，并允许「本地网络」权限")
                .font(.system(size: 10)).foregroundStyle(WebTheme.faint)
        }
        .padding(12)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    // MARK: 诊断日志
    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(WebTheme.txt)
                Spacer()
                Button("清空") { svc.clearLogs() }.font(.system(size: 11)).foregroundStyle(WebTheme.muted)
            }
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(svc.logs, id: \.self) { line in
                        Text(line).font(.system(size: 10).monospaced())
                            .foregroundStyle(WebTheme.muted).textSelection(.enabled)
                    }
                }
            }.frame(height: 140)
        }
        .padding(12)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    // MARK: 文件预览
    private func filePreview(_ f: DVRFile) -> some View {
        NavStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 缩略图 + 播放按钮覆盖
                    ZStack {
                        previewImageView(f)
                        if f.isVideo {
                            Button {
                                if let u = svc.hlsPlaylistURL(for: f) { playingItem = IdentifiableURL(url: u) }
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 54))
                                    .foregroundStyle(Color.white.opacity(0.95))
                                    .shadow(radius: 8)
                            }
                            .accessibilityLabel("播放视频")
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(f.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(WebTheme.txt)
                        Text("\(f.time ?? "") · \(f.size/1024/1024) MB · \(f.type)")
                            .font(.system(size: 12)).foregroundStyle(WebTheme.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading)

                    // 下载按钮 + 实时进度条
                    VStack(spacing: 8) {
                        Button {
                            Task {
                                if let u = await svc.download(f) {
                                    await MainActor.run {
                                        previewFile = nil
                                        savedItem = IdentifiableURL(url: u)   // 弹出「已保存」卡片，明确告知位置
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                if svc.isDownloading { ProgressView().scaleEffect(0.7).tint(.white) }
                                Image(systemName: "square.and.arrow.down")
                                Text(svc.isDownloading
                                     ? "下载中 \(Int(svc.downloadProgress * 100))%"
                                     : "下载到「文件」App")
                            }.font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(svc.isDownloading ? WebTheme.blue.opacity(0.7) : WebTheme.blue)
                            .foregroundStyle(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }.disabled(svc.isDownloading)
                        if svc.isDownloading {
                            ProgressView(value: svc.downloadProgress)
                                .progressViewStyle(.linear).tint(WebTheme.blue)
                            Text("已下载 \(Int(svc.downloadProgress * 100))% · 请保持热点连接")
                                .font(.system(size: 10)).foregroundStyle(WebTheme.muted)
                        }
                        if f.isVideo {
                            Text("点上方 ▶ 可直接在线播放，不占手机空间；下载后可离线保存并分享")
                                .font(.system(size: 10)).foregroundStyle(WebTheme.faint)
                                .multilineTextAlignment(.center)
                        }
                    }
                    if selected == .local {
                        Button("从本地移除") {
                            svc.removeLocalFile(f)
                            files = svc.localFiles
                            previewFile = nil
                        }.font(.system(size: 12)).foregroundStyle(WebTheme.red)
                    }
                }
                .padding(16)
            }
            .background(WebConsoleBackground().ignoresSafeArea())
            .navigationTitle("文件详情")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func load(_ cat: DVRCategory) async {
        if cat == .local {
            await MainActor.run { files = svc.localFiles }
            return
        }
        await MainActor.run { loading = true }
        let list = await svc.fetchFiles(category: cat)
        await MainActor.run { files = list; loading = false }
    }
}

// MARK: - 可识别的 URL 包装（避免不同 SDK 下 URL.Identifiable 差异）
private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - 视频在线播放（AVPlayer，直接播车机视频流，不下载）
/// 用 SwiftUI 包一层，右上角提供显式「关闭」按钮——
/// 否则 AVPlayerViewController 直接 fullScreenCover 时系统不会显示 Done，用户退不出去。
private struct VideoPlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topTrailing) {
            PlayerViewController(url: url).ignoresSafeArea()
            Button { dismiss() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.down")
                    Text("关闭")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
            }
            .padding(.trailing, 16)
            .padding(.top, 16)
            .accessibilityLabel("关闭视频播放")
        }
    }
}

private struct PlayerViewController: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = AVPlayer(url: url)
        vc.player?.play()
        vc.allowsPictureInPicturePlayback = true
        return vc
    }
    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
}

// MARK: - 下载完成提示（明确告知保存位置）
private struct SavedFileSheet: View {
    let url: URL
    let onShare: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52)).foregroundStyle(.green)
            Text("已保存到「文件」App").font(.system(size: 17, weight: .bold))
            Text("位置：我的 iPhone → CarRemote → DVR\n文件名：\(url.lastPathComponent)")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("分享 / 存储", action: onShare)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(Color.accentColor).foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Button("完成") { dismiss() }
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(Color.secondary.opacity(0.15)).foregroundStyle(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(24)
    }
}

// MARK: - 系统分享面板
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
