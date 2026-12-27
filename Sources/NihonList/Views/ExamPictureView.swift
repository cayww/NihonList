import SwiftUI

/// 真题配图：从 R2 按需加载并缓存，直接内嵌展示，不响应点击放大。
struct ExamPictureView: View {
    let imageId: String

    @State private var image: UIImage?
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if loading {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("配图加载中")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
            } else {
                Button {
                    retry += 1
                } label: {
                    Label("配图加载失败，点按重试", systemImage: "arrow.clockwise")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.softFill))
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: "\(imageId):\(retry)") {
            loading = true
            failed = false
            let loaded = await ExamPictureStore.shared.image(for: imageId)
            image = loaded
            loading = false
            failed = loaded == nil
        }
    }
}
