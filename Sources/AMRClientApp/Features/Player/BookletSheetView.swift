import AMRKit
import PDFKit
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
/// or presented inside a modal sheet, supporting both native PDFKit documents and editorial liner credits.
public struct BookletContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    public let booklet: BookletInfo?
    public var transport: (any AMRTransportProtocol)?
    public var isLoading: Bool
    public var headerTitle: String?
    public var topInset: CGFloat
    public var onRefresh: (() async -> Void)?

    private enum DisplayMode: String, CaseIterable {
        case editorial
        case pdf
    }

    @State private var displayMode: DisplayMode = .editorial
    @State private var loadedPDFDocument: PDFDocument?
    @State private var isLoadingPDF = false

    public init(
        booklet: BookletInfo?,
        transport: (any AMRTransportProtocol)? = nil,
        isLoading: Bool = false,
        headerTitle: String? = nil,
        topInset: CGFloat = 0,
        onRefresh: (() async -> Void)? = nil
    ) {
        self.booklet = booklet
        self.transport = transport
        self.isLoading = isLoading
        self.headerTitle = headerTitle
        self.topInset = topInset
        self.onRefresh = onRefresh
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
                    headerSection(booklet)

                    if booklet.hasPDFDocument && (booklet.hasEditorialContent || !booklet.pages.isEmpty) {
                        Picker("", selection: $displayMode) {
                            Text(AMRLocalization.string("booklet.tab.notes", en: "Liner Notes & Credits", ru: "Буклет и кредиты"))
                                .tag(DisplayMode.editorial)
                            Text(AMRLocalization.string("booklet.tab.pdf", en: "Original PDF", ru: "Оригинал PDF"))
                                .tag(DisplayMode.pdf)
                        }
                        .pickerStyle(.segmented)
                    }

                    if displayMode == .pdf || (booklet.hasPDFDocument && !booklet.hasEditorialContent && booklet.pages.isEmpty) {
                        pdfSection(booklet)
                    } else {
                        editorialAndPagesSection(booklet)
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
        .task(id: booklet?.pdfURL ?? "") {
            loadedPDFDocument = nil
            if booklet?.isOriginalPDF == true && booklet?.hasPDFDocument == true && booklet?.pages.isEmpty == true {
                displayMode = .pdf
            }
            guard let pdfPath = booklet?.pdfURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pdfPath.isEmpty else { return }
            isLoadingPDF = true
            defer { isLoadingPDF = false }
            if let transport, let data = try? await transport.fetchHTTPData(pathAndQuery: pdfPath),
               let doc = PDFDocument(data: data) {
                loadedPDFDocument = doc
            } else if let directURL = URL(string: pdfPath), let doc = PDFDocument(url: directURL) {
                loadedPDFDocument = doc
            }
        }
    }

    @ViewBuilder
    private func headerSection(_ booklet: BookletInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(AMRLocalization.string("booklet.header", en: "APPLE DIGITAL BOOKLET", ru: "ЦИФРОВОЙ БУКЛЕТ APPLE"))
                    .font(.system(size: isWide ? 12 : 11, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(OLEDTheme.crimsonLive)

                if booklet.editorial?.isMasteredForItunes == true {
                    Text("APPLE DIGITAL MASTER")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(OLEDTheme.cyanICE)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(OLEDTheme.cyanICE.opacity(0.14), in: Capsule())
                }

                Spacer()

                if let onRefresh {
                    Button {
                        HapticsManager.tap()
                        Task { await onRefresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .frame(width: 28, height: 28)
                            .background(OLEDTheme.surfaceCard, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AMRLocalization.string("booklet.refresh", en: "Refresh Booklet", ru: "Обновить буклет"))
                }

                if let edition = booklet.editorial?.recordLabel, !edition.isEmpty {
                    Text(verbatim: edition.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, 4)

            Text(booklet.albumName ?? AMRLocalization.string("booklet.digital", en: "Digital Booklet", ru: "Цифровой буклет"))
                .font(.system(size: isWide ? 28 : 22, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)
            if let artist = booklet.artistName {
                Text(verbatim: artist)
                    .font(.system(size: isWide ? 18 : 15, weight: .semibold))
                    .foregroundStyle(OLEDTheme.crimsonLive)
            }

            if let traits = booklet.editorial?.audioTraits, !traits.isEmpty {
                WrappingPillsLayout(spacing: 6) {
                    ForEach(traits, id: \.self) { trait in
                        Text(verbatim: trait.uppercased())
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.emerald)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(OLEDTheme.emerald.opacity(0.12), in: Capsule())
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func pdfSection(_ booklet: BookletInfo) -> some View {
        if isLoadingPDF {
            ProgressView(AMRLocalization.string("booklet.loading_pdf", en: "Loading PDF Booklet…", ru: "Загрузка PDF-буклета…"))
                .tint(OLEDTheme.crimsonLive)
                .frame(maxWidth: .infinity, minHeight: 360)
        } else if let doc = loadedPDFDocument {
            PDFKitDocumentView(document: doc)
                .frame(minHeight: isWide ? 640 : 480)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )
        } else {
            Text(AMRLocalization.string("booklet.pdf_unavailable", en: "PDF file could not be loaded.", ru: "Не удалось загрузить файл PDF."))
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.secondaryText)
        }
    }

    @ViewBuilder
    private func editorialAndPagesSection(_ booklet: BookletInfo) -> some View {
        if let editorial = booklet.editorial,
           (editorial.headline != nil || editorial.summary != nil || editorial.linerNotes != nil || editorial.copyright != nil) {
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
                if let copy = editorial.copyright {
                    Text(verbatim: copy)
                        .font(.caption2)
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
            Text(AMRLocalization.string("booklet.credits", en: "Session & Studio Credits", ru: "Студийные кредиты записи"))
                .font(.headline)
                .foregroundStyle(OLEDTheme.primaryText)

            VStack(spacing: 0) {
                ForEach(booklet.trackCredits) { credit in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(verbatim: "\(credit.trackNumber.map { String(format: "%02d  ", $0) } ?? "")\(credit.title)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                            if let badge = credit.audioBadge {
                                Text(verbatim: badge)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OLEDTheme.emerald)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(OLEDTheme.emerald.opacity(0.14), in: Capsule())
                            }
                            Spacer()
                            if let duration = credit.durationLabel {
                                Text(verbatim: duration)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                        }
                        if !credit.composers.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.composers", en: "Written by", ru: "Авторы"), values: credit.composers)
                        }
                        if !credit.vocals.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.vocals", en: "Vocals", ru: "Вокал"), values: credit.vocals)
                        }
                        if !credit.instruments.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.instruments", en: "Instruments", ru: "Инструменты"), values: credit.instruments)
                        } else if !credit.performers.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.performers", en: "Performers", ru: "Исполнители"), values: credit.performers)
                        }
                        if !credit.producers.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.producers_lbl", en: "Producers", ru: "Продюсеры"), values: credit.producers)
                        }
                        if !credit.studios.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.studios", en: "Studios & Engineering", ru: "Студия и сведение"), values: credit.studios)
                        } else if !credit.engineers.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.engineers", en: "Engineering", ru: "Инженеры"), values: credit.engineers)
                        }
                        if !credit.samples.isEmpty {
                            creditLine(label: AMRLocalization.string("booklet.samples", en: "Samples", ru: "Сэмплы"), values: credit.samples)
                        }
                        if let note = credit.note {
                            Text(verbatim: note)
                                .font(.caption)
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .padding(.top, 2)
                        }
                        if let isrc = credit.isrc {
                            Text(verbatim: "ISRC: \(isrc)")
                                .font(.system(size: 10, design: .monospaced))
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
    }

    private func creditLine(label: String, values: [String]) -> some View {
        Text(verbatim: "\(label): \(values.joined(separator: ", "))")
            .font(.caption2)
            .foregroundStyle(OLEDTheme.secondaryText)
    }
}

private struct PDFKitDocumentView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .black
        view.document = document
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document !== document {
            uiView.document = document
        }
    }
}

/// Inline right-panel Digital Booklet reader matching PWA `.booklet-viewer-overlay.inline-right-pane`.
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

/// Modal wrapper around `BookletContentView` with optional live refresh via `AMRSessionStore`.
public struct BookletSheetView: View {
    @Environment(\.dismiss) private var dismiss
    public var session: AMRSessionStore?
    @State private var activeBooklet: BookletInfo?
    @State private var isRefreshing = false
    public var transport: (any AMRTransportProtocol)?

    public init(booklet: BookletInfo?, transport: (any AMRTransportProtocol)? = nil, session: AMRSessionStore? = nil) {
        _activeBooklet = State(initialValue: booklet)
        self.transport = transport ?? session?.currentTransport
        self.session = session
    }

    public var body: some View {
        NavigationStack {
            BookletContentView(
                booklet: activeBooklet,
                transport: transport,
                isLoading: isRefreshing,
                onRefresh: session != nil ? {
                    await reloadBooklet()
                } : nil
            )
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

    private func reloadBooklet() async {
        guard let session else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if let refreshed = try? await session.fetchBooklet(
            albumId: activeBooklet?.albumId,
            album: activeBooklet?.albumName,
            artist: activeBooklet?.artistName,
            forceRefresh: true
        ) {
            activeBooklet = refreshed
        }
    }
}
