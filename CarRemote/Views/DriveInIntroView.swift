import SwiftUI

/// 1.22 车模驶入开屏浮层：红色 S 标 + 向消失点收敛的路面线。
/// 覆盖在车模舞台上，与车模驶入动画(1.35s)同步出现，停稳后淡出。
/// 只覆盖车模区，不拦截控车页其它交互；点按可提前跳过。
struct DriveInIntroView: View {
    /// 由父视图在动画结束后置 false；也可用点按提前跳过
    @Binding var isShowing: Bool
    @State private var appeared = false

    private let duration: Double = 1.35

    var body: some View {
        ZStack {
            // 深色衬底，让红 S 标与路面线清晰；随淡出一起消失
            Color.black.opacity(appeared ? 0.82 : 0)
                .ignoresSafeArea()

            // 收敛到中心的路面透视线（两条从底部向消失点收拢）
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let vx = w / 2
                let vy = h * 0.42
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: vx - w * 0.62, y: h))
                        p.addLine(to: CGPoint(x: vx - w * 0.012, y: vy))
                    }
                    .stroke(Color.red.opacity(0.55), lineWidth: 1.5)
                    Path { p in
                        p.move(to: CGPoint(x: vx + w * 0.62, y: h))
                        p.addLine(to: CGPoint(x: vx + w * 0.012, y: vy))
                    }
                    .stroke(Color.red.opacity(0.55), lineWidth: 1.5)
                    // 中心虚线
                    Path { p in
                        var y = h
                        while y > vy {
                            let t = (y - vy) / max(h - vy, 1)
                            let len = 4 + 14 * t
                            p.move(to: CGPoint(x: vx, y: y))
                            p.addLine(to: CGPoint(x: vx, y: y - len))
                            y -= len + 10 + 26 * t
                        }
                    }
                    .stroke(Color.red.opacity(0.35), lineWidth: 1.2)
                }
                .opacity(appeared ? 1 : 0)
            }

            // 红色 S 标
            VStack(spacing: 6) {
                Text("S")
                    .font(.system(size: 84, weight: .black, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [Color(red: 1.0, green: 0.18, blue: 0.20),
                                                Color(red: 0.75, green: 0.04, blue: 0.08)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: Color.red.opacity(0.75), radius: 22, x: 0, y: 0)
                    .scaleEffect(appeared ? 1 : 0.7)
                Text("SPORT")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .tracking(6)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: -30)
        }
        .allowsHitTesting(true)
        .contentShape(Rectangle())
        .onTapGesture { dismissNow() }
        .onAppear {
            withAnimation(.easeOut(duration: 0.35)) { appeared = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { dismissNow() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("驶入开场动画，轻点可跳过")
    }

    private func dismissNow() {
        withAnimation(.easeInOut(duration: 0.35)) { appeared = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) {
            isShowing = false
        }
    }
}
