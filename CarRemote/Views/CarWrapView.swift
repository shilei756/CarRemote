import SwiftUI
import CarCore

// MARK: - 1.19 个性车皮（整车主题涂装 + 轮毂 + 刹车钳）
/// 对标截图：纯色车身 + 车门/引擎盖大图案贴花。本地 RealityKit 与云端 three.js
/// 共用 CarWrapStyle 定义与同名贴图，切换后两端车模同步更新。
struct CarWrapView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedWrap: String = SharedStore.loadCarWrap()
    @State private var selectedWheel: String = SharedStore.loadWheelStyle()
    @State private var selectedCaliper: String = SharedStore.loadCaliperColor()

    private let cols = 2

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 说明
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(WebTheme.blue)
                    Text("选择整车主题涂装，本地与云端车模会同步切换。涂装贴合车门、引擎盖等车身部件。")
                        .font(.system(size: 12))
                        .foregroundStyle(WebTheme.faint)
                }

                // 车身涂装
                sectionTitle("车身涂装", system: "car.fill")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(CarWrapStyle.all) { wrap in
                        wrapCard(wrap)
                    }
                }

                // 轮毂配色
                sectionTitle("轮毂配色", system: "circle.grid.cross")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(CarWrapStyle.wheels) { wheel in
                        wheelCard(wheel)
                    }
                }

                // 刹车钳配色
                sectionTitle("刹车钳配色", system: "circle")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(CarWrapStyle.calipers) { caliper in
                        caliperCard(caliper)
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
                Button("完成") { dismiss() }
                    .foregroundStyle(WebTheme.blue)
            }
        }
    }

    private func sectionTitle(_ title: String, system: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: system)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WebTheme.blue)
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(WebTheme.txt)
        }
        .padding(.top, 4)
    }

    private func wrapCard(_ wrap: CarWrapStyle.Wrap) -> some View {
        let selected = selectedWrap == wrap.id
        return Button {
            selectedWrap = wrap.id
            SharedStore.saveCarWrap(wrap.id)
        } label: {
            VStack(spacing: 0) {
                // 贴图预览
                ZStack(alignment: .topTrailing) {
                    if wrap.textureName.isEmpty {
                        // 原厂：渐变占位
                        Rectangle()
                            .fill(LinearGradient(colors: [WebTheme.card2, WebTheme.bg0],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: "car.fill").font(.system(size: 30)).foregroundStyle(WebTheme.faint))
                    } else if let img = UIImage(named: wrap.textureName) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Rectangle().fill(WebTheme.card2)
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
