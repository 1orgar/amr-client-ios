import AMRKit
import SwiftUI

private struct OpenInlineBookletKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable (BookletInfo) -> Void)? = nil
}

public extension EnvironmentValues {
    /// When provided (e.g. iPad Split View), opens the Digital Booklet inline in place of the right pane
    /// instead of presenting a centered modal sheet.
    var openInlineBooklet: (@MainActor @Sendable (BookletInfo) -> Void)? {
        get { self[OpenInlineBookletKey.self] }
        set { self[OpenInlineBookletKey.self] = newValue }
    }
}

/// Reusable Digital Booklet content pane usable standalone (e.g. iPad right pane)
/// or presented inside a modal sheet.
public struct BookletContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    public let booklet: BookletInfo?
    public var transport: (any AMRTransportProtocol)?
    public var isLoading: Bool
    public var headerTitle: String?
    public var topInset: CGFloat

    public init(
        booklet: BookletInfo?,
        transport: (any AMRTransportProtocol)? = nil,
        isLoading: Bool = false,
        headerTitle: String? = nil,
        topInset: CGFloat = 0
    ) {
        self.booklet = booklet
        self.transport = transport
        self.isLoading = isLoading
        self.headerTitle = headerTitle
        self.topInset = topInset
    }

    private var isWide: Bool { horizontalSizeClass == .regular }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isWide ? 22 : 18) {
                if let headerTitle, !headerTitle.isEmpty {
                    PWASectionHeader(
                        title: headerTitle,
                        horizontalPadding: 0,
                        topPadding: 0,
                        bottomPadding: 0
                    )
                }

                if isLoading {
                    ProgressView()
                        .tint(OLEDTheme.crimsonLive)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if let booklet, booklet.isAvailable {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(AMRLocalization.string("booklet.header", en: "APPLE DIGITAL BOOKLET", ru: "ЦИФРОВОЙ БУКЛЕТ APPLE"))
                                .font(.system(size: isWide ? 12 : 11, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(OLEDTheme.crimsonLive)
                            Spacer()
                            if let edition = booklet.editorial?.recordLabel, !edition.isEmpty {
                                Text(verbatim: edition.uppercased())
                                    .font(.system(size: 11, weight: .semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(OLEDTheme.secondaryText)
                            }
                        }
                        .padding(.bottom, 6)

                        Text(booklet.albumName ?? AMRLocalization.string("booklet.digital", en: "Digital Booklet", ru: "Цифровой буклет"))
                            .font(.system(size: isWide ? 28 : 22, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                        if let artist = booklet.artistName {
                            Text(verbatim: artist)
                                .font(.system(size: isWide ? 18 : 15, weight: .semibold))
                                .foregroundStyle(OLEDTheme.crimsonLive)
                        }
                    }

                    if let editorial = booklet.editorial {
                        VStack(alignment: .leading, spacing: 8) {
                            if let headline = editorial.headline {
                                Text(verbatim: headline)
                                    .font(.headline)
                                    .foregroundStyle(OLEDTheme.cyanICE)
                            }
                            if let summary = editorial.summary ?? editorial.linerNotes {
                                Text(verbatim: summary)
                                    .font(.subheadline)
                                    .foregroundStyle(OLEDTheme.primaryText.opacity(0.88))
                            }
                            if let label = editorial.recordLabel {
                                Text(verbatim: "\(label)\(editorial.releaseDate.map { " • \($0)" } ?? "")")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                        )
                    }

                    if !booklet.pages.isEmpty {
                        ForEach(booklet.pages) { page in
                            VStack(alignment: .leading, spacing: 8) {
                                if let imageURL = page.imageURL, !imageURL.isEmpty {
                                    ArtworkImageView(
                                        artworkPath: imageURL,
                                        transport: transport,
                                        cornerRadius: 10,
                                        fallbackSymbol: "book.pages"
                                    )
                                    .aspectRatio(
                                        CGFloat(max(0.5, Double(page.width ?? 3) / Double(max(1, page.height ?? 4)))),
                                        contentMode: .fit
                                    )
                                }
                                if let title = page.title, !title.isEmpty {
                                    Text(verbatim: title)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(OLEDTheme.cyanICE)
                                        .textCase(.uppercase)
                                } else if page.imageURL?.isEmpty != false {
                                    Text(AMRLocalization.format("booklet.page_number", en: "Page %d", ru: "Страница %d", page.pageNumber))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(OLEDTheme.cyanICE)
                                        .textCase(.uppercase)
                                }
                                if let caption = page.caption, !caption.isEmpty {
                                    Text(verbatim: caption)
                                        .font(.subheadline)
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                }
                            }
                            .padding(page.imageURL?.isEmpty == false ? 8 : 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(OLEDTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                            )
                        }
                    }

                    if !booklet.trackCredits.isEmpty {
                        Text(AMRLocalization.string("booklet.credits", en: "Session Credits", ru: "Кредиты записи"))
                            .font(.headline)
                            .foregroundStyle(OLEDTheme.primaryText)

                        VStack(spacing: 0) {
                            ForEach(booklet.trackCredits) { credit in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(verbatim: "\(credit.trackNumber.map { String(format: "%02d  ", $0) } ?? "")\(credit.title)")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(OLEDTheme.primaryText)
                                        Spacer()
                                        if let duration = credit.durationLabel {
                                            Text(verbatim: duration)
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(OLEDTheme.tertiaryText)
                                        }
                                    }
                                    if !credit.performers.isEmpty {
                                        Text(verbatim: credit.performers.joined(separator: ", "))
                                            .font(.caption)
                                            .foregroundStyle(OLEDTheme.secondaryText)
                                    }
                                    if !credit.producers.isEmpty {
                                        Text(AMRLocalization.format("booklet.producers", en: "Prod: %@", ru: "Продюсеры: %@", credit.producers.joined(separator: ", ")))
                                            .font(.caption2)
                                            .foregroundStyle(OLEDTheme.tertiaryText)
                                    }
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 12)
                                Divider().background(OLEDTheme.hairlineBorder)
                            }
                        }
                        .background(OLEDTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                        )
                    }
                } else {
                    Text(AMRLocalization.string("booklet.empty", en: "No digital booklet available for this release.", ru: "Для этого релиза цифровой буклет недоступен."))
                        .font(.system(size: isWide ? 15 : 14))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .padding(.top, 24)
                }
            }
            .frame(maxWidth: isWide ? 820 : .infinity, alignment: .leading)
            .padding(.horizontal, headerTitle != nil ? 20 : (isWide ? 28 : 20))
            .padding(.top, (headerTitle != nil ? 16 : (isWide ? 28 : 20)) + topInset)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: headerTitle != nil ? .leading : .center)
        }
        .background(OLEDTheme.canvasBackground)
    }
}

/// Inline right-panel Digital Booklet reader matching PWA `.booklet-viewer-overlay.inline-right-pane`,
/// with a floating top-right close capsule button.
public struct InlineBookletPaneView: View {
    public let booklet: BookletInfo?
    public var transport: (any AMRTransportProtocol)?
    public let onClose: () -> Void

    public init(
        booklet: BookletInfo?,
        transport: (any AMRTransportProtocol)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.booklet = booklet
        self.transport = transport
        self.onClose = onClose
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            BookletContentView(
                booklet: booklet,
                transport: transport,
                topInset: 46
            )

            Button {
                HapticsManager.tap()
                onClose()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                    Text(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть"))
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(
                    Color(red: 18 / 255, green: 18 / 255, blue: 24 / 255).opacity(0.92),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .padding(.top, 14)
            .padding(.trailing, 20)
            .accessibilityLabel(AMRLocalization.string("booklet.close", en: "Close Booklet", ru: "Закрыть буклет"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OLEDTheme.canvasBackground)
    }
}

/// Modal wrapper around `BookletContentView`.
public struct BookletSheetView: View {
    @Environment(\.dismiss) private var dismiss
    public let booklet: BookletInfo?
    public var transport: (any AMRTransportProtocol)?

    public init(booklet: BookletInfo?, transport: (any AMRTransportProtocol)? = nil) {
        self.booklet = booklet
        self.transport = transport
    }

    public var body: some View {
        NavigationStack {
            BookletContentView(booklet: booklet, transport: transport)
                .navigationTitle(AMRLocalization.string("booklet.title", en: "Digital Booklet", ru: "Цифровой буклет"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                            dismiss()
                        }
                    }
                }
        }
    }
}
