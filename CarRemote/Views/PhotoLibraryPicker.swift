import SwiftUI
import Photos
import UIKit

// MARK: - 自研相册选择器（彻底解决 PHPicker 在有限权限下半屏/点不动的问题）
//
// 背景：用户录屏里 PHPicker 显示为半屏浮层、照片能显示但「完全点不了 / 滑不动」，
// 且系统弹出「私密访问照片」横幅——这是 iOS 有限照片访问（.limited）状态。
// PHPicker 在有限权限 + 嵌套 modal 场景下手势会被外层劫持，行为不可控。
// 本实现完全自研：Photos 框架取图 + 原生 UICollectionView 网格，单层 fullScreenCover
// 呈现，手势、权限提示全部自己掌控，100% 可点可滑。
struct PhotoLibraryPicker: UIViewControllerRepresentable {
    var onPick: (UIImage) -> Void
    var onCancel: () -> Void
    var onDismiss: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let vc = PhotoLibraryViewController()
        vc.onPick = onPick
        vc.onCancel = onCancel
        vc.onDismiss = onDismiss
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        nav.navigationBar.barTintColor = vc.bg
        nav.navigationBar.isTranslucent = false
        nav.navigationBar.titleTextAttributes = [.foregroundColor: UIColor.white]
        return nav
    }
    func updateUIViewController(_ vc: UINavigationController, context: Context) {}
}

final class PhotoLibraryViewController: UIViewController,
                                         UICollectionViewDataSource,
                                         UICollectionViewDelegateFlowLayout,
                                         PHPhotoLibraryChangeObserver {
    var onPick: ((UIImage) -> Void)?
    var onCancel: (() -> Void)?
    var onDismiss: (() -> Void)?

    private var collectionView: UICollectionView!
    private var assets: [PHAsset] = []
    private let imageManager = PHImageManager.default()
    private let requestOptions: PHImageRequestOptions = {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isSynchronous = false
        return o
    }()
    private let cellID = "PhotoCell"
    private var authorization: PHAuthorizationStatus = .notDetermined
    private var limitedBanner: UIView?

    // 与 App 深色主题一致的底色
    let bg = UIColor(red: 0.055, green: 0.065, blue: 0.11, alpha: 1)
    private let card = UIColor(red: 0.09, green: 0.10, blue: 0.16, alpha: 1)
    private let accent = UIColor(red: 0.20, green: 0.55, blue: 0.98, alpha: 1)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg
        setupNavigation()
        setupCollection()
        PHPhotoLibrary.shared().register(self)
        checkAuthorization()
    }

    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }

    private func setupNavigation() {
        title = "选择壁纸"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "取消", style: .plain, target: self, action: #selector(cancelTapped))
        navigationItem.leftBarButtonItem?.tintColor = accent
    }

    private func setupCollection() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 2
        layout.minimumInteritemSpacing = 2
        layout.sectionInset = UIEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = bg
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(PhotoCell.self, forCellWithReuseIdentifier: cellID)
        collectionView.alwaysBounceVertical = true
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func cancelTapped() {
        onCancel?()
        onDismiss?()
    }

    // MARK: 权限
    private func checkAuthorization() {
        if #available(iOS 14, *) {
            authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        } else {
            authorization = PHPhotoLibrary.authorizationStatus()
        }
        switch authorization {
        case .notDetermined:
            requestAuth()
        case .denied, .restricted:
            showPermissionDenied()
            loadPhotos()   // 受限时通常为空，但保留刷新入口
        case .limited, .authorized:
            loadPhotos()
            if authorization == .limited { showLimitedBanner() }
        @unknown default:
            loadPhotos()
        }
    }

    private func requestAuth() {
        let completion: (PHAuthorizationStatus) -> Void = { [weak self] status in
            DispatchQueue.main.async { self?.checkAuthorization() }
        }
        if #available(iOS 14, *) {
            PHPhotoLibrary.requestAuthorization(for: .readWrite, handler: completion)
        } else {
            PHPhotoLibrary.requestAuthorization(completion)
        }
    }

    private func loadPhotos() {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: opts)
        var arr: [PHAsset] = []
        arr.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in arr.append(asset) }
        assets = arr
        collectionView.reloadData()
    }

    public func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in self?.loadPhotos() }
    }

    // MARK: 有限权限横幅：明确告诉用户可点「选择更多照片」
    private func showLimitedBanner() {
        limitedBanner?.removeFromSuperview()
        let banner = UIView()
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.backgroundColor = card
        banner.layer.cornerRadius = 10
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "当前为「有限照片访问」，仅显示部分照片"
        label.textColor = .lightGray
        label.font = .systemFont(ofSize: 12)
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle("选择更多照片", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.tintColor = accent
        btn.addTarget(self, action: #selector(openLimitedPicker), for: .touchUpInside)
        banner.addSubview(label); banner.addSubview(btn)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: banner.topAnchor, constant: 8),
            label.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -12),
            btn.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 4),
            btn.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 12),
            btn.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -8),
        ])
        view.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            banner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            banner.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
        ])
        limitedBanner = banner
        // 给横幅让出空间
        collectionView.contentInset.top = 66
        collectionView.scrollIndicatorInsets.top = 66
    }

    @objc private func openLimitedPicker() {
        // 有限照片访问下，直接跳系统设置里的照片权限页选「所有照片」，
        // 比 presentLimitedLibraryPicker 在新旧 SDK 上更稳定（后者在部分 SDK 签名不同）。
        openSettings()
    }

    private func showPermissionDenied() {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = bg
        let iv = UIImageView(image: UIImage(systemName: "photo.on.rectangle.angled"))
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.tintColor = .lightGray
        iv.contentMode = .scaleAspectFit
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "需要照片访问权限才能选择壁纸\n请在「设置 → 隐私 → 照片」中开启"
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .lightGray
        label.font = .systemFont(ofSize: 14)
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle("前往设置", for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        btn.tintColor = accent
        btn.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        v.addSubview(iv); v.addSubview(label); v.addSubview(btn)
        NSLayoutConstraint.activate([
            iv.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: v.centerYAnchor, constant: -70),
            iv.widthAnchor.constraint(equalToConstant: 56),
            iv.heightAnchor.constraint(equalToConstant: 56),
            label.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 18),
            label.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -32),
            btn.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 20),
            btn.centerXAnchor.constraint(equalTo: v.centerXAnchor),
        ])
        view.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: view.topAnchor),
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: UICollectionView
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        assets.count
    }

    func collectionView(_ cv: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: cellID, for: indexPath) as! PhotoCell
        let asset = assets[indexPath.item]
        cell.tag = indexPath.item
        let thumbSize = CGSize(width: 240, height: 240)
        imageManager.requestImage(for: asset, targetSize: thumbSize, contentMode: .aspectFill,
                                  options: requestOptions) { image, _ in
            DispatchQueue.main.async {
                if cell.tag == indexPath.item { cell.imageView.image = image }
            }
        }
        return cell
    }

    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let cols: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 5 : 3
        let spacing: CGFloat = 2
        let w = (cv.bounds.width - spacing * (cols + 1)) / cols
        return CGSize(width: w, height: w)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let asset = assets[indexPath.item]
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .exact
        // 原图尺寸（控制在合理范围，后续 downscaleToJPEG 还会再压）
        let target = CGSize(width: 1920, height: 1920)
        imageManager.requestImage(for: asset, targetSize: target, contentMode: .aspectFit,
                                  options: options) { [weak self] image, info in
            guard let self = self, let image = image else { return }
            DispatchQueue.main.async {
                self.onPick?(image)
                self.onDismiss?()
            }
        }
    }
}

final class PhotoCell: UICollectionViewCell {
    let imageView = UIImageView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        contentView.backgroundColor = UIColor(red: 0.09, green: 0.10, blue: 0.16, alpha: 1)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.image = nil
        tag = -1
    }
}
