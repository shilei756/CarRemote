package com.carremote.weather

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import java.util.Calendar
import kotlin.math.cos
import kotlin.math.sin

/**
 * 1.29.0 天气夜间模式（由 iOS WeatherSkyView.swift 移植）
 * 18:00–06:00 自动切夜间：深蓝夜空渐变 + 28 颗星 + 月亮；白天完全不叠。
 * 性能要求：全部一次性烘焙成 Bitmap，用 GPU 属性动画（alpha / translationX / rotation），
 * 禁止每帧 Canvas 重绘。
 */

object NightSkyRules {

    fun isNight(now: Calendar = Calendar.getInstance()): Boolean {
        val hour = now.get(Calendar.HOUR_OF_DAY)
        return hour >= 18 || hour < 6
    }

    /** 夜空底：与 iOS nightSkyImage 同参数，w × h（天空层高 340dp） */
    fun bakeNightSky(w: Int, h: Int): Bitmap {
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.shader = LinearGradient(
            0f, 0f, 0f, h.toFloat(),
            intArrayOf(
                Color.argb(158, 10, 18, 41),   // 0.04,0.07,0.16,0.62
                Color.argb(97, 18, 28, 61),    // 0.07,0.11,0.24,0.38
                Color.argb(0, 26, 38, 74)      // 0.10,0.15,0.29,0.0
            ),
            floatArrayOf(0f, 0.55f, 1f),
            Shader.TileMode.CLAMP
        )
        Canvas(bmp).drawRect(0f, 0f, w.toFloat(), h.toFloat(), paint)
        return bmp
    }

    /** 确定性伪随机，与 iOS rnd(_ seed:) 完全一致 */
    fun rnd(seed: Int): Double {
        val x = sin(seed * 12.9898 + 78.233) * 43758.5453
        return x - kotlin.math.floor(x)
    }

    /** 28 颗星一次性烘焙成整张位图；呼吸动画 alpha 0.65↔1.0 / 3.2s */
    fun bakeStars(w: Int, h: Int): Bitmap {
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for (i in 0 until 28) {
            val x = (rnd(i + 101) * w).toFloat()
            val y = (rnd(i + 201) * (h * 0.85) + 8).toFloat()
            val r = (0.9 + rnd(i + 301) * 1.3).toFloat()
            val a = (0.35 + rnd(i + 401) * 0.6).toFloat()
            p.color = Color.argb((a * 255).toInt(), 255, 255, 245)
            c.drawCircle(x, y, r, p)
        }
        return bmp
    }

    /** 月亮：220×220 位图，中心 (110,110)；摆放中心距右 52dp、距顶 62dp，240s 自转 */
    fun bakeMoon(density: Float): Bitmap {
        val side = (220 * density).toInt()
        val bmp = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val s = density
        val cx = 110f * s
        val cy = 110f * s

        val glow = Paint(Paint.ANTI_ALIAS_FLAG)
        glow.shader = RadialGradient(
            cx, cy, 84f * s, cx, cy, 84f * s,
            intArrayOf(Color.argb(77, 199, 219, 255), Color.argb(0, 199, 219, 255)),
            floatArrayOf(0f, 1f), Shader.TileMode.CLAMP
        )
        c.drawCircle(cx, cy, 84f * s, glow)

        val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(250, 250, 235) }
        c.drawCircle(cx, cy, 26f * s, disc)

        val crater = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(158, 173, 199) }
        val craters = listOf(
            Triple(-8f, -6f, 6f), Triple(9f, -3f, 5f),
            Triple(2f, 9f, 7f), Triple(-5f, 8f, 3.5f)
        )
        craters.forEach { (dx, dy, r) ->
            c.drawCircle(cx + dx * s, cy + dy * s, r * s, crater)
        }
        return bmp
    }

    /** 天气分支：夜间不画太阳；cloudy 夜间用暗云；其余天气不变 */
    fun shouldDrawSun(weather: String, night: Boolean): Boolean =
        !night && (weather == "clear" || weather == "cloudy")

    fun isCloudDark(weather: String, night: Boolean): Boolean =
        weather == "overcast" || weather == "rain" || weather == "snow" ||
            (weather == "cloudy" && night)
}
