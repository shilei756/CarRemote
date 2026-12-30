package com.changan.kongche.ui.scale

import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import kotlin.math.roundToInt

/**
 * 安卓控车页「照 iOS 留白对齐」——以 iOS CarRemote 1.30.0 为唯一基准，
 * 只把安卓往 iOS 的舒展留白方向改，不做任何紧凑化/缩小化改动。
 *
 * iOS 实测基准（iPhone 15 Pro 393×852pt）：
 *   - 外层 VStack(spacing: 12)，左右 padding 16pt
 *   - 车模舞台 366pt = 42.96% 屏高；全幅出血 = 屏宽
 *   - 车模本体视觉高度约 200pt ≈ 舞台 × 0.55，上下留白各约 22.5%
 *     （相机补偿基准 stageBaseHeight = 358，见 DashboardView.swift:426-438）
 *   - 天气天空层 340pt（比车模舞台少 26pt）
 *   - 状态胶囊距车模区 +10pt；卡片间距 12pt；快捷卡 paddingVertical 14pt；更多控车卡 padding 16pt
 *
 * 安卓 v3.2.2 现状（360×800dp）：
 *   - carGLView 150dp (18.75%) / cloudCarView 170dp (21.25%) —— 车模被挤在顶部小框，
 *     车模几乎贴满框体，四周留白远小于 iOS。
 *
 * 目标：安卓 100% 默认即达到 iOS 留白比例；若叠加「界面大小」全局缩放，
 *       所有尺寸按缩放后的逻辑屏高重算，视觉留白比例始终与 iOS 一致。
 */
object IosWhitespaceMetrics {

    /** iOS 366 / 852 = 0.4296 */
    const val STAGE_RATIO = 0.43f

    /** iOS WeatherSkyView 340pt —— 安卓原本就是 340dp，保持不变，绝不缩小 */
    const val SKY_HEIGHT_DP = 340f

    /** iOS 车模本体占舞台约 55%，余下 45% 为上下留白 */
    const val CAR_VISUAL_RATIO = 0.55f

    /** iOS 相机补偿基准：DashboardView.swift stageBaseHeight = 358 */
    const val IOS_CAMERA_BASE_H = 358f

    /** iOS carModelContent 宽度 = UIScreen.width - 24 */
    const val CAR_WIDTH_INSET_DP = 12f

    /** iOS VStack(spacing: 12) */
    const val CARD_GAP_DP = 12f

    /** iOS 外层 .padding(.horizontal, 16) */
    const val HORIZONTAL_PADDING_DP = 16f

    fun dp(context: android.content.Context, value: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, context.resources.displayMetrics).toInt()

    /**
     * 在承载控车页的容器完成布局后调用（host.doOnLayout { ... }），
     * 并注册 UiScaleController.observe { ... }，缩放档位变化时重新套用。
     *
     * @param host         ScaleHostFrameLayout（未接入全局缩放时传 homeScroll 的父容器即可）
     * @param sky          weatherSkyView（保持 340dp，仅随全局缩放按逻辑高度补偿）
     * @param frame        carModelFrame（左右 -16dp 全幅出血，顶部留白保持 8dp）
     * @param gl           carGLView
     * @param cloud        cloudCarView
     * @param fallback     carFallbackImg
     * @param mascot       mascotSprite
     */
    fun apply(
        host: View,
        sky: View,
        frame: ViewGroup,
        gl: View,
        cloud: View,
        fallback: View,
        mascot: View
    ) {
        val dm = host.resources.displayMetrics
        val logicalH = host.height / dm.density      // 缩放后的逻辑屏高（dp）
        val logicalW = host.width / dm.density       // 缩放后的逻辑屏宽（dp）

        val stageH = (logicalH * STAGE_RATIO).roundToInt()
        val skyH = SKY_HEIGHT_DP.roundToInt()
        val stagePx = (stageH * dm.density).roundToInt()
        val fallbackPx = (stageH * CAR_VISUAL_RATIO * dm.density).roundToInt()

        // 天空层保持 340dp 不缩，仅在全局缩放时按 1/scale 补偿，视觉占比恒定
        sky.updateHeight((skyH * dm.density).roundToInt())
        // 车模舞台加大到 43% 屏高；注意这里加大的是「容器/留白」，
        // 车模本体不随之放大（见 carViewportParams），因此四周留白明显变大。
        gl.updateHeight(stagePx)
        cloud.updateHeight(stagePx)
        fallback.updateHeight(fallbackPx)
        mascot.updateHeight(stagePx)

        // 全幅出血：抵消外层 LinearLayout 的 16dp 水平 padding，与 iOS fullBleedCarStage 对齐
        val bleed = -dp(host.context, HORIZONTAL_PADDING_DP)
        (frame.layoutParams as? ViewGroup.MarginLayoutParams)?.apply {
            marginStart = bleed
            marginEnd = bleed
            topMargin = dp(host.context, 8f)   // 顶部留白保持安卓原值，不压缩
            frame.layoutParams = this
        }
        // 小羊内缩 16dp，与 iOS MascotSpriteView width = UIScreen.width - 32 一致
        (mascot.layoutParams as? ViewGroup.MarginLayoutParams)?.apply {
            marginStart = dp(host.context, HORIZONTAL_PADDING_DP)
            marginEnd = dp(host.context, HORIZONTAL_PADDING_DP)
            mascot.layoutParams = this
        }
    }

    /**
     * 车模本体取景参数（关键：防止舞台变大后车模被等比放大、留白没变大）。
     *
     * iOS 的做法是 WebView 高度直接等于 366pt 舞台高度，但 three.js 相机按
     * `baseH = 358` 补偿：视角距离 ∝ 视口高度 / 358，且车模 bbox 取景固定，
     * 所以舞台从 150dp 提到 344dp 后，车模视觉大小不变，多出来的高度全部变成留白。
     *
     * 返回可直接拼到云端 three.js URL 的参数串，例如 "&baseH=358&fit=0.55"。
     * 若安卓 CloudCarView 是原生 OpenGL 渲染，则用 [carHeightPx] 设置相机
     * distance/fov，使车模投影高度 ≈ 舞台高 × 0.55。
     */
    fun carViewportParams(host: View): String {
        val logicalH = host.height / host.resources.displayMetrics.density
        val stageH = (logicalH * STAGE_RATIO).roundToInt()
        val carH = (stageH * CAR_VISUAL_RATIO).roundToInt()
        return "&baseH=${IOS_CAMERA_BASE_H.roundToInt()}&fit=$CAR_VISUAL_RATIO&carH=$carH"
    }

    /** 卡片竖向留白（与 iOS VStack(spacing: 12) 一致） */
    fun cardGapPx(context: android.content.Context): Int = dp(context, CARD_GAP_DP)

    private fun View.updateHeight(px: Int) {
        val lp = layoutParams ?: return
        if (lp.height == px) return
        lp.height = px
        layoutParams = lp
    }
}
