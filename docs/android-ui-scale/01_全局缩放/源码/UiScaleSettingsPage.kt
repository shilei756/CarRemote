package com.changan.kongche.ui.scale

import android.content.Context
import android.graphics.Color
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.abs

/**
 * 「界面大小」设置页（文案与选项与 iOS UIScalePage 逐字对齐）。
 * 纯代码构建，不依赖任何新增 XML / drawable 资源，直接塞进现有「我的」页容器即可。
 *
 * 使用：
 *   val page = UiScaleSettingsPage.create(context)
 *   container.addView(page)
 */
object UiScaleSettingsPage {

    private data class Option(val scale: Float, val percent: String, val desc: String)

    private val OPTIONS = listOf(
        Option(1.00f, "100%", "原始大小"),
        Option(0.95f, "95%",  "略微紧凑"),
        Option(0.90f, "90%",  "紧凑"),
        Option(0.85f, "85%",  "更紧凑"),
        Option(0.80f, "80%",  "最紧凑")
    )

    private fun dp(ctx: Context, v: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, ctx.resources.displayMetrics).toInt()

    fun create(context: Context): View {
        val root = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#FFFFFF"))
        }

        val blue = Color.parseColor("#2563EB")
        val txt = Color.parseColor("#1E293B")
        val muted = Color.parseColor("#94A3B8")
        val divider = Color.parseColor("#E8EDF3")

        // ---------- 一键恢复 ----------
        val resetBtn = TextView(context).apply {
            text = "↺  恢复默认大小（100%）"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            setTextColor(blue)
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(context, 20f), dp(context, 16f), dp(context, 20f), dp(context, 16f))
            setOnClickListener { UiScaleController.reset(); refresh(root) }
        }
        root.addView(resetBtn, LinearLayout.LayoutParams(MATCH, WRAP))

        root.addView(note(context,
            "觉得显示不舒服就点这里一键还原。底部标签栏始终可用，可随时回到本页调整。", muted, bottom = 14f))

        root.addView(sectionHeader(context, "界面大小", txt))
        root.addView(divider(context, divider))

        // ---------- 五档 ----------
        OPTIONS.forEach { opt ->
            val row = LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(context, 20f), dp(context, 14f), dp(context, 20f), dp(context, 14f))
                isClickable = true
                isFocusable = true
                setOnClickListener { UiScaleController.setScale(opt.scale); refresh(root) }
            }
            val pct = TextView(context).apply {
                text = opt.percent
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                setTextColor(txt)
                typeface = android.graphics.Typeface.DEFAULT_BOLD
            }
            row.addView(pct, LinearLayout.LayoutParams(WRAP, WRAP))

            val desc = TextView(context).apply {
                text = opt.desc
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setTextColor(muted)
                setPadding(dp(context, 12f), 0, 0, 0)
            }
            row.addView(desc, LinearLayout.LayoutParams(WRAP, WRAP))

            val spacer = View(context)
            row.addView(spacer, LinearLayout.LayoutParams(0, 1, 1f))

            val check = TextView(context).apply {
                text = "✓"
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                setTextColor(blue)
                typeface = android.graphics.Typeface.DEFAULT_BOLD
                tag = "check_${opt.percent}"
                visibility = if (abs(UiScaleController.current() - opt.scale) < 0.001f) View.VISIBLE else View.GONE
            }
            row.addView(check, LinearLayout.LayoutParams(WRAP, WRAP))
            row.tag = "row_${opt.percent}"

            root.addView(row, LinearLayout.LayoutParams(MATCH, WRAP))
            root.addView(divider(context, divider))
        }

        root.addView(note(context,
            "缩小整体界面可在一页内显示更多内容。修改后立即生效，重启 App 后按保存值自动恢复。底部标签栏始终保持可见可点，可随时切回本页调回 100%。",
            muted, bottom = 24f))

        refresh(root)
        return ScrollView(context).apply { addView(root) }
    }

    private fun refresh(root: LinearLayout) {
        val blue = Color.parseColor("#2563EB")
        val reset = root.getChildAt(0) as? TextView ?: return
        val isDefault = abs(UiScaleController.current() - 1.0f) < 0.001f
        reset.text = if (isDefault) "↺  恢复默认大小（100%）    ✓" else "↺  恢复默认大小（100%）"
        OPTIONS.forEach { opt ->
            val row = root.findViewWithTag<View>("row_${opt.percent}")
            val check = root.findViewWithTag<TextView>("check_${opt.percent}")
            val selected = abs(UiScaleController.current() - opt.scale) < 0.001f
            check?.visibility = if (selected) View.VISIBLE else View.GONE
            row?.setBackgroundColor(if (selected) Color.parseColor("#F5F9FF") else Color.TRANSPARENT)
            val pct = (row as? ViewGroup)?.getChildAt(0) as? TextView
            pct?.setTextColor(if (selected) blue else Color.parseColor("#1E293B"))
        }
    }

    private fun sectionHeader(ctx: Context, text: String, color: Int) = TextView(ctx).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
        setTextColor(color)
        typeface = android.graphics.Typeface.DEFAULT_BOLD
        setPadding(dp(ctx, 20f), dp(ctx, 12f), dp(ctx, 20f), dp(ctx, 8f))
    }

    private fun note(ctx: Context, text: String, color: Int, bottom: Float) = TextView(ctx).apply {
        this.text = text
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        setTextColor(color)
        setLineSpacing(dp(ctx, 3f).toFloat(), 1f)
        setPadding(dp(ctx, 20f), 0, dp(ctx, 20f), dp(ctx, bottom))
    }

    private fun divider(ctx: Context, color: Int) = View(ctx).apply {
        setBackgroundColor(color)
        val lp = LinearLayout.LayoutParams(MATCH, 1)
        lp.leftMargin = dp(ctx, 20f)
        lp.rightMargin = dp(ctx, 20f)
        layoutParams = lp
    }

    private const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
    private const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT
}
