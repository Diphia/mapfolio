import SwiftUI

struct MapfolioAboutSheet: View {
    let reduceMotion: Bool

    @Environment(\.dismiss) private var dismiss

    private struct TipItem: Identifiable {
        let id: String
        let icon: String
        let title: String
        let detail: String
    }

    private struct SourceCredit: Identifiable {
        let id: String
        let title: String
        let detail: String
        let url: URL
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
    }

    private var tips: [TipItem] {
        [
            TipItem(
                id: "peek",
                icon: "hand.tap",
                title: AppText.aboutTipPeekTitle,
                detail: AppText.aboutTipPeekDetail
            ),
            TipItem(
                id: "search",
                icon: "magnifyingglass",
                title: AppText.aboutTipSearchTitle,
                detail: AppText.aboutTipSearchDetail
            ),
            TipItem(
                id: "import",
                icon: "doc.badge.plus",
                title: AppText.aboutTipImportTitle,
                detail: AppText.aboutTipImportDetail
            ),
            TipItem(
                id: "align",
                icon: "mappin.and.ellipse",
                title: AppText.aboutTipAlignTitle,
                detail: AppText.aboutTipAlignDetail
            )
        ]
    }

    private var credits: [SourceCredit] {
        [
            SourceCredit(
                id: "stanford",
                title: AppText.aboutCreditStanfordTitle,
                detail: AppText.aboutCreditStanfordDetail,
                url: URL(string: "https://purl.stanford.edu/df634mk1844")!
            ),
            SourceCredit(
                id: "loc",
                title: AppText.aboutCreditLOCTitle,
                detail: AppText.aboutCreditLOCDetail,
                url: URL(string: "https://www.loc.gov/item/2006458554/")!
            ),
            SourceCredit(
                id: "bpl",
                title: AppText.aboutCreditBPLTitle,
                detail: AppText.aboutCreditBPLDetail,
                url: URL(string: "https://collections.leventhalmap.org/")!
            ),
            SourceCredit(
                id: "allmaps",
                title: AppText.aboutCreditAllmapsTitle,
                detail: AppText.aboutCreditAllmapsDetail,
                url: URL(string: "https://allmaps.org/")!
            )
        ]
    }

    private let feedbackURL = URL(string: "mailto:feedback@monism.cc?subject=Mapfolio%20Feedback")!

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(MonolithPalette.hairline)
                .frame(height: 1)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    brandIntro
                    tipsSection
                    disclaimerSection
                    creditsSection
                    feedbackSection
                    versionFooter
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 20)
            }
        }
        .background(MonolithPalette.canvas.ignoresSafeArea())
        .fontDesign(.serif)
        .preferredColorScheme(.dark)
        .tint(MonolithPalette.ink)
        .presentationDragIndicator(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive.about.sheet")
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text(AppText.aboutLabel)
                .font(.footnote.weight(.medium))
                .tracking(1.4)
                .foregroundStyle(MonolithPalette.inkSecondary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MonolithPalette.ink)
                    .frame(width: 34, height: 34)
                    .background(
                        Rectangle()
                            .fill(MonolithPalette.surface)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
            .accessibilityIdentifier("archive.about.close")
            .accessibilityLabel(AppText.doneLabel)
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var brandIntro: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(AppText.aboutAppTitle)
                .font(.title2.weight(.medium))
                .tracking(0.6)
                .foregroundStyle(MonolithPalette.ink)

            Text(AppText.aboutSubtitle)
                .font(.footnote)
                .foregroundStyle(MonolithPalette.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tipsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(AppText.aboutTipsSectionTitle)

            VStack(spacing: 0) {
                ForEach(Array(tips.enumerated()), id: \.element.id) { index, tip in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: tip.icon)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(MonolithPalette.inkSecondary)
                            .frame(width: 22, alignment: .center)
                            .padding(.top, 2)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(tip.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(MonolithPalette.ink)

                            Text(tip.detail)
                                .font(.caption)
                                .foregroundStyle(MonolithPalette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)

                    if index < tips.count - 1 {
                        Rectangle()
                            .fill(MonolithPalette.hairlineSubtle)
                            .frame(height: 1)
                    }
                }
            }
            .background(MonolithPalette.surface)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
            )
        }
    }

    private var disclaimerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(AppText.aboutDisclaimerSectionTitle)

            Text(AppText.aboutDisclaimerBody)
                .font(.caption)
                .foregroundStyle(MonolithPalette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MonolithPalette.surface)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
                )
        }
    }

    private var creditsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(AppText.aboutCreditsSectionTitle)

            VStack(spacing: 0) {
                ForEach(Array(credits.enumerated()), id: \.element.id) { index, credit in
                    Link(destination: credit.url) {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(credit.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(MonolithPalette.ink)
                                    .multilineTextAlignment(.leading)

                                Text(credit.detail)
                                    .font(.caption)
                                    .foregroundStyle(MonolithPalette.inkMuted)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(MonolithPalette.inkMuted)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("archive.about.credit.\(credit.id)")

                    if index < credits.count - 1 {
                        Rectangle()
                            .fill(MonolithPalette.hairlineSubtle)
                            .frame(height: 1)
                    }
                }
            }
            .background(MonolithPalette.surface)
            .overlay(
                Rectangle()
                    .strokeBorder(MonolithPalette.hairline, lineWidth: 1)
            )
        }
    }

    private var feedbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(AppText.aboutFeedbackSectionTitle)

            Link(destination: feedbackURL) {
                HStack(spacing: 10) {
                    Image(systemName: "envelope")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(MonolithPalette.ink)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppText.aboutSendFeedbackTitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(MonolithPalette.ink)

                        Text(AppText.aboutFeedbackDetail)
                            .font(.caption)
                            .foregroundStyle(MonolithPalette.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(MonolithPalette.inkSecondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(MonolithPalette.surfaceElevated)
                .overlay(
                    Rectangle()
                        .strokeBorder(MonolithPalette.hairlineStrong, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("archive.about.feedback")
        }
    }

    private var versionFooter: some View {
        HStack {
            Text(AppText.aboutVersionLabel(version: appVersion))
                .font(.caption.monospacedDigit())
                .tracking(0.6)
                .foregroundStyle(MonolithPalette.inkFaint)
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.medium))
            .tracking(1.4)
            .foregroundStyle(MonolithPalette.inkMuted)
            .accessibilityAddTraits(.isHeader)
    }
}
