import Foundation
import Security

/// 长安官方 App 原生控车通道（m.iov.changan.com.cn /app2/api/...）。
///
/// 与「开放平台通道」（ACService.executeOfficial，open.iov.changan.com.cn）不同：
/// 这条通道走官方 App 云端，支持开空调时携带目标温度（18~32℃）与风量（1~5 档），
/// 协议来自逆向长安启源 App（github.com/bilibiligta/changan-qiyuan，2026-10 真车实测跑通）。
///
/// 链路：access_token → carId → pinVerifyCode(一次性) → RSA 公钥 → 加密 PIN → execute(v1)。
/// 全部直连长安官方服务器，不依赖自建网站。
public enum NativeControlService {

    // MARK: - 错误

    public enum ControlError: LocalizedError {
        case invalidURL
        case decode(String)
        case server(String)

        public var errorDescription: String? {
            switch self {
            case .invalidURL: return "接口地址异常"
            case .decode(let m): return m
            case .server(let m): return m
            }
        }
    }

    // MARK: - 参数

    public struct ACParams: Sendable {
        public let temperature: Int?   // 18~32
        public let windLevel: Int?     // 1~5

        public init(temperature: Int? = nil, windLevel: Int? = nil) {
            self.temperature = temperature
            self.windLevel = windLevel
        }
    }

    // MARK: - 对外入口

    /// 开空调（携带温度 + 风量）
    public static func openAir(credentials: Credentials, params: ACParams) async throws -> CommandResult {
        var extra: [String: String] = ["airStatus": "1"]
        if let t = params.temperature, (16...32).contains(t) { extra["temperature"] = String(t) }
        if let w = params.windLevel, (1...5).contains(w) { extra["windLevel"] = String(w) }
        return try await execute(cmd: "OpenAir", credentials: credentials, extra: extra)
    }

    /// 关空调
    public static func closeAir(credentials: Credentials) async throws -> CommandResult {
        try await execute(cmd: "CloseAir", credentials: credentials, extra: ["airStatus": "0"])
    }

    /// 是否具备原生通道条件（有控车码即可）
    public static func isAvailable(credentials: Credentials?) -> Bool {
        guard let credentials else { return false }
        return !credentials.pin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 核心执行

    private static func execute(cmd: String, credentials: Credentials, extra: [String: String]) async throws -> CommandResult {
        // 1. access_token
        let (token, updated) = try await AuthService.validAccessToken(for: credentials)
        SharedStore.saveCredentials(updated)

        // 2. carId（列表第一个）
        let cars = try await CarService.fetchCars(accessToken: token)
        guard let car = cars.first else {
            throw ControlError.server("未获取到车辆信息")
        }
        let carId = car.carId

        // 3. pinVerifyCode（一次性，每次重新取）
        guard let vcURL = URL(string: APIConfig.iovBaseURL + "/control/createPinVerifyCode") else {
            throw ControlError.invalidURL
        }
        let vcObject = try await APIClient.postForm(
            vcURL,
            params: [("token", token), ("carId", carId)],
            headers: APIClient.changanHeaders
        )
        guard let vcDict = vcObject as? [String: Any],
              let pinVerifyCode = vcDict.string("data"), !pinVerifyCode.isEmpty else {
            throw ControlError.server("PIN 校验初始化失败")
        }

        // 4. RSA 公钥 + 本地加密 PIN
        guard var keyComponents = URLComponents(string: APIConfig.iovBaseURL + "/security/key") else {
            throw ControlError.invalidURL
        }
        keyComponents.queryItems = [URLQueryItem(name: "token", value: token)]
        let keyObject = try await APIClient.getJSON(keyComponents.url!, headers: APIClient.changanHeaders)
        guard let keyDict = keyObject as? [String: Any],
              let publicKeyB64 = keyDict.string("data"), !publicKeyB64.isEmpty else {
            throw ControlError.server("安全密钥获取失败")
        }
        let encryptedPIN = try RSAHelper.encryptPKCS1v15(credentials.pin, publicKeyBase64: publicKeyB64)

        // 5. 下发（v1 端点，form）
        guard let executeURL = URL(string: APIConfig.iovBaseURL + "/control/execute") else {
            throw ControlError.invalidURL
        }
        var params: [(String, String)] = [
            ("token", token),
            ("carId", carId),
            ("cmd", cmd),
            ("pin", encryptedPIN),
            ("pinVerifyCode", pinVerifyCode)
        ]
        extra.forEach { params.append(($0.key, $0.value)) }
        let executeObject = try await APIClient.postForm(
            executeURL, params: params, headers: APIClient.changanHeaders
        )
        guard let dict = executeObject as? [String: Any] else {
            throw ControlError.decode("指令响应解析失败")
        }
        let code = dict.int("code") ?? (dict.string("code").flatMap { Int($0) } ?? -1)
        let success = dict.bool("success") == true || code == 0 || code == 200
        let message = dict.string("msg") ?? dict.string("message")
            ?? (success ? "指令已发送到车机" : "车辆未接受指令")
        let taskId = (dict["data"] as? [String: Any])?.string("taskId")

        // 1004 = 需要短信码授权控车；给明确指引
        if code == 1004 {
            return CommandResult(ok: false, message: "\(message)（需先做一次控车短信授权）", taskId: taskId)
        }
        return CommandResult(ok: success, message: "\(message) [code=\(code)]", taskId: taskId)
    }
}

// MARK: - RSA PKCS#1 v1.5 加密

public enum RSAHelper {
    public static func encryptPKCS1v15(_ plain: String, publicKeyBase64: String) throws -> String {
        guard let der = Data(base64Encoded: publicKeyBase64) else {
            throw NativeControlService.ControlError.server("公钥格式错误")
        }
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error) else {
            throw NativeControlService.ControlError.server("公钥解析失败：\(error?.takeRetainedValue().localizedDescription ?? "")")
        }
        guard let cipher = SecKeyCreateEncryptedData(
            key,
            .rsaEncryptionPKCS1,
            Data(plain.utf8) as CFData,
            &error
        ) else {
            throw NativeControlService.ControlError.server("PIN 加密失败：\(error?.takeRetainedValue().localizedDescription ?? "")")
        }
        return (cipher as Data).base64EncodedString()
    }
}
