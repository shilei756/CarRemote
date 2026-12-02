import Foundation

/// 长安官方短信验证码登录：直连长安服务器，不经任何自建网站。
/// 协议来源：官方 inCall App（岁岁长安 v5.17）同款接口逆向。
///
/// - 发码：POST incallapi.changan.com.cn/api/sms/sendAuthcode  body: phone=xxx
/// - 登录：POST incallapi.changan.com.cn/app2/api/oauth2login/token/stageOne
///         body: mobile=xxx&vercode=xxx → data.access_token / refresh_token / expires_in
public enum ChanganAuthService {

    /// 发送短信验证码
    public static func sendCode(phone: String) async throws {
        guard phone.count == 11, phone.hasPrefix("1") else {
            throw APIError.server("请输入正确的 11 位手机号")
        }
        guard let url = URL(string: "https://incallapi.changan.com.cn/api/sms/sendAuthcode") else {
            throw APIError.invalidURL
        }
        _ = try await APIClient.postForm(
            url,
            params: [("phone", phone)],
            headers: APIClient.changanHeaders
        )
    }

    /// 验证码登录：返回官方凭据（refToken=refresh_token，accessToken=access_token）
    public static func login(phone: String, code: String) async throws -> Credentials {
        guard phone.count == 11, phone.hasPrefix("1") else {
            throw APIError.server("请输入正确的 11 位手机号")
        }
        guard !code.isEmpty else {
            throw APIError.server("请输入短信验证码")
        }
        guard let url = URL(string: "https://incallapi.changan.com.cn/app2/api/oauth2login/token/stageOne") else {
            throw APIError.invalidURL
        }
        let object = try await APIClient.postForm(
            url,
            params: [("mobile", phone), ("vercode", code)],
            headers: APIClient.changanHeaders
        )
        guard let dict = object as? [String: Any] else {
            throw APIError.server("登录响应异常")
        }
        let codeValue = dict.int("code") ?? -1
        guard codeValue == 0 else {
            let msg = dict.string("msg") ?? "验证码错误或已过期"
            throw APIError.server(msg)
        }
        guard let data = dict["data"] as? [String: Any],
              let accessToken = data.string("access_token"), !accessToken.isEmpty else {
            throw APIError.server("登录未返回 access_token，请重试")
        }
        let refreshToken = data.string("refresh_token") ?? ""
        let expiresIn = data.double("expires_in") ?? 7200
        let expiry = Date().addingTimeInterval(max(60, expiresIn - 60))
        // pin 在验证码登录里不存在，留空；refToken 存官方 refresh_token。
        return Credentials(
            phone: phone,
            pin: "",
            refToken: refreshToken,
            accessToken: accessToken,
            accessTokenExpiry: expiry
        )
    }

    /// 刷新 access_token（供 AuthService.validAccessToken 之外单独使用；
    /// 现有 validAccessToken 已用 inCall refresh_token 接口，逻辑一致可复用）。
    public static func refresh(refreshToken: String) async throws -> (token: String, refresh: String, expiry: Date) {
        guard var components = URLComponents(string: "https://m.iov.changan.com.cn/cac/api/v1/oauth2/refresh_token") else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: APIConfig.changanOAuthClientID),
            URLQueryItem(name: "refresh_token", value: refreshToken)
        ]
        guard let url = components.url else { throw APIError.invalidURL }
        let object = try await APIClient.getJSON(url, headers: APIClient.changanHeaders)
        guard let dict = object as? [String: Any],
              dict.string("status_code") == "0",
              let token = dict.string("access_token"), !token.isEmpty else {
            throw APIError.server("官网凭证已失效，请重新验证码登录")
        }
        let newRefresh = dict.string("refresh_token") ?? refreshToken
        let expiresIn = dict.double("expires_in") ?? 7200
        return (token, newRefresh, Date().addingTimeInterval(max(60, expiresIn - 60)))
    }
}
