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
        let name = ns.deletingPathExtension
        let ext = ns.pathExtension.lowercased()
        let bundle = Bundle.main

        // GLB 已随 App 内置在 Resources/3DModel/Gallery
        if dir.hasPrefix("3D") || ext == "glb" {
            for sub in ["3DModel/Gallery", "Gallery", nil] {
                if let u = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) { return u }
            }
        }
        // 车皮贴图直接复用 App 已有的 Resources/Wraps（同名 20 张，避免重复入包）
        if dir.hasSuffix("textures/wraps") || dir == "Wraps" {
            for sub in ["Wraps", nil] {
                if let u = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) { return u }
            }
        }
        // 其余资源在 Resources/Cloud3D（XcodeGen 可能保留目录，也可能拍平到 Bundle 根）
        for candidate in ["Cloud3D/\(clean)", clean] {
            if let root = bundle.resourceURL,
               FileManager.default.fileExists(atPath: root.appendingPathComponent(candidate).path) {
                return root.appendingPathComponent(candidate)
            }
        }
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
        default:     return "application/octet-stream"
        }
    }
}
