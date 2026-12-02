import Foundation

/// 激活码服务：对接自建 Cloudflare Worker，实现「一次作废 + 绑定手机号」。
/// Worker 地址见 APIConfig.activationBaseURL。所有密钥都在服务端，App 内不含任何激活码。
public enum ActivationService {

    /// 激活结果
    public struct Result: Sendable {
        public let ok: Bool
        public let message: String
        public init(ok: Bool, message: String) {
            self.ok = ok
            self.message = message
        }
    }

    /// 用激活码 + 手机号激活（一次作废，绑定该手机号）
    public static func activate(code: String, phone: String) async throws -> Result {
        guard let url = URL(string: APIConfig.activationBaseURL + "/activate") else {
            throw APIError.invalidURL
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            "phone": phone
        ])
        let object = try await APIClient.request(
            url, method: "POST",
            headers: ["Content-Type": "application/json"],
            body: body
        )
        guard let dict = object as? [String: Any] else {
            throw APIError.server("激活服务返回异常")
        }
        return Result(
            ok: dict.bool("ok") ?? false,
            message: dict.string("message") ?? ""
        )
    }

    /// 查询该手机号是否已激活（App 启动时校验）
    public static func isActivated(phone: String) async throws -> Bool {
        guard var components = URLComponents(string: APIConfig.activationBaseURL + "/check") else {
            throw APIError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "phone", value: phone)]
        guard let url = components.url else { throw APIError.invalidURL }
        let object = try await APIClient.getJSON(url)
        guard let dict = object as? [String: Any] else { return false }
        return dict.bool("ok") == true && dict.bool("activated") == true
    }
}
