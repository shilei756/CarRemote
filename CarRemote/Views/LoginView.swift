import SwiftUI
import CarCore

/// 短信验证码登录：手机号（激活时绑定，锁定）+ 验证码，直连长安官方服务器。
struct LoginView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = LoginViewModel()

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
                            Image(systemName: "car.circle")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(.white)
                        }

                        VStack(spacing: 8) {
                            Text("验证码登录")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(WebLoginTheme.txt)
                            Text("直连长安车联网，短信验证码登录，无需控车码。")
                                .font(.system(size: 13))
                                .foregroundStyle(WebLoginTheme.muted)
                                .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 14) {
                            // 手机号（锁定，激活时绑定）
                            HStack(spacing: 10) {
                                Image(systemName: "phone")
                                    .foregroundStyle(WebLoginTheme.faint)
                                    .frame(width: 18)
                                TextField("手机号", text: $viewModel.phone)
                                    .keyboardType(.numberPad)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(WebLoginTheme.txt)
                                    .disabled(!viewModel.lockedPhone.isEmpty)
                                if !viewModel.lockedPhone.isEmpty {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(WebLoginTheme.faint)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(WebLoginTheme.bg0.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(WebLoginTheme.border, lineWidth: 1.5)
                            )

                            // 验证码 + 获取按钮
                            HStack(spacing: 10) {
                                Image(systemName: "message")
                                    .foregroundStyle(WebLoginTheme.faint)
                                    .frame(width: 18)
                                TextField("短信验证码", text: $viewModel.smsCode)
                                    .keyboardType(.numberPad)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(WebLoginTheme.txt)
                                    .tint(WebLoginTheme.cyan)
                                Button {
                                    viewModel.sendCode()
                                } label: {
                                    if viewModel.isSending {
                                        ProgressView().tint(WebLoginTheme.cyan).frame(width: 88)
                                    } else {
                                        Text(viewModel.cooldown > 0 ? "\(viewModel.cooldown)s" : "获取验证码")
                                            .font(.subheadline.bold())
                                            .frame(width: 88)
                                            .foregroundStyle(WebLoginTheme.cyan)
                                    }
                                }
                                .disabled(viewModel.cooldown > 0 || viewModel.phone.count != 11 || viewModel.isSending)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(WebLoginTheme.bg0.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(WebLoginTheme.border, lineWidth: 1.5)
                            )

                            if let errorMessage = appState.errorMessage ?? viewModel.errorMessage {
                                Text(errorMessage)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WebLoginTheme.blue)
                                    .multilineTextAlignment(.center)
                            }
                            if let infoMessage = viewModel.infoMessage {
                                Text(infoMessage)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.green)
                                    .multilineTextAlignment(.center)
                            }

                            Button {
                                appState.errorMessage = nil
                                viewModel.login(appState: appState)
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(WebLoginTheme.primaryGradient)
                                        .shadow(color: Color(hex: 0xdc2626).opacity(0.4), radius: 22, x: 0, y: 8)
                                    if viewModel.isSubmitting {
                                        ProgressView().tint(.white)
                                    } else {
                                        Text("登录")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                            }
                            .buttonStyle(.plain)
                            .disabled(!viewModel.canSubmit)
                        }
                        .padding(.horizontal, 8)

                        Spacer(minLength: 24)
                    }
                    .padding(24)
                }
            }
        }
    }
}
