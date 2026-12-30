package com.changan.kongche.ui.scale

import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import kotlin.math.roundToInt

/**
 * 车模区比例对齐（修复「iOS 车模区留白大、安卓小」）。
 *
 * 实测基准：
 *   iOS  iPhone 15 Pro 393×852pt：carStage 366pt = 42.96% 屏高；fullBleed 358pt = 42.02%；
 *         WeatherSkyView 340pt = 39.9%（比车模舞台少 26pt）。
 *   安卓 v3.2.2 360×800dp：carGLView 150dp = 18.75%；cloudCarView 170dp = 21.25%
 *         （只有 iOS 的 44%~49%，所以看起来车模被挤得很小、上下留白严重不足）。
 *
 * 目标：安卓车模区高度 = 逻辑屏高 × 0.43，天空层 = 车模区 - 26dp，
 *       并按全局缩放后的逻辑屏高动态重算（缩到 80% 时一屏内容更多，但留白比例仍与 iOS 一致）。
 */
object CarStageMetrics {

    const val STAGE_RATIO = 0.43f      // iOS 366 / 852
    const val SKY_DELTA_DP = 26f       // iOS 366 - 340
    const val FALLBACK_RATIO = 0.55f   // 2D 兜底图相对车模区高度

    fun dp(context: android.content.Context, value: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, context.resources.displayMetrics).toInt()

    /**
     * 在 ScaleHostFrameLayout 完成布局后调用（host.doOnLayout { ... }），
     * 并注册 UiScaleController.observe，缩放档位变化时重新套用。
     *
     * @param sky          weatherSkyView（340dp → 动态）
     * @param frame        carModelFrame（左右 -16dp 全幅出血）
     * @param gl           carGLView
     * @param cloud        cloudCarView
     * @param fallback     carFallbackImg
     * @param mascot       mascotSprite（保持与 iOS 一致的 16dp 内缩）
     */
    fun apply(
        host: ScaleHostFrameLayout,
        sky: View,
        frame: ViewGroup,
        gl: View,
        cloud: View,
        fallback: View,
        mascot: View
    ) {
        val dm = host.resources.displayMetrics
        val logicalH = host.height / dm.density      // 缩放后的逻辑屏高（dp）
        val stageH = (logicalH * STAGE_RATIO).roundToInt()
        val skyH = ((stageH - SKY_DELTA_DP) * dm.density).roundToInt()
        val stagePx = (stageH * dm.density).roundToInt()
        val fallbackPx = (stageH * FALLBACK_RATIO * dm.density).roundToInt()

        sky.updateHeight(skyH)
        gl.updateHeight(stagePx)
        cloud.updateHeight(stagePx)
        fallback.updateHeight(fallbackPx)
        mascot.updateHeight(stagePx)

        // 全幅出血：抵消外层 LinearLayout 的 16dp 水平 padding，与 iOS fullBleedCarStage 对齐
        val bleed = -dp(host.context, 16f)
        (frame.layoutParams as? ViewGroup.MarginLayoutParams)?.apply {
            marginStart = bleed
            marginEnd = bleed
            topMargin = dp(host.context, 4f)   // iOS carStage .padding(.top, 4)
            frame.layoutParams = this
        }
        // 小羊内缩 16dp：iOS MascotSpriteView frame 宽度 = UIScreen.width - 32
        (mascot.layoutParams as? ViewGroup.MarginLayoutParams)?.apply {
            marginStart = dp(host.context, 16f)
            marginEnd = dp(host.context, 16f)
            mascot.layoutParams = this
        }
    }

    private fun View.updateHeight(px: Int) {
        val lp = layoutParams ?: return
        if (lp.height == px) return
        lp.height = px
        layoutParams = lp
    }
}
