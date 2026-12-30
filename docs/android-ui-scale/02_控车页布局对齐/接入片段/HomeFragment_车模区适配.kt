// ===== 文件：HomeFragment.kt（在 onViewCreated 里、findViewById 之后插入）=====
import androidx.core.view.doOnLayout
import com.changan.kongche.ui.scale.CarStageMetrics
import com.changan.kongche.ui.scale.ScaleHostFrameLayout
import com.changan.kongche.ui.scale.UiScaleController

// 找到承载本 Fragment 的缩放宿主（Activity 根内容的第一个子 View）
val host = requireActivity().findViewById<android.widget.FrameLayout>(android.R.id.content)
    ?.getChildAt(0) as? ScaleHostFrameLayout

if (host != null) {
    // 1) 首次布局完成后按逻辑屏高设置车模区 / 天气天空层
    host.doOnLayout {
        CarStageMetrics.apply(
            host = host,
            sky = weatherSkyView,
            frame = carModelFrame,
            gl = carGLView,
            cloud = cloudCarView,
            fallback = carFallbackImg,
            mascot = view.findViewById(R.id.mascotSprite)
        )
    }
    // 2) 切换「界面大小」档位后重新按新的逻辑屏高取景（无需重建页面）
    UiScaleController.observe {
        host.post {
            CarStageMetrics.apply(
                host = host,
                sky = weatherSkyView,
                frame = carModelFrame,
                gl = carGLView,
                cloud = cloudCarView,
                fallback = carFallbackImg,
                mascot = view.findViewById(R.id.mascotSprite)
            )
        }
    }
}

// ===== 3D 清晰度补偿（可选但推荐）=====
// 缩放档位 < 1 时，ScaleHostFrameLayout 的逻辑尺寸变大，CloudCarView / CarGLTextureView
// 的像素宽高会按物理尺寸分配，视觉上清晰度不变；若希望像 iOS 一样 2.0x 高清：
//   val dpr = (resources.displayMetrics.density * 2f / UiScaleController.current()).coerceAtMost(3f)
//   cloudCarView.setRenderScale(dpr)
//   carGLView.setRenderScale(dpr)

// ===== 小羊精灵同步 =====
// 小羊在 carModelFrame 内且 match_parent，车模区放大后小羊落位按新高度随机分布；
// 已在 02_控车页布局对齐/接入片段/fragment_home_调整后.xml 中给 mascotSprite 加了 16dp 内缩，
// 与 iOS MascotSpriteView 的 (screenWidth - 32) 宽度完全一致。
