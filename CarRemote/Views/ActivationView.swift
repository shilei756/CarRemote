import SwiftUI
import CarCore

/// 激活码门禁：未激活的设备打开 App 第一屏。
/// 输入激活码 + 手机号 → 云端核验（一次作废、绑定该手机号）→ 通过后进入登录。
struct ActivationView: View {
    @EnvironmentObject private var appState: AppState

    @State private var code = ""
    @State private var phone = ""
    @State private var isVerifying = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case code, phone }

    private var canSubmit: Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12 && phone.count == 11
    }

    var body: some View {
        NavStack {
            ZStack {
                WebLoginBackground()
                ScrollView {
                    VStack(spacing: 22) {
                        Spacer(minLength: 24)

                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(WebLoginTheme.logoGradient)
                                .frame(width: 56, height: 56)
                                .shadow(color: WebLoginTheme.cyan.opacity(0.35), radius: 24, x: 0, y: 8)
                            Image(systemName: "key.fill")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(.white)
                        }

                        VStack(spacing: 8) {
                            Text("需要激活码")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(WebLoginTheme.txt)
                            Text("首次使用请输入激活码，并绑定你的手机号。一个激活码只能用一次。")
                                .font(.system(size: 13))
                                .foregroundStyle(WebLoginTheme.muted)
                                .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 14) {
                            // 激活码
                            HStack(spacing: 10) {
                                Image(systemName: "key.fill")
                                    .foregroundStyle(WebLoginTheme.faint)
                                    .frame(width: 18)
                                TextField("CR-XXXX-XXXX-XXXX", text: $code)
                                    .textInputAutocapitalization(.characters)
                                    .autocapitalization(.none)
                                    .autocorrectionDisabled()
                                    .font(.system(.body, design: .monospaced))
                                    .focused($focus, equals: .code)
                                    .foregroundStyle(WebLoginTheme.txt)
                                    .tint(WebLoginTheme.cyan)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(WebLoginTheme.bg0.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(WebLoginTheme.border, lineWidth: 1.5)
                            )

                            // 手机号
                            HStack(spacing: 10) {
                                Image(systemName: "phone")
                                    .foregroundStyle(WebLoginTheme.faint)
                                    .frame(width: 18)
                                TextField("绑定手机号（11 位）", text: $phone)
                                    .keyboardType(.numberPad)
                                    .textContentType(.telephoneNumber)
                                    .font(.system(.body, design: .monospaced))
                                    .focused($focus, equals: .phone)
                                    .foregroundStyle(WebLoginTheme.txt)
                                    .tint(WebLoginTheme.cyan)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(WebLoginTheme.bg0.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(WebLoginTheme.border, lineWidth: 1.5)
                            )

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WebLoginTheme.blue)
                                    .multilineTextAlignment(.center)
                            }

                            Button {
                                verify()
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(WebLoginTheme.primaryGradient)
                                        .shadow(color: Color(hex: 0xdc2626).opacity(0.4), radius: 22, x: 0, y: 8)
                                    if isVerifying {
                                        ProgressView().tint(.white)
                                    } else {
                                        Text("激活并继续")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit || isVerifying)

                            Text("激活码从站主处获取；激活后可用短信验证码登录车联网。")
                                .font(.system(size: 11))
                                .foregroundStyle(WebLoginTheme.faint)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 8)

                        Spacer(minLength: 24)
                    }
                    .padding(24)
                }
            }
            .onAppear { focus = .code }
        }
    }

    private func verify() {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedCode.count >= 12, phone.count == 11 else { return }
        isVerifying = true
        errorMessage = nil
        Task {
            defer { isVerifying = false }
            do {
                let result = try await ActivationService.activate(code: trimmedCode, phone: phone)
                if result.ok {
                    await MainActor.run { appState.activationCompleted(phone: phone) }
                } else {
                    errorMessage = result.message.isEmpty ? "激活失败，请检查激活码" : result.message
                }
            } catch {
                errorMessage = "无法连接激活服务，请检查网络后重试"
            }
        }
    }
}
