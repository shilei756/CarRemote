import Foundation
import WebKit

/// 1.25：云端同款 three.js 引擎与车模资源全部内置，走 carlocal:// 本地协议。
/// 冷启动零网络等待，彻底解决「云端 GLB 下载慢 → 开场红 S 空等 → 车模啪一下出现 →
/// 两个 WebView 争带宽导致整页掉帧」。
final class CarLocal3DAssetHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "carlocal"
    static let host = "asset"

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let rawPath = url.path.removingPercentEncoding else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let rel = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        let file = resolve(rel)
        if let fileURL = file, let data = try? Data(contentsOf: fileURL) {
            let headers = [
                "Content-Type": mimeType(for: fileURL.pathExtension.lowercased()),
                "Content-Length": "\(data.count)",
                "Cache-Control": "no-store"
            ]
            let response = HTTPURLResponse(url: url, statusCode: 200,
                                           httpVersion: "HTTP/1.1", headerFields: headers)!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } else {
            let response = HTTPURLResponse(url: url, statusCode: 404,
                                           httpVersion: "HTTP/1.1", headerFields: nil)!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didFinish()
            NSLog("[CarLocal3D] missing asset: \(rel)")
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func resolve(_ rel: String) -> URL? {
        let clean = rel.isEmpty ? "index.html" : rel
        let ns = clean as NSString
        let dir = ns.deletingLastPathComponent
        // 关键：必须先取 lastPathComponent 再删扩展名。
        // 直接对 "3D/c211.glb" 调 deletingPathExtension 会得到 "3D/c211"，
        // 而 XcodeGen 把资源拍平到 Bundle 根（实际文件是 c211.glb），导致 GLB/贴图全部 404。
        let name = (ns.lastPathComponent as NSString).deletingPathExtension
        let ext = ns.pathExtension.lowercased()
        let flatFile = name + "." + ext
        let bundle = Bundle.main

        // 1) 先按相对路径直查（XcodeGen 保留目录结构时）
        for candidate in ["Cloud3D/\(clean)", clean, "Cloud3D/\(flatFile)", flatFile] {
            if let root = bundle.resourceURL,
               FileManager.default.fileExists(atPath: root.appendingPathComponent(candidate).path) {
                return root.appendingPathComponent(candidate)
            }
        }
        // 2) GLB 在 Resources/3DModel/Gallery，或拍平到 Bundle 根
        if dir.hasPrefix("3D") || ext == "glb" {
            for sub in ["3DModel/Gallery", "Gallery", nil] {
                if let u = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) { return u }
            }
        }
        // 2.5) 1.28：在线车皮贴图优先从本地缓存目录读取（由 CarWrapCatalogService 下载）
        if dir.hasSuffix("textures/wraps") || dir == "Wraps",
           let cached = CarWrapCatalogService.cachedTextureURL(for: name),
           FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        // 3) 车皮贴图复用 App 已有的 Resources/Wraps（10 款卡通皮，避免重复入包）
        if dir.hasSuffix("textures/wraps") || dir == "Wraps" {
            for sub in ["Wraps", nil] {
                if let u = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) { return u }
            }
        }
        // 4) 其余资源在 Cloud3D 或拍平到 Bundle 根
        for sub in ["Cloud3D/\(dir)", dir, "Cloud3D", nil] {
            let subOpt: String? = (sub?.isEmpty == true) ? nil : sub
            if let u = bundle.url(forResource: name, withExtension: ext, subdirectory: subOpt) { return u }
        }
        return nil
    }

    private func mimeType(for ext: String) -> String {
        switch ext {
        case "html": return "text/html; charset=utf-8"
        case "js":   return "application/javascript; charset=utf-8"
        case "glb":  return "model/gltf-binary"
        case "png":  return "image/png"
        case "hdr":  return "application/octet-stream"
        case "json": return "application/json"
        case "css":  return "text/css; charset=utf-8"
        case "ttf":  return "font/ttf"
        default:     return "application/octet-stream"
        }
    }
}
