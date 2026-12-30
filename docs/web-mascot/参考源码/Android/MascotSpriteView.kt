package com.changan.kongche.ui.home

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.BitmapDrawable
import android.os.SystemClock
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View
import android.view.animation.LinearInterpolator
import androidx.core.content.ContextCompat
import com.changan.kongche.R
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

/**
 * 车旁空位的小羊精灵：人形小羊 + 扇动的小翅膀，左右缓慢飘行 + 上下浮动 + 轻微摇摆；
 * 每次打开 App 随机落在左侧或右侧安全区，气泡显示一条不重复的小提示，点击可换一句。
 * 不拦截车模手势：仅点击落在小羊本身时才消费事件。
 */
class MascotSpriteView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null
) : View(context, attrs) {

    private val dp = resources.displayMetrics.density
    private fun d(v: Float) = v * dp

    private val lamb: android.graphics.Bitmap? = try {
        val dr = ContextCompat.getDrawable(context, R.drawable.mascot_lamb)
        (dr as? BitmapDrawable)?.bitmap
    } catch (_: Throwable) {
        null
    }

    private val lambW: Float = d(56f)
    private val lambH: Float = lamb?.let { lambW * it.height / it.width } ?: d(65f)

    private val spritePaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val wingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { isAntiAlias = true }
    private val wingLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = d(1.1f)
        color = 0xFF9ED8DE.toInt()
        strokeCap = Paint.Cap.ROUND
    }
    private val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val bubblePaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val bubbleStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = d(1f)
    }
    private val textPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = d(11.5f)
    }

    private val matrix = Matrix()
    private val wingPath = Path()

    /** 左侧 / 右侧安全区（避开车模本体、右上按钮与车况卡） */
    private enum class Side { LEFT, RIGHT }

    private var side = Side.LEFT
    private var anchorX = 0f
    private var anchorY = 0f
    private var driftX = d(10f)
    private var bobY = d(4f)
    private var phase = 0f
    private var pendingRandomize = true
    private var started = false
    private var startMs = SystemClock.uptimeMillis()

    private var tipText: String = ""
    private var tipLayout: StaticLayout? = null
    private var bubbleW = 0f
    private var bubbleH = 0f
    private var bubbleShownAt = 0L
    private var bubbleAlpha = 0f
    private val bubbleDurationMs = 9_000L
    private val bubbleFadeMs = 700L

    /** 当前小羊中心（用于点击判定） */
    private var curX = 0f
    private var curY = 0f

    var onMascotTap: (() -> Unit)? = null

    init {
        isClickable = true
        isFocusable = false
        // 天空层与车模手势穿透：仅在 onTouchEvent 命中精灵时消费
        setOnTouchListener { _, _ -> false }
        textPaint.color = ContextCompat.getColor(context, R.color.ui_txt)
        bubblePaint.color = ContextCompat.getColor(context, R.color.ui_card)
        bubbleStrokePaint.color = ContextCompat.getColor(context, R.color.ui_border)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        start()
    }

    override fun onDetachedFromWindow() {
        stop()
        super.onDetachedFromWindow()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        if (w > 0 && h > 0 && pendingRandomize) {
            pendingRandomize = false
            randomizePosition()
        }
    }

    /** 每次打开软件随机分配一个车旁位置（左区或右区）与飘动相位 */
    fun randomizePosition() {
        if (width <= 1 || height <= 1) {
            pendingRandomize = true
            return
        }
        pendingRandomize = false
        val r = Random(System.nanoTime() + SystemClock.uptimeMillis())
        side = if (r.nextBoolean()) Side.LEFT else Side.RIGHT
        val half = lambW / 2f + d(4f)
        val leftMin = half + d(4f)
        val leftMax = (width * 0.28f).coerceAtLeast(leftMin + 1f)
        val rightMin = (width * 0.72f).coerceAtMost(width - half - d(4f) - 1f)
        val rightMax = (width - half - d(4f)).coerceAtLeast(rightMin + 1f)

        when (side) {
            Side.LEFT -> {
                anchorX = leftMin + r.nextFloat() * (leftMax - leftMin)
                anchorY = height * (0.10f + r.nextFloat() * 0.30f)
                driftX = d(8f + r.nextFloat() * 7f)
            }
            Side.RIGHT -> {
                anchorX = rightMin + r.nextFloat() * (rightMax - rightMin)
                // 右上方有车模开关按钮，起点下移避开
                anchorY = height * (0.36f + r.nextFloat() * 0.24f)
                driftX = d(6f + r.nextFloat() * 6f)
            }
        }
        bobY = d(3f + r.nextFloat() * 3f)
        phase = r.nextFloat() * 6.28f
        curX = anchorX
        curY = anchorY
        rebuildBubble()
        invalidate()
    }

    /** 设置气泡内容并重新显示（9 秒后自动淡出） */
    fun setTip(text: String) {
        tipText = text
        rebuildBubble()
        bubbleShownAt = SystemClock.uptimeMillis()
        bubbleAlpha = 1f
        invalidate()
    }

    fun refreshThemeColors() {
        textPaint.color = ContextCompat.getColor(context, R.color.ui_txt)
        bubblePaint.color = ContextCompat.getColor(context, R.color.ui_card)
        bubbleStrokePaint.color = ContextCompat.getColor(context, R.color.ui_border)
        rebuildBubble()
        invalidate()
    }

    private fun rebuildBubble() {
        if (tipText.isBlank() || width <= 1) {
            tipLayout = null
            return
        }
        val maxBubbleW = minOf(d(172f), width.toFloat() - d(16f))
        val maxTextW = (maxBubbleW - d(20f)).coerceAtLeast(d(60f))
        val layout = StaticLayout.Builder.obtain(
            tipText, 0, tipText.length, textPaint, maxTextW.toInt()
        ).setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setLineSpacing(0f, 1.18f)
            .setIncludePad(false)
            .build()
        tipLayout = layout
        var lineMax = 0f
        for (i in 0 until layout.lineCount) {
            lineMax = maxOf(lineMax, layout.getLineWidth(i))
        }
        bubbleW = minOf(maxBubbleW, lineMax + d(20f))
        bubbleH = layout.height + d(14f)
    }

    private val inUnitTest: Boolean = runCatching {
        Class.forName("org.robolectric.Robolectric")
        true
    }.getOrDefault(false)

    private fun start() {
        if (started || inUnitTest) return
        started = true
        startMs = SystemClock.uptimeMillis()
        if (bubbleShownAt == 0L && tipText.isNotBlank()) {
            bubbleShownAt = startMs
            bubbleAlpha = 1f
        }
        val anim = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 10_000L
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener { invalidate() }
        }
        anim.start()
        tickAnimator = anim
    }

    private fun stop() {
        started = false
        tickAnimator?.cancel()
        tickAnimator = null
    }

    private var tickAnimator: ValueAnimator? = null

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        if (width <= 1 || height <= 1 || lamb == null) return

        val t = (SystemClock.uptimeMillis() - startMs) / 1000f
        curX = anchorX + sin(t * 0.46f + phase) * driftX
        curY = anchorY + sin(t * 1.15f + phase * 1.7f) * bobY
        val tilt = sin(t * 0.46f + phase) * 5.5f
        val breath = 1f + 0.022f * sin(t * 2.3f + phase)

        // 淡青柔光，让小羊在深浅壁纸上都柔和立体
        val haloR = lambW * 0.85f
        haloPaint.shader = LinearGradient(
            curX - haloR, curY - haloR, curX + haloR, curY + haloR,
            intArrayOf(0x1F8FD8E8, 0x0A8FD8E8, 0x008FD8E8),
            floatArrayOf(0f, 0.55f, 1f), Shader.TileMode.CLAMP
        )
        canvas.drawCircle(curX, curY, haloR, haloPaint)

        // 小翅膀：绕肩部扇动（左右对称）
        val flap = 12f + 22f * sin(t * 7.4f + phase)
        drawWing(canvas, curX - lambW * 0.20f, curY - lambH * 0.06f, -1f, flap)
        drawWing(canvas, curX + lambW * 0.20f, curY - lambH * 0.06f, 1f, flap)

        // 小羊主体：呼吸缩放 + 轻微摇摆
        matrix.reset()
        matrix.postScale(breath, breath)
        matrix.postRotate(tilt)
        matrix.postTranslate(curX - lambW * breath / 2f, curY - lambH * breath / 2f)
        canvas.drawBitmap(lamb, matrix, spritePaint)

        // 气泡：9 秒后淡出，点击可再唤出
        if (tipLayout != null && bubbleAlpha > 0.01f) {
            val age = SystemClock.uptimeMillis() - bubbleShownAt
            bubbleAlpha = when {
                age < bubbleDurationMs -> 1f
                age < bubbleDurationMs + bubbleFadeMs ->
                    1f - (age - bubbleDurationMs).toFloat() / bubbleFadeMs
                else -> 0f
            }
            if (bubbleAlpha > 0.01f) {
                drawBubble(canvas, (bubbleAlpha * 255).toInt().coerceIn(0, 255))
            }
        }
    }

    /** 代码绘制的一对可爱小翅膀（3 片圆润羽片 + 淡青描边） */
    private fun drawWing(
        canvas: Canvas,
        pivotX: Float,
        pivotY: Float,
        dir: Float,
        flapDeg: Float
    ) {
        canvas.save()
        canvas.translate(pivotX, pivotY)
        canvas.rotate(if (dir < 0) -flapDeg else flapDeg)
        val wingLen = d(24f)
        val wingH = d(16f)
        wingPath.reset()
        wingPath.moveTo(0f, 0f)
        wingPath.quadTo(dir * wingLen * 0.35f, -wingH * 0.95f, dir * wingLen, -wingH * 0.72f)
        wingPath.quadTo(dir * wingLen * 0.90f, -wingH * 0.12f, dir * wingLen * 0.62f, wingH * 0.28f)
        wingPath.quadTo(dir * wingLen * 0.38f, wingH * 0.55f, dir * wingLen * 0.14f, wingH * 0.30f)
        wingPath.quadTo(dir * wingLen * 0.04f, wingH * 0.14f, 0f, 0f)
        wingPath.close()

        wingPaint.shader = LinearGradient(
            0f, -wingH, dir * wingLen, wingH * 0.4f,
            intArrayOf(0xFFFFFFFF.toInt(), 0xFFE9F9FB.toInt(), 0xFFC8EDF2.toInt()),
            floatArrayOf(0f, 0.6f, 1f), Shader.TileMode.CLAMP
        )
        canvas.drawPath(wingPath, wingPaint)
        canvas.drawPath(wingPath, wingLinePaint)
        // 两道羽纹
        canvas.drawLine(
            dir * wingLen * 0.15f, -wingH * 0.12f,
            dir * wingLen * 0.72f, -wingH * 0.45f, wingLinePaint
        )
        canvas.drawLine(
            dir * wingLen * 0.20f, wingH * 0.10f,
            dir * wingLen * 0.60f, -wingH * 0.02f, wingLinePaint
        )
        canvas.restore()
    }

    private fun drawBubble(canvas: Canvas, alpha: Int) {
        val layout = tipLayout ?: return
        // 靠左时气泡在小羊右侧，靠右时在左侧，避免遮住车模与屏幕边缘
        val bx = if (side == Side.LEFT) {
            (curX + lambW * 0.42f + d(6f)).coerceAtMost(width - bubbleW - d(6f))
        } else {
            (curX - lambW * 0.42f - d(6f) - bubbleW).coerceAtLeast(d(6f))
        }
        val by = (curY - bubbleH - d(8f)).coerceIn(d(4f), height - bubbleH - d(4f))
        val r = RectF(bx, by, bx + bubbleW, by + bubbleH)
        val rad = d(10f)

        bubblePaint.alpha = alpha
        bubbleStrokePaint.alpha = alpha
        canvas.drawRoundRect(r, rad, rad, bubblePaint)
        canvas.drawRoundRect(r, rad, rad, bubbleStrokePaint)

        // 指向小羊的小尖角
        val tipX = if (side == Side.LEFT) bx else bx + bubbleW
        val tipDir = if (side == Side.LEFT) -1f else 1f
        wingPath.reset()
        wingPath.moveTo(tipX, by + bubbleH * 0.45f)
        wingPath.lineTo(tipX + tipDir * d(7f), by + bubbleH * 0.62f)
        wingPath.lineTo(tipX, by + bubbleH * 0.76f)
        wingPath.close()
        canvas.drawPath(wingPath, bubblePaint)

        textPaint.alpha = alpha
        canvas.save()
        canvas.translate(bx + (bubbleW - layout.width) / 2f, by + d(7f))
        layout.draw(canvas)
        canvas.restore()
        textPaint.alpha = 255
        bubblePaint.alpha = 255
        bubbleStrokePaint.alpha = 255
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val x = event.x
        val y = event.y
        val inside = x in (curX - lambW * 0.62f)..(curX + lambW * 0.62f) &&
            y in (curY - lambH * 0.58f)..(curY + lambH * 0.58f)
        if (!inside) return false // 穿透给下层车模手势
        when (event.actionMasked) {
            MotionEvent.ACTION_UP -> {
                onMascotTap?.invoke()
                performClick()
                return true
            }
            MotionEvent.ACTION_DOWN -> return true
        }
        return false
    }
}
