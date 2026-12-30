// ===== 文件：我的页 / 设置页（ProfileFragment / SettingsFragment）=====
// 说明：下方 16.dp / 14.dp 为项目已有的 dp 扩展；若没有，请替换为
//   (16 * resources.displayMetrics.density).toInt()
// 在「车辆异常提醒」「行程统计」附近插入一个入口行（与 iOS SettingsView.swift:454 一致）：

val row = LinearLayout(requireContext()).apply {
    orientation = LinearLayout.HORIZONTAL
    gravity = Gravity.CENTER_VERTICAL
    setPadding(16.dp, 14.dp, 16.dp, 14.dp)
    isClickable = true
    setOnClickListener {
        // 方式 A：跳到独立的「界面大小」页
        val page = com.changan.kongche.ui.scale.UiScaleSettingsPage.create(requireContext())
        // 放进现有的设置页容器（FrameLayout / LinearLayout），或使用 Dialog/Activity 承载
        settingsContainer.removeAllViews()
        settingsContainer.addView(page)
        // 方式 B：如果你的项目已有 Activity 路由，可新建 ScaleSettingsActivity 承载 create(context)
    }
}
row.addView(TextView(requireContext()).apply {
    text = "界面大小"
    textSize = 15f
    setTextColor(Color.parseColor("#1E293B"))
})
row.addView(TextView(requireContext()).apply {
    text = "整体缩放以一页显示更多内容 · 当前 ${com.changan.kongche.ui.scale.UiScaleController.percentLabel()}"
    textSize = 11f
    setTextColor(Color.parseColor("#94A3B8"))
    // 用 weight 撑开靠右
    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
    gravity = Gravity.END
})
settingsContainer.addView(row)

// 若把设置页做成独立 Activity，可直接使用：
// class ScaleSettingsActivity : AppCompatActivity() {
//     override fun onCreate(savedInstanceState: Bundle?) {
//         super.onCreate(savedInstanceState)
//         UiScaleController.init(this)
//         setContentView(UiScaleSettingsPage.create(this))
//         title = "界面大小"
//     }
// }
