import SwiftUI

/// 习题分类下的题型列表：按科目显示 JLPT 试卷中实际出现的题型。
struct ExerciseTypePickerView: View {
    let launch: ExerciseSubjectLaunch

    @EnvironmentObject private var presenter: ExercisePresenter

    private var levelLabel: String {
        launch.level == ExerciseBank.allLevel ? "全部级别" : launch.level
    }

    private var totalQuestions: Int {
        ExerciseBank.shared.count(subject: launch.subject, level: launch.level)
    }

    private var availableTypes: [ExerciseType] {
        ExerciseType.types(for: launch.subject).filter {
            ExerciseBank.shared.count(subject: launch.subject, type: $0, level: launch.level) > 0
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: launch.subject.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.brandAccent)
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.brandAccent.opacity(0.12))
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(levelLabel) · \(launch.subject.title)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("共 \(totalQuestions) 题")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            }

            Section {
                ForEach(availableTypes) { type in
                    let count = ExerciseBank.shared.count(subject: launch.subject, type: type, level: launch.level)
                    let available = type.isAvailable && count > 0
                    Button {
                        presenter.open(type: type, level: launch.level)
                    } label: {
                        typeRow(type, count: count, available: available)
                    }
                    .buttonStyle(.plain)
                    .disabled(!available)
                }
            } header: {
                Text("选择题型")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func typeRow(_ type: ExerciseType, count: Int, available: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: type.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(available ? .brandAccent : .secondary)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(available ? Color.brandAccent.opacity(0.10) : Color.softFill)
                )

            Text(type.title)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(available ? .primary : .secondary)

            Spacer(minLength: 8)

            if available {
                Text("\(count) 题")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.secondary.opacity(0.5))
            } else {
                Text("即将上线")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.softFill))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(available ? "\(type.title)，\(count) 题" : "\(type.title)，即将上线")
    }
}
