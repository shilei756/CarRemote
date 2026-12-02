import Foundation

/// 全局接口配置。
///
/// 站点地址即站主自有的「长安控车系统」后端；
/// 车联网指令链路与官网 App 一致（长安车联网开放平台）。
public enum APIConfig {

    // MARK: - 站主自有后端

    /// 你的网站（提供登录 / 卡密 / 白名单 / 圈子 / 加密代理）
    /// 默认后端地址（换域名时站主可在 App 设置里覆盖，见 SharedStore.loadServerBaseURL）
    public static let defaultSiteBaseURL = "https://a9db267525c1cf6b2.app.workbuddy.host"
    /// 当前后端地址：站主自定义优先，否则用默认。全 App 统一走这里。
    public static var siteBaseURL: String {
        SharedStore.loadServerBaseURL() ?? defaultSiteBaseURL
    }

    /// 站点访问凭证（分享链接 ?sharecode=）。网关会拦截没有 sharecode 的请求。
    /// 由 APIClient 对「所有发往站主域名的请求」统一注入，上层无需关心。
    public static let siteShareCode = "XQVATDNHMB"

    /// 判断 URL 是否指向站主自有域名（需要注入 sharecode）。
    /// 长安官方车联网接口（m.iov.changan.com.cn 等）返回 false，不受影响。
    public static func isSiteURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let siteHost = URL(string: siteBaseURL)?.host?.lowercased()
            ?? URL(string: defaultSiteBaseURL)?.host?.lowercased()
        return host == siteHost
    }

    /// 卡密获取联系方式（展示在体验网关页面）
    public static let ownerContactQQ = "2317665079"

    /// 站主手机号（神兽主题等内测功能的本地快速预判）
    public static let ownerPhone = "18595464954"

    // MARK: - 长安车联网开放平台

    /// OAuth client_id（与官网 App 一致）
    public static let changanOAuthClientID = "2c918082632162010163388048d60158"

    /// inCall 刷新令牌换取 access_token
    public static let inCallTokenURL = "https://incallapi.changan.com.cn/cac/api/v1/oauth2/refresh_token"

    /// 车联网 API 基础地址
    public static let iovBaseURL = "https://m.iov.changan.com.cn/app2/api"

    // MARK: - 激活码服务（Cloudflare Worker）

    /// 激活码核验后端：一次作废 + 绑定手机号。
    /// 国内访问不稳时可改绑自定义域名，只需替换这里。
    public static let activationBaseURL = "https://carremote-activate.2317665079.workers.dev"

    // MARK: - 共享容器（与描述文件 Entitlements 对应）

    /// App Group：App 与小组件共享数据
    public static let appGroupIdentifier = "group.6cd6b6c14418f98a.1"

    /// Keychain 共享组：App 与小组件共享登录凭据
    public static let keychainAccessGroup = "7NSH43RT4Z.carremote"

    /// 自定义 URL Scheme：小组件点击唤起 App
    public static let urlScheme = "carremote"

    /// 默认车型显示名
    public static let defaultCarName = "我的爱车"
}
