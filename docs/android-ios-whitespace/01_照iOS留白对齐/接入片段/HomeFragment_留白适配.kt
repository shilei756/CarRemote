package com.changan.kongche.ui.home

import android.view.View
import androidx.core.view.doOnLayout
import com.changan.kongche.R
import com.changan.kongche.ui.scale.IosWhitespaceMetrics
import com.changan.kongche.ui.scale.UiScaleController

/**
 * HomeFragment.onViewCreated 末尾接线：照 iOS 留白对齐。
 *
 * 注意：本文件只负责「留白对齐」；「界面大小」全局缩放是可选附加功能，
 * 若未接入 UiScaleController，把最后一个 observe 回调去掉即可，
 * 默认 100% 依然完整生效。
 */
fun HomeFragment.applyIosWhitespace() {
    val root = requireView()
    val sky = root.findViewById<View>(R.id.weatherSkyView)
    val frame = root.findViewById<View>(R.id.carModelFrame) as android.view.ViewGroup
    val gl = root.findViewById<View>(R.id.carGLView)
    val cloud = root.findViewById<View>(R.id.cloudCarView)
    val fallback = root.findViewById<View>(R.id.carFallbackImg)
    val mascot = root.findViewById<View>(R.id.mascotSprite)

    fun applyAll() {
        val host: View = root.findViewById<View>(R.id.homeScroll)?.let { it.parent as? View } ?: root
        IosWhitespaceMetrics.apply(host, sky, frame, gl, cloud, fallback, mascot)
        // 关键：车模本体不随舞台等比放大，多出来的高度全部变成上下留白。
        // 若你的 CloudCarView 在内部拼 three.js URL，把 viewport 追加到 URL 末尾；
        // 若是原生 OpenGL 渲染，用 carViewportParams 中的 carH/fit 设置相机距离，
        // 使车模投影高度 ≈ 舞台高 × 0.55（上下各留 ≈ 22.5% 空白）。
        val viewport = IosWhitespaceMetrics.carViewportParams(host)
        (cloud as? CloudCarView)?.setExtraQueryParams(viewport)
    }

    root.doOnLayout { applyAll() }
    // 若接入了可选的「界面大小」全局缩放，缩放档位变化时按逻辑屏高重算留白
    UiScaleController.observe(viewLifecycleOwner) { applyAll() }
}
