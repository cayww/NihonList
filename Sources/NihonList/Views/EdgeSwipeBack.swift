import SwiftUI

extension View {
    /// 从屏幕 / 分栏左侧边缘向右滑返回；只在水平位移明显时触发，避免干扰纵向滚动。
    func edgeSwipeBack(action: @escaping () -> Void) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .local)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard value.startLocation.x <= 32,
                          dx > 70,
                          abs(dy) < dx * 0.65 else { return }
                    action()
                }
        )
    }
}
