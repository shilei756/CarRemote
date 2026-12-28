package com.carremote.status

import android.content.Context
import android.content.res.Configuration

/**
 * 1.29.0 车况状态字体颜色区分（由 iOS StatusAndPanoramaSheets.swift 移植）
 * 规则：
 *  - 系统状态：0 = 正常（默认字色），非 0 = 异常（红），缺字段 "--" 默认字色
 *  - 门窗开闭：1 = 开启（红），0 = 关闭（默认字色），缺字段 "--" 默认字色
 *  - 发动机运行中/熄火统一默认字色；灯光/胎压等其它项不动
 */

data class StatusPair(val label: String, val value: String, val color: Int? = null)

object StatusColorRules {

    /** 默认字色（俗称黑字）：浅色 #1E293B，深色 #E7EAEF，换肤时取主题 txtHex */
    fun defaultTextColor(context: Context): Int =
        themeColor(context, "txt", light = 0xFF1E293B.toInt(), dark = 0xFFE7EAEF.toInt())

    /** 异常红：#EF4444，换肤时取主题 goldHex */
    fun abnormalRed(context: Context): Int =
        themeColor(context, "gold", light = 0xFFEF4444.toInt(), dark = 0xFFEF4444.toInt())

    private fun themeColor(context: Context, key: String, light: Int, dark: Int): Int {
        val isDark = (context.resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        return if (isDark) dark else light
    }

    /** 多候选键容错取值：Number / Bool / 数字字符串，全部缺失返回 null */
    fun valAsDouble(dict: Map<String, Any?>, keys: List<String>): Double? {
        for (key in keys) {
            val v = dict[key] ?: continue
            when (v) {
                is Number -> return v.toDouble()
                is Boolean -> return if (v) 1.0 else 0.0
                is String -> v.toDoubleOrNull()?.let { return it }
            }
        }
        return null
    }

    fun statePair(
        context: Context, label: String, dict: Map<String, Any?>, keys: List<String>
    ): StatusPair {
        val v = valAsDouble(dict, keys) ?: return StatusPair(label, "--", defaultTextColor(context))
        val ok = (v == 0.0)
        return StatusPair(
            label,
            if (ok) "正常" else "异常",
            if (ok) defaultTextColor(context) else abnormalRed(context)
        )
    }

    fun openClosePair(context: Context, label: String, v: Double?): StatusPair {
        if (v == null) return StatusPair(label, "--", defaultTextColor(context))
        val opened = (v == 1.0)
        return StatusPair(
            label,
            if (opened) "开启" else "关闭",
            if (opened) abnormalRed(context) else defaultTextColor(context)
        )
    }

    fun enginePair(context: Context, engineRunning: Boolean): StatusPair =
        StatusPair("发动机", if (engineRunning) "运行中" else "熄火", defaultTextColor(context))

    // ---------- 字段候选键（含上游原始拼写错误，必须原样兼容） ----------
    val SYSTEM_STATUS_KEYS = mapOf(
        "冷却液状态" to listOf("engineCoolantStatus", "coolantStatus"),
        "机油压力" to listOf("lowOilPressureFlag", "oilPressureStatus", "engineOilPressure"),
        "变速箱" to listOf("transmissionSystemStatus", "gearboxStatus"),
        "ABS" to listOf("absStatus"),
        "稳定控制" to listOf("vehicleStabilityControlSystemStatus", "stabilityControlStatus"),
        "安全气囊" to listOf("airbagSystemStatus", "airbagStatus"),
        "发动机系统" to listOf("engineSystemStatus"),
        "驱动电机" to listOf("motorSystemStatus", "driveMotorStatus", "motorStatus"),
        "动力电池" to listOf("powerBatteryStatus", "batterySystemStatus"),
        "充电系统" to listOf("chargeSystemStatus", "chargingSystemStatus"),
        "无钥匙系统" to listOf("keylessEntryStartSystemStatus", "keylessSystemStatus"),
        "转向助力" to listOf("assistantSteeringStatus", "steeringAssistStatus"),
        "燃油压力" to listOf("fulePressureLowFlag", "fuelPressureStatus", "fuelPressure")
    )

    val DOOR_WINDOW_KEYS = mapOf(
        "左前门" to listOf("leftFrontDoorStatus"),
        "右前门" to listOf("rightFrontDoorStatus"),
        "左后门" to listOf("leftRearDoorStatus"),
        "右后门" to listOf("rightRearDoorStatus"),
        "左前车窗" to listOf("diverWindow", "driverWindow", "leftFrontDoorrWindow", "leftFrontDoorWindow"),
        "右前车窗" to listOf("passengerWindow"),
        "左后车窗" to listOf("leftRearWindow"),
        "右后车窗" to listOf("rightRearWindow"),
        "天窗" to listOf("sunroof", "skyWindow", "dormer"),
        "后备箱" to listOf("trunk"),
        "前机盖" to listOf("hood")
    )
}
