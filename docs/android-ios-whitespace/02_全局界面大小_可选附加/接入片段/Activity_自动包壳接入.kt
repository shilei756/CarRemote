// ===== 文件：Application.kt（CakocheApplication / KongcheApplication）=====
override fun onCreate() {
    super.onCreate()
    com.changan.kongche.ui.scale.UiScaleController.init(this)
    // ... 原有初始化
}

// ===== 文件：MainActivity.kt（或 BaseActivity.kt）=====
import android.os.Bundle
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.appcompat.app.AppCompatActivity
import com.changan.kongche.ui.scale.ScaleHostFrameLayout
import com.changan.kongche.ui.scale.UiScaleController

/**
 * 自动给所有 Activity 套上全局缩放宿主：
 *  1) setContentView 之后把 android.R.id.content 的原有子 View 整体搬进 ScaleHostFrameLayout
 *  2) 这样新增/修改任何页面布局都不用改 XML 根节点
 */
override fun setContentView(layoutResID: Int) {
    super.setContentView(layoutResID)
    wrapContentWithScaleHost()
}

override fun setContentView(view: View) {
    super.setContentView(view)
    wrapContentWithScaleHost()
}

private fun wrapContentWithScaleHost() {
    UiScaleController.init(this)
    val content = findViewById<FrameLayout>(android.R.id.content) ?: return
    if (content.getChildAt(0) is ScaleHostFrameLayout) return
    val host = ScaleHostFrameLayout(this).apply {
        // 可选：在 res/values/ids.xml 里加 <item name="uiScaleHost" type="id" />；
        // 不加也可，HomeFragment 会向上遍历 android.R.id.content 的第一个子 View
        // id = R.id.uiScaleHost
        layoutParams = FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        )
    }
    val children = (0 until content.childCount).map { content.getChildAt(it) }
    children.forEach { content.removeView(it) }
    host.addView(children[0])   // 一般 content 只有一个根 View
    // 若存在多个子 View（罕见），逐个移入
    children.drop(1).forEach { host.addView(it) }
    content.addView(host)
}

// ===== 可选：如果你的 Activity 用的是 Edge-to-Edge / 透明状态栏 =====
// 保持 scaleHost.compatibleInsets = true（默认），并在主题中：
//   <item name="android:windowLightStatusBar">true</item>
//   window.decorView.systemUiVisibility 保持原有设置不变

// ===== 坑位提醒 =====
// 1. 不要在 ScaleHostFrameLayout 外面再套一层 setScaleX/Y 的 view，否则会二次缩放。
// 2. Dialog / PopupWindow / Toast 属于独立 Window，不会被 content 根缩放；
//    若希望弹窗也一起缩小，可对 dialog.window?.decorView 使用同样的
//    scaleX/scaleY + 宽高除以 scale（一般不需要）。
// 3. 旋转屏幕时 ScaleHostFrameLayout.onMeasure 会按新的物理尺寸重算，无需额外处理。
// 4. WebView / GLSurfaceView / TextureView 放在宿主内即可正常随比例缩放，
//    但 WebView 内部 window.devicePixelRatio 不变；若车模清晰度不足，
//    在 CloudCarView 初始化时按 1/scale 提高渲染分辨率（见 02 节 CatStageMetrics）。
