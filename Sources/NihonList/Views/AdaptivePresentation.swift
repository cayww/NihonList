import SwiftUI

/// 在 iPad regular 宽度下以全屏页面呈现，iPhone 保持系统 sheet。
/// 用于搜索、统计、测试、学习本等完整功能页，避免 iPad 默认 form sheet 过小。
private struct AdaptiveFullScreenModifier<Presented: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let isPresented: Binding<Bool>
    let content: () -> Presented

    @ViewBuilder
    func body(content base: Content) -> some View {
        if horizontalSizeClass == .regular {
            base.fullScreenCover(isPresented: isPresented) { content() }
        } else {
            base.sheet(isPresented: isPresented) { content() }
        }
    }
}

private struct AdaptiveFullScreenItemModifier<Item: Identifiable, Presented: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let item: Binding<Item?>
    let content: (Item) -> Presented

    @ViewBuilder
    func body(content base: Content) -> some View {
        if horizontalSizeClass == .regular {
            base.fullScreenCover(item: item) { value in content(value) }
        } else {
            base.sheet(item: item) { value in content(value) }
        }
    }
}

extension View {
    func adaptiveFullScreen<Presented: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Presented
    ) -> some View {
        modifier(AdaptiveFullScreenModifier(isPresented: isPresented, content: content))
    }

    func adaptiveFullScreen<Item: Identifiable, Presented: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Presented
    ) -> some View {
        modifier(AdaptiveFullScreenItemModifier(item: item, content: content))
    }
}
