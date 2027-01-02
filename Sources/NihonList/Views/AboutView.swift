import SwiftUI
import UIKit

/// 关于页面：应用定位、核心体验与开源许可入口。
struct AboutView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let sourceURLString = "https://github.com/cayww/NihonList"
    private static let fallbackVersion = "1.0.0"
    private static let tagline = "把 JLPT 备考，变成每天可完成的一小步。"
    private static let introText = "NihonList 是一款免费、开源的 iPhone 与 iPad 日语学习 App，专注 JLPT N5–N1。按天安排新学与复习，用艾宾浩斯遗忘曲线巩固记忆；无需账号，核心流程离线可用。"
    private static let privacyText = "学习数据默认保存在本机，可自行导出备份，也可选用 WebDAV 同步。"

    /// 与启动占位一致，直接读取 App 包内的应用图标资源。
    private static let appIcon: UIImage? = {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }()

    private static let versionText: String = {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let trimmed = shortVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? AboutView.fallbackVersion : trimmed
    }()

    var body: some View {
        ScrollView {
            pageContent
                .frame(maxWidth: 620)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
        }
        .background(AppBackground())
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 关于页始终在设置弹窗内展示，只保留单列布局。
    private var pageContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            heroCard
            introCard
                .padding(.top, 14)
            coreSection
                .padding(.top, 26)
            sourceSection
                .padding(.top, 26)
            footer
                .padding(.top, 18)
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                horizontalHeroIdentity
                stackedHeroIdentity
            }

            Divider()
                .padding(.top, 19)

            Text(Self.tagline)
                .font(.body.weight(.medium))
                .lineSpacing(3)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 13)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.brandAccent)
                        .frame(width: 3)
                        .padding(.vertical, 3)
                }
                .padding(.top, 16)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aboutCard()
    }

    private var horizontalHeroIdentity: some View {
        HStack(alignment: .center, spacing: 16) {
            appIconView
            appName
            Spacer(minLength: 0)
            versionBadge
        }
    }

    private var stackedHeroIdentity: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                appIconView
                Spacer(minLength: 8)
                versionBadge
            }
            appName
        }
    }

    private var appName: some View {
        Text("NihonList")
            .font(.title.weight(.bold))
            .tracking(-0.5)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var appIconView: some View {
        if let icon = Self.appIcon {
            Image(uiImage: icon)
                .resizable()
                .scaledToFit()
                .frame(width: 74, height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color.softFill)
                .frame(width: 74, height: 74)
                .overlay {
                    // 固定尺寸的图标占位，避免辅助功能字号下文字被裁剪。
                    Text("日")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .accessibilityHidden(true)
        }
    }

    private var versionBadge: some View {
        Text(Self.versionText)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color.brandAccent)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.brandAccent.opacity(0.11))
            )
            .fixedSize()
            .accessibilityLabel("版本 \(Self.versionText)")
    }

    // MARK: - Project introduction

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.brandAccent)
                    .frame(width: 4, height: 13)
                    .accessibilityHidden(true)
                Text("项目介绍")
                    .font(.footnote.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(Color.brandAccent)
            }
            .accessibilityElement(children: .combine)

            Text("专注 JLPT N5–N1，免费且开源")
                .font(.title3.weight(.bold))
                .tracking(-0.2)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)

            Text(Self.introText)
                .font(.subheadline)
                .lineSpacing(5)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            privacyNote
                .padding(.top, 16)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aboutCard()
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.shield")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.brandAccent)
                .accessibilityHidden(true)
            Text(Self.privacyText)
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(Color.aboutSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.softFill)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: - Core experience

    private var coreSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionTitle("核心体验")
            LazyVGrid(columns: featureColumns, spacing: 10) {
                ForEach(AboutFeature.allCases) { feature in
                    AboutFeatureCard(feature: feature)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var featureColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible(), spacing: 10, alignment: .top)]
        }
        return [
            GridItem(.flexible(), spacing: 10, alignment: .top),
            GridItem(.flexible(), spacing: 10, alignment: .top)
        ]
    }

    // MARK: - Open source

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionTitle("开源与许可")

            VStack(spacing: 0) {
                if let sourceURL = URL(string: Self.sourceURLString) {
                    Link(destination: sourceURL) {
                        AboutLinkRow(
                            systemImage: "chevron.left.forwardslash.chevron.right",
                            iconStyle: .neutral,
                            title: "查看源代码",
                            subtitle: "github.com/cayww/NihonList",
                            accessory: .external
                        )
                    }
                    .buttonStyle(PressableButtonStyle(pressedScale: 0.99))
                    .accessibilityHint("在浏览器中打开 GitHub 仓库")
                }

                Divider()

                NavigationLink {
                    OpenSourceLicensesView()
                } label: {
                    AboutLinkRow(
                        systemImage: "doc.text",
                        iconStyle: .accent,
                        title: "开源许可与词库来源",
                        subtitle: "代码 MPL-2.0 · 第三方内容另附许可",
                        accessory: .chevron
                    )
                }
                .buttonStyle(PressableButtonStyle(pressedScale: 0.99))
            }
            .aboutCard(cornerRadius: 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private var footer: some View {
        Text("NihonList \(Self.versionText)")
            .font(.caption)
            .foregroundStyle(Color.aboutSecondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Feature card

private enum AboutFeature: String, CaseIterable, Identifiable {
    case list
    case review
    case practice
    case local

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: return "列表式学习"
        case .review: return "遗忘曲线复习"
        case .practice: return "多样化练习"
        case .local: return "数据留在本机"
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .review: return "clock.arrow.circlepath"
        case .practice: return "square.and.pencil"
        case .local: return "lock"
        }
    }
}

private struct AboutFeatureCard: View {
    let feature: AboutFeature
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.brandAccent.opacity(0.12))
                .frame(width: badgeSize, height: badgeSize)
                .overlay {
                    Image(systemName: feature.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.brandAccent)
                        .accessibilityHidden(true)
                }
                .accessibilityHidden(true)

            Text(feature.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .aboutCard(cornerRadius: 19)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Link row

private struct AboutLinkRow: View {
    enum IconStyle {
        case neutral
        case accent
    }

    enum Accessory {
        case external
        case chevron
    }

    let systemImage: String
    let iconStyle: IconStyle
    let title: String
    let subtitle: String
    let accessory: Accessory

    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 31

    var body: some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(iconFill)
                .frame(width: iconSize, height: iconSize)
                .overlay {
                    Image(systemName: systemImage)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(iconForeground)
                        .accessibilityHidden(true)
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.aboutSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            switch accessory {
            case .external:
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var iconFill: Color {
        switch iconStyle {
        case .neutral: return Color.softFill
        case .accent: return Color.brandAccent.opacity(0.12)
        }
    }

    private var iconForeground: Color {
        switch iconStyle {
        case .neutral: return Color.primary
        case .accent: return Color.brandAccent
        }
    }
}

// MARK: - Open source licenses

private struct OpenSourceLicensesView: View {
    private let deckURLString = "https://github.com/5mdld/anki-jlpt-decks"
    private let deckLicenseURLString = "https://creativecommons.org/licenses/by-nc/4.0/"
    private let kotobaURLString = "https://github.com/mistval/kotoba"
    private let kotobaLicenseURLString = "https://opensource.org/license/mit"
    private let kanaAudioURLString = "https://funjapaneselearning.com"
    private let kanaSoundsURLString = "https://huggingface.co/datasets/arsalan-anwari/kana-sounds"
    private let kanaLicenseURLString = "https://creativecommons.org/licenses/by/4.0/"
    private let kanjiVGURLString = "https://kanjivg.tagaini.net"
    private let kanjiVGLicenseURLString = "https://creativecommons.org/licenses/by-sa/3.0/"
    private let ductusURLString = "https://github.com/wieluk/ductus"
    private let ductusLicenseURLString = "https://www.gnu.org/licenses/gpl-3.0.html"
    private let openCCURLString = "https://github.com/BYVoid/OpenCC"
    private let openCCLicenseURLString = "https://www.apache.org/licenses/LICENSE-2.0"

    var body: some View {
        List {
            Section("应用代码") {
                Text("NihonList（MPL-2.0）")
                NavigationLink("查看 MPL-2.0 许可全文") {
                    LicenseDocumentView(title: "Mozilla Public License 2.0", resourceName: "NihonList-LICENSE")
                }
            }

            Section("开源内容") {
                Text("egg rolls《JLPT N1～N5 一万词》v3.5（词库与真人发音，CC BY-NC 4.0）")
                externalLink("GitHub anki-jlpt-decks", urlString: deckURLString)
                externalLink("许可：CC BY-NC 4.0", urlString: deckLicenseURLString)

                Text("Kotoba（MIT License，Copyright (c) 2018 mistval）")
                externalLink("GitHub Kotoba", urlString: kotobaURLString)
                externalLink("许可：MIT License", urlString: kotobaLicenseURLString)

                Text("Kana Sounds / FUN Japanese Learning（CC BY 4.0）")
                externalLink("Kana Sounds 数据集", urlString: kanaSoundsURLString)
                externalLink("FUN Japanese Learning", urlString: kanaAudioURLString)
                externalLink("许可：CC BY 4.0", urlString: kanaLicenseURLString)

                Text("KanjiVG（CC BY-SA 3.0，Copyright (C) 2009/2010/2011 Ulrich Apel）")
                externalLink("KanjiVG", urlString: kanjiVGURLString)
                externalLink("许可：CC BY-SA 3.0", urlString: kanjiVGLicenseURLString)

                Text("Ductus（GPL-3.0-or-later）")
                externalLink("GitHub Ductus", urlString: ductusURLString)
                externalLink("许可：GPL-3.0-or-later", urlString: ductusLicenseURLString)

                Text("OpenCC（Apache-2.0）")
                externalLink("GitHub OpenCC", urlString: openCCURLString)
                externalLink("许可：Apache-2.0", urlString: openCCLicenseURLString)
            }

            Section("完整声明") {
                NavigationLink("第三方内容与开源声明") {
                    LicenseDocumentView(title: "第三方内容与开源声明", resourceName: "THIRD_PARTY_NOTICES")
                }
            }
        }
        .navigationTitle("开源许可与词库来源")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func externalLink(_ title: String, urlString: String) -> some View {
        if let url = URL(string: urlString) {
            Link(destination: url) {
                Label(title, systemImage: "arrow.up.right.square")
            }
        }
    }
}

private struct LicenseDocumentView: View {
    let title: String
    let resourceName: String

    private var documentText: String {
        guard let url = Bundle.module.url(forResource: resourceName, withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return "许可文本未找到"
        }
        return content
    }

    var body: some View {
        ScrollView {
            MarkdownContentView(source: documentText, baseSize: 15)
                .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Card surface

private extension Color {
    /// 比系统 `.secondary` 对比度更高，仍随浅色 / 深色外观自动变化。
    static let aboutSecondaryText = Color.primary.opacity(0.68)
}

private struct AboutCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.035), radius: 2, x: 0, y: 1)
    }
}

private extension View {
    func aboutCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(AboutCardModifier(cornerRadius: cornerRadius))
    }
}