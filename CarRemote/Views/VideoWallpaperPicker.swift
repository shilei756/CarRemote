import SwiftUI
import UIKit
import PhotosUI
import CarCore

/// 1.30.0 视频壁纸选择器：PHPicker 仅视频，单个；不申请相册读权限，
/// 通过 itemProvider.loadFileRepresentation 流式复制到 App 沙盒，上限 80MB。
struct VideoWallpaperPicker: UIViewControllerRepresentable {
    var onPicked: (URL?) -> Void
    var onDismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked, onDismiss: onDismiss) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .videos
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onPicked: (URL?) -> Void
        private let onDismiss: () -> Void

        init(onPicked: @escaping (URL?) -> Void, onDismiss: @escaping () -> Void) {
            self.onPicked = onPicked
            self.onDismiss = onDismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let result = results.first else {
                onDismiss()
                return
            }
            let provider = result.itemProvider
            provider.loadFileRepresentation(forTypeIdentifier: "public.movie") { [weak self] url, _ in
                guard let self, let url else {
                    DispatchQueue.main.async { self?.onPicked(nil); self?.onDismiss() }
                    return
                }
                // loadFileRepresentation 的临时 URL 在回调结束后会被清理，
                // 必须在回调内完成复制，不可把 URL 传出去再用。
                let ok = SharedStore.saveVideoWallpaper(from: url)
                DispatchQueue.main.async {
                    self.onPicked(ok ? SharedStore.videoWallpaperURL : nil)
                    self.onDismiss()
                }
            }
        }
    }
}
