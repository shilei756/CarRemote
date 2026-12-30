import SwiftUI
import WebKit
import CarCore

// =============================================================
//  1.27 车牌设置（参照「岁岁长安」v1.37 GA36 方案）
//  「我的」→「车牌」进入；编辑后实时贴到 3D 车模前后保险杠，只存本机。
//  车牌绘制与 3D 贴图共用 plateart.js，预览与实车效果完全一致。
// =============================================================

struct CarPlateView: View {
    @State private var draft: CarPlateConfig = CarPlateConfig.load()
    @State private var tune: CarPlateConfig.Tune
    @State private var isFront: Bool = true
    @State private var toastText: String?
    @State private var toastTask: DispatchWorkItem?

    private let modelCode: String

    init() {
        let code = SharedStore.loadSettings().carModelStyle.model3DName ?? "c211.glb"
        modelCode = code
        _tune = State(initialValue: CarPlateConfig.loadTune(modelCode: code))
    }

    private var currentModelName: String {
        SharedStore.loadSettings().carModelStyle.displayName
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 实时牌面预览（与 3D 贴图共用同一绘制引擎）
                PlatePreviewWebView(config: draft)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1024 / 326, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .accessibilityLabel("车牌预览：\(draft.summary)")

                Text("贴在 3D 车模的前后保险杠上，只在本机显示。")
                    .font(.system(size: 11))
                    .foregroundStyle(WebTheme.faint)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)
                    .padding(.bottom, 16)

                // 类型分段
                segmentRow(
                    items: CarPlateConfig.PlateType.allCases.map { $0.title },
                    selected: draft.type.title,
                    accessibility: "车牌类型"
                ) { index in
                    let t = CarPlateConfig.PlateType.allCases[index]
                    chooseType(t)
                }
                .padding(.horizontal, 16)

                // 省份
                sectionHeader("省份")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8),
                          spacing: 6) {
                    ForEach(CarPlateConfig.provinces, id: \.self) { p in
                        Button {
                            draft.prov = p
                            commit()
                        } label: {
                            Text(p)
                                .font(.system(size: 12, weight: draft.prov == p ? .bold : .regular))
                                .foregroundStyle(draft.prov == p ? Color(hex: 0x14161c) : WebTheme.txt)
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(draft.prov == p ? Color(hex: 0xf4f6fa) : WebTheme.card2)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(draft.prov == p ? Color(hex: 0xf4f6fa) : WebTheme.border,
                                                lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("省份 \(p)\(draft.prov == p ? "，已选中" : "")")
                    }
                }
                .padding(.horizontal, 16)

                // 车牌号槽位
                sectionHeader("车牌号", trailing: "\(draft.num.count)/\(draft.maxLength)")
                HStack(alignment: .center, spacing: 5) {
                    slot(draft.prov, placeholder: false)
                    slot(draft.num.isEmpty ? "A" : String(draft.num.prefix(1)),
                         placeholder: draft.num.isEmpty)
                    Text("·")
                        .font(.system(size: 15))
                        .foregroundStyle(WebTheme.faint)
                        .frame(width: 10)
                    ForEach(1..<draft.maxLength, id: \.self) { i in
                        let ch = i < draft.num.count ? String(draft.num[draft.num.index(draft.num.startIndex, offsetBy: i)]) : ""
                        slot(ch, placeholder: ch.isEmpty)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)

                // 自定义键盘（7 列）
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 7),
                          spacing: 7) {
                    ForEach(CarPlateConfig.keys, id: \.self) { k in
                        keyButton(k, label: k) { input(k) }
                    }
                    keyButton("back", label: "←") { input("back") }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Button { input("clear") } label: {
                    Text("清空")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WebTheme.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(WebTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(WebTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 7)
                .accessibilityLabel("清空车牌号")

                Text("车牌号不使用字母 I、O，避免与数字 1、0 混淆；第二位须为字母。")
                    .font(.system(size: 11))
                    .foregroundStyle(WebTheme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.top, 10)

                // 位置微调（按车型保存）
                sectionHeader("位置微调（按车型保存）", trailing: currentModelName)
                segmentRow(items: ["前牌", "后牌"],
                           selected: isFront ? "前牌" : "后牌",
                           accessibility: "微调车牌位置") { index in
                    isFront = (index == 0)
                }
                .padding(.horizontal, 16)

                VStack(spacing: 6) {
                    tuneSlider("左右", value: binding(\.dx), range: -0.12...0.12, step: 0.002,
                               format: { "\(Int(($0 * 1000).rounded()))mm" }, label: "左右微调")
                    tuneSlider("上下", value: binding(\.dy), range: -0.12...0.12, step: 0.002,
                               format: { "\(Int(($0 * 1000).rounded()))mm" }, label: "上下微调")
                    tuneSlider("进退", value: binding(\.dz), range: -0.06...0.06, step: 0.001,
                               format: { "\(Int(($0 * 1000).rounded()))mm" }, label: "前后微调")
                    tuneSlider("大小", value: binding(\.sc), range: 0.6...1.6, step: 0.02,
                               format: { "\(Int(($0 * 100).rounded()))%" }, label: "车牌大小")
                    tuneSlider("倾角", value: binding(\.tilt), range: -25...25, step: 1,
                               format: { "\(Int($0.rounded()))°" }, label: "车牌倾角")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Button {
                    if isFront { tune.F = CarPlateConfig.TuneAxis() }
                    else { tune.R = CarPlateConfig.TuneAxis() }
                    CarPlateConfig.saveTune(tune, modelCode: modelCode)
                    showToast("已恢复\(isFront ? "前牌" : "后牌")默认位置")
                } label: {
                    Text("恢复默认")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(WebTheme.txt)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(WebTheme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
        .background { WebConsoleBackground().ignoresSafeArea() }
        .navigationTitle("车牌")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let toastText {
                Text(toastText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.72))
                    .clipShape(Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: CarPlateConfig.didChange)) { _ in
            draft = CarPlateConfig.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: CarPlateConfig.didChangeTune)) { _ in
            tune = CarPlateConfig.loadTune(modelCode: modelCode)
        }
    }

    // MARK: - 交互

    private func commit() {
        CarPlateConfig.save(draft)
    }

    private func chooseType(_ t: CarPlateConfig.PlateType) {
        draft.type = t
        if t == .none {
            draft.on = false
        } else {
            draft.on = true
            if draft.num.isEmpty {
                draft.num = t == .green ? "AD12345" : "A12345"
            }
            draft.num = String(draft.num.prefix(draft.maxLength))
            if let first = draft.num.first, !CarPlateConfig.letters.contains(String(first)) {
                draft.num = (t == .green ? "AD" : "A") + draft.num.dropFirst()
                draft.num = String(draft.num.prefix(draft.maxLength))
            }
        }
        commit()
    }

    private func input(_ key: String) {
        if draft.type == .none {
            chooseType(.blue)
        }
        if key == "back" {
            if !draft.num.isEmpty { draft.num.removeLast() }
        } else if key == "clear" {
            draft.num = ""
        } else if draft.num.count < draft.maxLength {
            if draft.num.isEmpty && !CarPlateConfig.letters.contains(key) {
                showToast("车牌第二位要选字母")
                return
            }
            draft.num += key
        }
        commit()
    }

    private func showToast(_ text: String) {
        toastText = text
        VoiceAnnouncementCenter.shared.speak(text)
        toastTask?.cancel()
        let task = DispatchWorkItem { toastText = nil }
        toastTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: task)
    }

    private func binding(_ key: WritableKeyPath<CarPlateConfig.TuneAxis, Double>) -> Binding<Double> {
        Binding(
            get: { (isFront ? tune.F : tune.R)[keyPath: key] },
            set: { newValue in
                if isFront { tune.F[keyPath: key] = newValue }
                else { tune.R[keyPath: key] = newValue }
                CarPlateConfig.saveTune(tune, modelCode: modelCode)
            }
        )
    }

    // MARK: - 组件

    private func sectionHeader(_ title: String, trailing: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 11.5))
                .foregroundStyle(WebTheme.muted)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundStyle(WebTheme.faint)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private func segmentRow(items: [String], selected: String, accessibility: String,
                            onSelect: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                let on = items[i] == selected
                Button {
                    onSelect(i)
                } label: {
                    Text(items[i])
                        .font(.system(size: 12.5, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? .white : WebTheme.txt)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(on ? WebTheme.blue.opacity(0.55) : WebTheme.card2)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(on ? WebTheme.blue.opacity(0.85) : WebTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(accessibility)：\(items[i])\(on ? "，已选中" : "")")
            }
        }
    }

    private func slot(_ ch: String, placeholder: Bool) -> some View {
        Text(ch)
            .font(.system(size: 16, weight: placeholder ? .regular : .bold))
            .foregroundStyle(placeholder ? WebTheme.faint : WebTheme.txt)
            .frame(width: 30, height: 42)
            .background(WebTheme.card2.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(WebTheme.border, lineWidth: 1)
            )
    }

    private func keyButton(_ key: String, label: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: key.count == 1 ? 13.5 : 12, weight: .semibold))
                .foregroundStyle(WebTheme.txt)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(WebTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(WebTheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key == "back" ? "删除一位" : "输入 \(label)")
    }

    private func tuneSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                            step: Double, format: (Double) -> String, label: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(WebTheme.muted)
                .frame(width: 36, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .tint(WebTheme.blue)
                .accessibilityLabel(label)
            Text(format(value.wrappedValue))
                .font(.system(size: 11))
                .foregroundStyle(WebTheme.muted)
                .frame(width: 58, alignment: .trailing)
        }
    }
}

// =============================================================
//  车牌预览（轻量 WKWebView，复用 plateart.js 保证与 3D 贴图一致）
// =============================================================
private struct PlatePreviewWebView: UIViewRepresentable {
    let config: CarPlateConfig

    func makeCoordinator() -> Coordinator { Coordinator(config: config) }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var webView: WKWebView?
        var config: CarPlateConfig

        init(config: CarPlateConfig) { self.config = config }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "plateReady" { apply() }
        }

        func apply() {
            guard let webView else { return }
            let json = (try? JSONSerialization.data(withJSONObject: config.jsObject, options: []))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            webView.evaluateJavaScript("window.setPreviewPlate && window.setPreviewPlate(\(json));",
                                       completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            self.webView = webView
            apply()
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(CarLocal3DAssetHandler(), forURLScheme: CarLocal3DAssetHandler.scheme)
        cfg.userContentController.add(context.coordinator, name: "plateReady")
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        if let url = URL(string: "carlocal://\(CarLocal3DAssetHandler.host)/plate-preview.html") {
            webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.config = config
        context.coordinator.apply()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "plateReady")
    }
}
