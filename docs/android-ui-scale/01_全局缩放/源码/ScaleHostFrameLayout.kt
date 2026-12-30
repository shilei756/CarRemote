package com.changan.kongche.ui.scale

import android.content.Context
import android.util.AttributeSet
import android.view.WindowInsets
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 全局缩放宿主容器（等价于 iOS 的 window.bounds / window.transform 组合）。
 *
 * 接入方式：把它作为每个 Activity 的根内容容器（android.R.id.content 的唯一子节点），
 * 原有布局直接放进这个 FrameLayout 里。也可在 BaseActivity.setContentView 后自动包一层，
 * 见「接入片段/MainActivity_接入.kt」。
 *
 * 为什么不能只改 scaleX/scaleY 而不改测量尺寸：
 *   只缩放不改 onMeasure，view 仍按原始物理尺寸排版，缩小后四周留黑边、一屏显示的内容没变多；
 *   必须先把逻辑测量尺寸放大到 物理尺寸 / scale，再等比缩回，才是 iOS 的「界面大小」效果。
 */
class ScaleHostFrameLayout @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0
) : FrameLayout(context, attrs, defStyleAttr) {

    /** 是否把系统安全区（状态栏 / 导航栏 / 刘海）按 1/scale 补偿。
     *  缩放后若顶部内容被状态栏压住，保持 true；需 androidx.core:core-ktx ≥ 1.7。 */
    var compensateInsets: Boolean = true

    private var scale: Float = UiScaleController.current()
    private var listener: ((Float) -> Unit)? = null

    /** 当前逻辑视口尺寸（单位 dp），供车模区按屏高比例取景；全局缩小时会同步变大。 */
    val logicalWidthDp: Float get() = width / resources.displayMetrics.density
    val logicalHeightDp: Float get() = height / resources.displayMetrics.density

    init {
        // 关键：pivot 固定在左上角，视觉包围盒 = (physical/scale) * scale = physical，不偏移
        pivotX = 0f
        pivotY = 0f
        scaleX = scale
        scaleY = scale
        // 缩放后的子 View 仍可正常点击；clipChildren 关闭避免阴影/卡片描边被裁
        clipChildren = false
        clipToPadding = false
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        scale = UiScaleController.current()
        applyScale(scale)
        listener = { s ->
            if (abs(s - scale) > 0.0001f) {
                scale = s
                applyScale(s)
                requestLayout()
                invalidate()
                // 让子 View 重新收到放大的安全区
                ViewCompat.requestApplyInsets(this)
            }
        }.also { UiScaleController.addListener(it) }
    }

    override fun onDetachedFromWindow() {
        listener?.let { UiScaleController.removeListener(it) }
        listener = null
        super.onDetachedFromWindow()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val physicalW = MeasureSpec.getSize(widthMeasureSpec)
        val physicalH = MeasureSpec.getSize(heightMeasureSpec)
        val logicalW = (physicalW / scale).roundToInt().coerceAtLeast(1)
        val logicalH = (physicalH / scale).roundToInt().coerceAtLeast(1)
        applyScale(scale)
        super.onMeasure(
            MeasureSpec.makeMeasureSpec(logicalW, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(logicalH, MeasureSpec.EXACTLY)
        )
    }

    /**
     * 安全区补偿：物理状态栏高度不会随 transform 变大，若子元素直接套用物理 inset，
     * 缩放后视觉 inset = inset * scale，会被状态栏压住。这里把 inset 除以 scale，
     * 保证缩放后视觉上仍与系统栏严丝合缝（与 iOS safeAreaInsets 的行为一致）。
     */
    override fun dispatchApplyWindowInsets(insets: WindowInsets): WindowInsets {
        if (!compensateInsets || abs(scale - 1f) < 0.0001f) {
            return super.dispatchApplyWindowInsets(insets)
        }
        return try {
            val compat = WindowInsetsCompat.toWindowInsetsCompat(insets, this)
            val inv = 1f / scale
            fun scaleInsets(i: androidx.core.graphics.Insets) = androidx.core.graphics.Insets.of(
                (i.left * inv).roundToInt(),
                (i.top * inv).roundToInt(),
                (i.right * inv).roundToInt(),
                (i.bottom * inv).roundToInt()
            )
            val builder = WindowInsetsCompat.Builder(compat)
            val mask = WindowInsetsCompat.Type.systemBars() or
                WindowInsetsCompat.Type.displayCutout() or
                WindowInsetsCompat.Type.ime()
            builder.setInsets(mask, scaleInsets(compat.getInsets(mask)))
            builder.setSystemWindowInsets(
                scaleInsets(compat.systemWindowInsets)
            )
            val scaled = builder.build()
            ViewCompat.dispatchApplyWindowInsets(this, scaled)
            WindowInsetsCompat.CONSUMED.toWindowInsets() ?: insets
        } catch (t: Throwable) {
            // 老版本 core 不支持 Builder 时安全回退到物理 inset
            super.dispatchApplyWindowInsets(insets)
        }
    }

    private fun applyScale(s: Float) {
        if (abs(scaleX - s) > 0.0001f) scaleX = s
        if (abs(scaleY - s) > 0.0001f) scaleY = s
        pivotX = 0f
        pivotY = 0f
    }
}
