import SwiftUI
import CarCore

// =============================================================
// 近程通信 · 行车记录仪（1.14.0）
// 连车机 WiFi → 探测网关 → 拉文件列表 → 下载并导出到「文件/相册」
// 全程带诊断日志，网关地址可配置，便于真机测试快速校正。
// =============================================================

struct NearbyCommunicationView: View {
    @ObservedObject private var svc = NearbyCommunicationService.shared
    @State private var gatewayDraft = NearbyCommunicationService.shared.gateway
    @State private var files: [DVRFile] = []
    @State private var showShare = false
    @State private var shareURLs: [URL] = []
    @State private var showGatewayEditor = false

    var body: some View {
        NavStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    gatewayCard
                    actionCard
                    if !files.isEmpty { fileListCard }
                    if !svc.logs.isEmpty { logCard }
                }
                .padding(16)
            }
            .background(WebConsoleBackground().ignoresSafeArea())
            .navigationTitle("近程通信")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showShare) {
                ShareSheet(items: shareURLs)
            }
        }
    }

    // MARK: 顶部说明
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(WebTheme.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("行车记录仪 · 近程导出")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(WebTheme.txt)
                    Text("通过车机 WiFi 直连导出记录仪视频")
                        .font(.system(size: 12))
                        .foregroundStyle(WebTheme.muted)
                }
            }
            Divider()
            Text("使用前请先打开手机 WiFi，连接车辆发出的热点（名称形如 Changan_xxx / DVR_xxx），再回到本页操作。连接热点期间手机可能暂时无法上网，属正常现象。")
                .font(.system(size: 12))
                .foregroundStyle(WebTheme.muted)
            HStack(spacing: 6) {
                Image(systemName: "wifi")
                    .font(.system(size: 12))
                Text("请到系统「设置 → 无线局域网」确认已连接车机热点")
                    .font(.system(size: 12))
            }
            .foregroundStyle(WebTheme.amber)
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "hand.raised.fingers.spread")
                    .font(.system(size: 12))
                Text("首次探测会弹出「本地网络」权限框，请点允许；若之前点过拒绝，请到「设置 → 长安控车 → 本地网络」开启")
                    .font(.system(size: 12))
            }
            .foregroundStyle(WebTheme.amber)
        }
        .padding(14)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    // MARK: 网关配置
    private var gatewayCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("车机网关地址", systemImage: "server.rack")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Button("修改") { gatewayDraft = svc.gateway; showGatewayEditor = true }
                    .font(.system(size: 13))
                    .foregroundStyle(WebTheme.blue)
            }
            Text(svc.gateway)
                .font(.system(size: 13).monospaced())
                .foregroundStyle(WebTheme.muted)
            Text("默认 192.168.1.1。若你的车机热点网关不同，点「修改」改成实际地址（可在手机 WiFi 详情里看「路由器/IP 地址」）。")
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.muted)
        }
        .padding(14)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
        .alert("车机网关地址", isPresented: $showGatewayEditor) {
            TextField("http://192.168.1.1", text: $gatewayDraft)
                .autocapitalization(.none)
                .keyboardType(.URL)
            Button("取消", role: .cancel) { }
            Button("保存") { svc.gateway = gatewayDraft.trimmingCharacters(in: .whitespaces) }
        } message: {
            Text("填写车机热点网关地址，含 http:// 前缀")
        }
    }

    // MARK: 操作
    private var actionCard: some View {
        VStack(spacing: 12) {
            Button {
                Task { await svc.probe() }
            } label: {
                HStack {
                    if svc.isConnecting { ProgressView().scaleEffect(0.8) }
                    Image(systemName: "dot.radiowaves.left.and.right")
                    Text(svc.isConnecting ? "正在探测..." : "1 · 探测网关连接")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WebTheme.blue.opacity(0.12))
                .foregroundStyle(WebTheme.blue)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(svc.isConnecting)

            Button {
                Task {
                    let list = await svc.fetchFiles()
                    await MainActor.run { files = list }
                }
            } label: {
                HStack {
                    Image(systemName: "folder.badge.gearshape")
                    Text("2 · 读取记录仪文件列表")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WebTheme.green.opacity(0.12))
                .foregroundStyle(WebTheme.green)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(svc.isConnecting)

            if let err = svc.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(err).font(.system(size: 12))
                }
                .foregroundStyle(WebTheme.red)
            }
        }
        .padding(14)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    // MARK: 文件列表
    private var fileListCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("记录仪文件（\(files.count)）", systemImage: "list.bullet.rectangle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Button("导出全部") {
                    Task {
                        var urls: [URL] = []
                        for f in files.prefix(20) {
                            if let u = await svc.download(f) { urls.append(u) }
                        }
                        await MainActor.run { shareURLs = urls; showShare = !urls.isEmpty }
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(WebTheme.blue)
            }
            ForEach(files) { f in
                HStack(spacing: 10) {
                    Image(systemName: f.isVideo ? "video.fill" : "photo.fill")
                        .foregroundStyle(f.isVideo ? WebTheme.blue : WebTheme.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name).font(.system(size: 13)).foregroundStyle(WebTheme.txt)
                        Text("\(f.size/1024) KB · \(f.type)")
                            .font(.system(size: 11)).foregroundStyle(WebTheme.muted)
                    }
                    Spacer()
                    Button {
                        Task {
                            if let u = await svc.download(f) {
                                await MainActor.run { shareURLs = [u]; showShare = true }
                            }
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundStyle(WebTheme.blue)
                    }
                }
                .padding(.vertical, 6)
                Divider()
            }
        }
        .padding(14)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    // MARK: 诊断日志
    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("诊断日志", systemImage: "doc.text.magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WebTheme.txt)
                Spacer()
                Button("清空") { svc.clearLogs() }
                    .font(.system(size: 12))
                    .foregroundStyle(WebTheme.muted)
            }
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(svc.logs, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11).monospaced())
                            .foregroundStyle(WebTheme.muted)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxHeight: 160)
        }
        .padding(14)
        .background(WebTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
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
