package com.changan.kongche.ui.home

import android.content.Context
import com.changan.kongche.data.CarModels
import com.changan.kongche.data.SessionStore
import com.changan.kongche.data.VehicleStatus
import com.changan.kongche.data.WeatherService
import java.text.DecimalFormat
import java.util.Calendar
import kotlin.random.Random

/**
 * 小羊精灵气泡提示：只使用真实车况 / 天气数据，每次打开随机抽一条，
 * 并避开最近显示过的 3 条，保证「每次打开都不一样」。
 */
object MascotTipProvider {

    private const val PREFS = "mascot_tips"
    private const val KEY_RECENT = "recent_keys"
    private const val KEEP_RECENT = 3

    private data class Tip(val key: String, val text: String)

    /** 每次打开 App 或点击小羊时调用一次，自动避开最近显示过的提示 */
    fun nextTip(
        context: Context,
        status: VehicleStatus?,
        weather: WeatherService.Kind,
            ): String {
        val store = SessionStore.get(context)
        val tips = buildTips(context, store, status, weather)
        if (tips.isEmpty()) return "咩～今天也要平安出行哦"

        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val recent = prefs.getString(KEY_RECENT, "").orEmpty()
            .split('|').filter { it.isNotBlank() }.takeLast(KEEP_RECENT)
        val lastKey = recent.lastOrNull()

        val pool = tips.filter { it.key !in recent }
        val candidates = when {
            pool.isNotEmpty() -> pool
            tips.size > 1 && lastKey != null -> tips.filter { it.key != lastKey }
            else -> tips
        }
        val picked = candidates.random()

        prefs.edit().putString(
            KEY_RECENT,
            (recent + listOf(picked.key)).takeLast(KEEP_RECENT).joinToString("|")
        ).apply()
        return picked.text
    }

    private fun buildTips(
        context: Context,
        store: SessionStore,
        s: VehicleStatus?,
        weather: WeatherService.Kind
    ): List<Tip> {
        val out = ArrayList<Tip>()
        val fmt = DecimalFormat("0.##")
        val temp = s?.outsideTemp?.let { fmt.format(it) }

        // 1. 今日天气（结合真实环境温度）
        val weatherDesc = when (weather) {
            WeatherService.Kind.CLEAR -> "晴天"
            WeatherService.Kind.CLOUDY -> "多云"
            WeatherService.Kind.OVERCAST -> "阴天"
            WeatherService.Kind.FOG -> "有雾"
            WeatherService.Kind.RAIN -> "下雨"
            WeatherService.Kind.SNOW -> "下雪"
        }
        val weatherSuffix = when (weather) {
            WeatherService.Kind.RAIN -> "出门记得带伞咩～"
            WeatherService.Kind.SNOW -> "路面滑，慢一点开哦～"
            WeatherService.Kind.FOG -> "雾气重，开车多留神咩～"
            WeatherService.Kind.CLEAR -> "天气不错，适合兜风咩～"
            WeatherService.Kind.CLOUDY -> "云朵软软的，出发吧～"
            WeatherService.Kind.OVERCAST -> "天色阴凉，注意添衣咩～"
        }
        out += Tip(
            "weather",
            if (temp != null) "今天$weatherDesc，$temp℃，$weatherSuffix"
            else "今天$weatherDesc，$weatherSuffix"
        )

        // 2. 油量还有多少（与车况卡同一口径）
        val fuel = s?.fuelLeftover
        val pct = s?.fuelPercentOf(CarModels.of(store.carModel).tank)
        if (fuel != null) {
            val amount = "${fmt.format(fuel)}L"
            val pctText = pct?.let { "（${it.toInt()}%）" }.orEmpty()
            out += Tip(
                "fuel",
                if ((pct ?: 50.0) < 20.0) "油箱还剩 $amount$pctText，该带我加餐啦咩～"
                else "油箱还有 $amount$pctText，能量满满～"
            )
        }

        // 3. 续航还有多少
        s?.remainedOilMile?.let { range ->
            val km = fmt.format(range)
            out += Tip(
                "range",
                if (range < 80.0) "续航只剩 $km km，记得早点加油哦～"
                else "续航还有 $km km，想去哪都妥妥的咩～"
            )
        }

        // 4. 电瓶电压
        s?.batteryVoltage?.let { v ->
            out += Tip("voltage", "电瓶 ${fmt.format(v)}V，我精神着呢咩～")
        }

        // 5. 空调温度
        s?.acTemp?.let { t ->
            out += Tip("ac", "车内空调 ${fmt.format(t)}℃，舒舒服服～")
        }

        // 6. 总里程
        s?.totalOdometer?.let { odo ->
            out += Tip("odometer", "总里程 ${fmt.format(odo)} km，陪你走了好远好远咩～")
        }

        // 7. 上次行程 + 油耗
        if (s?.tripMileage != null && s.tripOil != null) {
            out += Tip(
                "trip",
                "上次跑了 ${fmt.format(s.tripMileage)} km、油耗 ${fmt.format(s.tripOil)} L，真棒～"
            )
        }

        // 8. 车辆状态（按真实字段判断是否一切正常）
        if (s != null && !hasAlert(s)) {
            out += Tip("allok", "车门车窗都关好啦，一切正常咩～")
        }

        // 9. 时段问候
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        val greet = when {
            hour < 6 -> "夜深啦，早点休息哦咩～"
            hour < 11 -> "早上好呀，今天也要顺顺利利～"
            hour < 14 -> "中午好咩，记得按时吃饭～"
            hour < 18 -> "下午好呀，路上慢慢开～"
            else -> "晚上好咩，今天辛苦啦～"
        }
        out += Tip("greet", greet)
        return out
    }

    /** 与首页「一切正常」判定同源：任何一项开启/异常都算有动态 */
    private fun hasAlert(s: VehicleStatus): Boolean =
        listOf(
            s.doorFlOpen, s.doorFrOpen, s.doorRlOpen, s.doorRrOpen,
            s.windowFlOpen, s.windowFrOpen, s.windowRlOpen, s.windowRrOpen,
            s.sunroofOpen, s.trunkOpen, s.hoodOpen, s.engineRunning
        ).any { it == true }
}
