import SwiftUI
import CarCore

/// 登录视图模型：短信验证码登录，直连长安官方服务器（不经自建网站）。
@MainActor
final class LoginViewModel: ObservableObject {

    @Published var phone = ""
    @Published var smsCode = ""
    @Published var isSubmitting = false
    @Published var isSending = false
    @Published var errorMessage: String?
    @Published var infoMessage: String?
    @Published var cooldown = 0

    private var cooldownTask: Task<Void, Never>?

    /// 激活时绑定的手机号：预填且锁定，确保登录账号与激活账号一致
    var lockedPhone: String { SharedStore.loadActivatedPhone() ?? "" }

    var canSubmit: Bool {
        !isSubmitting && phone.count == 11 && !smsCode.isEmpty
    }

    init() {
        phone = lockedPhone
    }

    // MARK: - 发送验证码（直连长安）

    func sendCode() {
        guard phone.count == 11, cooldown == 0, !isSending else { return }
        errorMessage = nil
        infoMessage = nil
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await ChanganAuthService.sendCode(phone: phone)
                infoMessage = "验证码已发送，请查收短信"
                startCooldown()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - 验证码登录（直连长安）

    func login(appState: AppState) {
        guard canSubmit else { return }
        // 双重校验：登录手机号必须与激活绑定手机号一致
        guard phone == lockedPhone else {
            errorMessage = "请使用激活时绑定的手机号登录"
            return
        }
        isSubmitting = true
        errorMessage = nil
        infoMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                let credentials = try await ChanganAuthService.login(phone: phone, code: smsCode)
                appState.loginCompleted(credentials)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - 验证码倒计时

    private func startCooldown() {
        cooldown = 60
        cooldownTask?.cancel()
        cooldownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.cooldown > 0 {
                    self.cooldown -= 1
                } else {
                    return
                }
            }
        }
    }
}
