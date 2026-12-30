package com.changan.kongche.ui.scale

import android.content.Context
import android.content.SharedPreferences
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.math.roundToInt

/**
 * 全局界面缩放控制器（对齐 iOS CarRemote 1.30.0「我的 → 界面大小」）。
 *
 * 原理与 iOS applyUIScale 完全同构：
 *   iOS：window.bounds = screen / scale; window.transform = scale; center = screenCenter
 *   Android：ScaleHostFrameLayout.onMeasure 把逻辑尺寸设为 物理尺寸 / scale，
 *            再对自身设置 scaleX = scaleY = scale、pivot = (0, 0)
 *   => 子元素按更大的逻辑空间排版（一页显示更多内容），视觉包围盒仍恰好等于屏幕，
 *      不偏移、不裁切，底部 TabBar 始终可见可点。
 *
 * 五档与 iOS 严格一致：100% / 95% / 90% / 85% / 80%，默认 100%，夹取范围 0.5~1.5。
 * 修改后立即生效并持久化，重启 App 自动恢复。
 */
object UiScaleController {

    private const val PREF_NAME = "ui_scale_prefs"
    private const val KEY_SCALE = "ui_scale"
    const val MIN_SCALE = 0.5f
    const val MAX_SCALE = 1.5f
    const val DEFAULT_SCALE = 1.0f

    /** 与 iOS UIScalePage.options 一一对应 */
    val OPTIONS: List<Float> = listOf(1.0f, 0.95f, 0.90f, 0.85f, 0.80f)

    private var prefs: SharedPreferences? = null
    private var cachedScale = DEFAULT_SCALE
    private val listeners = CopyOnWriteArrayList<(Float) -> Unit>()

    /** 在 Application.onCreate 调用一次；Activity 内也可重复调用（幂等）。 */
    @JvmStatic
    fun init(context: Context) {
        if (prefs != null) return
        prefs = try {
            context.applicationContext.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
        } catch (t: Throwable) {
            null
        }
        cachedScale = clamp(readPersisted())
    }

    /** 当前缩放倍率；未 init 时安全返回 1.0f。 */
    @JvmStatic
    fun current(): Float = cachedScale

    /** 当前百分比文案，如 "80%"。 */
    @JvmStatic
    fun percentLabel(): String = "${(cachedScale * 100f).roundToInt()}%"

    /**
     * 切换档位：持久化 + 通知所有已挂载的 ScaleHostFrameLayout 重新 measure。
     * 不会重建 Activity，3D 车模 WebView / GL 纹理不重载。
     */
    @JvmStatic
    fun setScale(scale: Float) {
        val next = clamp(scale)
        if (kotlin.math.abs(next - cachedScale) < 0.0001f) return
        cachedScale = next
        try {
            prefs?.edit()?.putFloat(KEY_SCALE, next)?.apply()
        } catch (t: Throwable) {
            // 存储失败不影响本次会话生效
        }
        listeners.forEach { runCatching { it(next) } }
    }

    /** 一键恢复默认 100%（对应 iOS「恢复默认大小（100%）」）。 */
    @JvmStatic
    fun reset() = setScale(DEFAULT_SCALE)

    /** 订阅缩放变化，返回取消订阅闭包；用于车模舞台随逻辑屏高重新取景。 */
    @JvmStatic
    fun observe(listener: (Float) -> Unit): () -> Unit {
        addListener(listener)
        return { removeListener(listener) }
    }

    internal fun addListener(listener: (Float) -> Unit) {
        if (listeners.contains(listener)) return
        listeners.add(listener)
    }

    internal fun removeListener(listener: (Float) -> Unit) {
        listeners.remove(listener)
    }

    fun clamp(value: Float): Float = value.coerceIn(MIN_SCALE, MAX_SCALE)

    private fun readPersisted(): Float = try {
        val f = prefs?.getFloat(KEY_SCALE, DEFAULT_SCALE) ?: DEFAULT_SCALE
        if (f.isNaN() || f <= 0f) DEFAULT_SCALE else f
    } catch (t: Throwable) {
        DEFAULT_SCALE
    }
}
