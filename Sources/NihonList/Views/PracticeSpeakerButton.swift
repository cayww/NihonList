import SwiftUI

/// 拼词 / 拼句 / 强化测试答完后的发音按钮：只在题目答完后显示，
/// 点击可重听正确答案（单词读词条，语法读句型）。
struct PracticeSpeakerButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.brandAccent)
                .frame(width: 34, height: 34)
                .frame(width: 44, height: 44) // 视觉保持 34，触控区满足 44pt 最小点击尺寸
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放发音")
    }
}
