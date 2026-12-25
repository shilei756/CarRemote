import UIKit

/// 1.26：3D 车模「高清快照」本地缓存。
///
/// 背景：1.25 起 three.js 引擎与 GLB 全部内置 App（carlocal:// 本地协议），
/// 冷启动不再走网络，但每次进控车页仍要解析 3.5MB GLB + 建材质 + 渲染首帧，
/// 仍会有 0.3~1s 的「车模加载中」。
///
/// 做法：车模渲染就绪后，把当前画面（透明 PNG，1.27.3 起不再铺白底）存到 App 缓存目录；
/// 下次进入控车页先用缓存图占位秒开，3D 就绪后无缝替换，与页面背景完全融合。
/// 缓存 key 含车型 + 车皮 + 轮毂 + 卡钳，换装即自动失效重画。
enum Car3DSnapshotCache {
    /// 缓存文件名（只允许安全字符）
    private static func fileName(for key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-."))
        let safe: [Character] = key.unicodeScalars.map { s in
            allowed.contains(s) ? Character(String(s)) : Character("_")
        }
        return String(safe) + ".png"
    }

    private static var directory: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Car3DSnapshots", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func url(for key: String) -> URL {
        directory.appendingPathComponent(fileName(for: key))
    }

    /// 读取缓存快照（没有则 nil）
    static func load(key: String) -> UIImage? {
        let u = url(for: key)
        guard let data = try? Data(contentsOf: u), !data.isEmpty else { return nil }
        return UIImage(data: data)
    }

    /// 写入缓存快照（透明 PNG）
    static func save(pngData: Data, key: String) {
        guard !pngData.isEmpty else { return }
        try? pngData.write(to: url(for: key), options: .atomic)
    }

    /// 清理全部缓存快照（切换车皮过多时调用，避免缓存膨胀）
    static func clearAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
