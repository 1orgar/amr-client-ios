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
/// or presented inside a modal sheet, supporting both native PDFKit documents and Roon-style interactive editorial credits.
public struct BookletContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    public let booklet: BookletInfo?
    public var transport: (any AMRTransportProtocol)?
    public var session: AMRSessionStore?
    public var isLoading: Bool
    public var headerTitle: String?
    public var topInset: CGFloat
    public var onRefresh: (() async -> Void)?
    public var onNavigateToSearch: ((String) -> Void)?
    public var onTrackPlayed: (() -> Void)?

    private enum DisplayMode: String, CaseIterable {
        case editorial
        case pdf
    }

    private enum CreditKind {
        case person
        case studio
        case label
        case sample
    }

    private struct AggregatedCreditChip: Identifiable {
        let id: String
        let name: String
        let rolesText: String?
        let query: String
        let kind: CreditKind
    }

    private struct BookletCreditSearchQuery: Identifiable {
        let id = UUID()
        let query: String
    }

    @State private var displayMode: DisplayMode = .editorial
    @State private var loadedPDFDocument: PDFDocument?
    @State private var isLoadingPDF = false
    @State private var selectedCreditArtist: ArtistInfo?
    @State private var creditSearchDestination: BookletCreditSearchQuery?
    @State private var pendingCreditSearchQuery: String?

    public init(
        booklet: BookletInfo?,
        transport: (any AMRTransportProtocol)? = nil,
        session: AMRSessionStore? = nil,
        isLoading: Bool = false,
        headerTitle: String? = nil,
        topInset: CGFloat = 0,
        onRefresh: (() async -> Void)? = nil,
        onNavigateToSearch: ((String) -> Void)? = nil,
        onTrackPlayed: (() -> Void)? = nil
    ) {
        self.booklet = booklet
        self.transport = transport ?? session?.currentTransport
        self.session = session
        self.isLoading = isLoading
        self.headerTitle = headerTitle
        self.topInset = topInset
        self.onRefresh = onRefresh
        self.onNavigateToSearch = onNavigateToSearch
        self.onTrackPlayed = onTrackPlayed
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

                    if (displayMode == .pdf && booklet.hasPDFDocument)
                        || (booklet.hasPDFDocument && !booklet.hasEditorialContent && booklet.pages.isEmpty) {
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
        .task(id: "\(booklet?.id ?? "")|\(booklet?.pdfURL ?? "")") {
            loadedPDFDocument = nil
            if booklet?.isOriginalPDF == true && booklet?.hasPDFDocument == true && booklet?.pages.isEmpty == true {
                displayMode = .pdf
            } else {
                displayMode = .editorial
            }
            guard let pdfPath = booklet?.pdfURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !pdfPath.isEmpty else { return }
            isLoadingPDF = true
            defer { isLoadingPDF = false }
            let rawData: Data?
            if let transport, let fetched = try? await transport.fetchHTTPData(pathAndQuery: pdfPath) {
                rawData = fetched
            } else if let directURL = URL(string: pdfPath),
                      let (fetched, _) = try? await URLSession.shared.data(from: directURL) {
                rawData = fetched
            } else {
                rawData = nil
            }
            guard !Task.isCancelled, let rawData else { return }
            loadedPDFDocument = PDFDocument(data: rawData)
        }
        .sheet(item: $selectedCreditArtist, onDismiss: {
            if let q = pendingCreditSearchQuery {
                pendingCreditSearchQuery = nil
                openSearchQuery(q)
            }
        }) { artist in
            if let session {
                NavigationStack {
                    ArtistDetailView(
                        session: session,
                        artist: artist,
                        initialSource: "catalog",
                        fallbackToSearchOnEmpty: true,
                        onFallbackToSearch: { fallbackQuery in
                            pendingCreditSearchQuery = fallbackQuery
                            selectedCreditArtist = nil
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                selectedCreditArtist = nil
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(AMRLocalization.string("booklet.back", en: "Booklet", ru: "Буклет"))
                                }
                            }
                        }
                    }
                }
                .environment(\.openInlineBooklet, nil)
                .amrModalToastOverlay(session: session)
            }
        }
        .sheet(item: $creditSearchDestination) { item in
            if let session {
                NavigationStack {
                    BookletCreditSearchHostView(
                        session: session,
                        initialQuery: item.query,
                        onDismiss: {
                            creditSearchDestination = nil
                        }
                    )
                }
                .environment(\.openInlineBooklet, nil)
                .amrModalToastOverlay(session: session)
            }
        }
    }

    private func openSearchQuery(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if let onNavigateToSearch {
            onNavigateToSearch(cleaned)
        } else if session != nil {
            creditSearchDestination = BookletCreditSearchQuery(query: cleaned)
        }
    }

    private static func isGenericArtistName(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return true }
        let lower = trimmed.lowercased()
        return lower == "various artists"
            || lower == "apple music"
            || lower == "разные артисты"
            || lower == "разные исполнители"
    }

    private func handleCreditTap(query: String, kind: CreditKind) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, session != nil else { return }
        HapticsManager.tap()
        if kind == .person && !Self.isGenericArtistName(trimmed) {
            selectedCreditArtist = ArtistInfo(name: trimmed)
        } else if kind == .label {
            openSearchQuery(Self.cleanLabelOrStudioQuery(trimmed))
        } else {
            openSearchQuery(trimmed)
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
                    Text(verbatim: "APPLE DIGITAL MASTER")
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
                    Button {
                        handleCreditTap(query: edition, kind: .label)
                    } label: {
                        Text(verbatim: edition.uppercased())
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(session != nil ? OLEDTheme.cyanICE : OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .disabled(session == nil)
                }
            }
            .padding(.bottom, 4)

            Text(booklet.albumName ?? AMRLocalization.string("booklet.digital", en: "Digital Booklet", ru: "Цифровой буклет"))
                .font(.system(size: isWide ? 28 : 22, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)
            if let artist = booklet.artistName?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty {
                if Self.isGenericArtistName(artist) || session == nil {
                    Text(verbatim: artist)
                        .font(.system(size: isWide ? 18 : 15, weight: .semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)
                } else {
                    Button {
                        handleCreditTap(query: artist, kind: .person)
                    } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: artist)
                                .font(.system(size: isWide ? 18 : 15, weight: .semibold))
                                .foregroundStyle(OLEDTheme.crimsonLive)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(OLEDTheme.crimsonLive.opacity(0.75))
                        }
                    }
                    .buttonStyle(.plain)
                }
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
            VStack(alignment: .leading, spacing: 8) {
                PDFKitDocumentView(document: doc)
                    .frame(minHeight: isWide ? 640 : 480)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                    )

                if doc.pageCount > 1 {
                    Text(
                        AMRLocalization.format(
                            "booklet.pdf_swipe_hint",
                            en: "Swipe left or right to flip through %d PDF pages.",
                            ru: "Листайте влево и вправо для просмотра %d стр. PDF.",
                            doc.pageCount
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.tertiaryText)
                }
            }

            studioCreditsMatrixCard(for: booklet)
        } else {
            Text(AMRLocalization.string("booklet.pdf_unavailable", en: "PDF file could not be loaded.", ru: "Не удалось загрузить файл PDF."))
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.secondaryText)
        }
    }

    @ViewBuilder
    private func editorialAndPagesSection(_ booklet: BookletInfo) -> some View {
        if let editorial = booklet.editorial,
           (editorial.headline != nil || editorial.summary != nil || editorial.linerNotes != nil || editorial.creditsMarkdown != nil || editorial.copyright != nil) {
            VStack(alignment: .leading, spacing: 8) {
                if let headline = editorial.headline {
                    Text(verbatim: headline)
                        .font(.headline)
                        .foregroundStyle(OLEDTheme.cyanICE)
                }
                if let summary = editorial.summary, !summary.isEmpty {
                    Text(verbatim: summary)
                        .font(.subheadline)
                        .foregroundStyle(OLEDTheme.primaryText.opacity(0.88))
                }
                if let liner = editorial.linerNotes,
                   !liner.isEmpty,
                   liner != editorial.summary {
                    Text(verbatim: liner)
                        .font(.subheadline)
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
                if let creditsMD = editorial.creditsMarkdown, !creditsMD.isEmpty {
                    Text(verbatim: creditsMD)
                        .font(.caption)
                        .foregroundStyle(OLEDTheme.secondaryText)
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

        if !booklet.pages.isEmpty && (booklet.isOriginalPDF || booklet.editorial == nil) {
            ForEach(booklet.pages) { page in
                VStack(alignment: .leading, spacing: 8) {
                    if let imageURL = page.imageURL, !imageURL.isEmpty {
                        ArtworkImageView(
                            artworkPath: imageURL,
                            transport: transport,
                            cornerRadius: 10,
                            fallbackSymbol: "book.pages",
                            maxPixelSize: 1800,
                            contentMode: .fit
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

        studioCreditsMatrixCard(for: booklet)

        if !booklet.trackCredits.isEmpty {
            Text(AMRLocalization.string("booklet.credits", en: "Session & Studio Credits", ru: "Студийные кредиты записи"))
                .font(.headline)
                .foregroundStyle(OLEDTheme.primaryText)

            VStack(spacing: 0) {
                ForEach(Array(booklet.trackCredits.enumerated()), id: \.element.id) { idx, credit in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                guard let session else { return }
                                HapticsManager.transportAction()
                                let stub = AlbumInfo(
                                    id: booklet.albumId ?? "",
                                    name: booklet.albumName ?? "",
                                    artist: booklet.artistName ?? ""
                                )
                                let trackNum = credit.trackNumber ?? (idx + 1)
                                Task {
                                    await session.playAlbum(stub, trackIndex: trackNum, shuffle: false)
                                }
                                onTrackPlayed?()
                            } label: {
                                HStack(spacing: 6) {
                                    if session != nil {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(OLEDTheme.crimsonLive)
                                    }
                                    Text(verbatim: "\(credit.trackNumber.map { String(format: "%02d  ", $0) } ?? "")\(credit.title)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(session == nil)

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
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.composers", en: "Written by", ru: "Авторы"),
                                values: credit.composers.flatMap { Self.splitComposers($0) },
                                kind: .person
                            )
                        }
                        if !credit.vocals.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.vocals", en: "Vocals", ru: "Вокал"),
                                values: credit.vocals,
                                kind: .person
                            )
                        }
                        if !credit.instruments.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.instruments", en: "Instruments", ru: "Инструменты"),
                                values: credit.instruments,
                                kind: .person
                            )
                        } else if !credit.performers.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.performers", en: "Performers", ru: "Исполнители"),
                                values: credit.performers,
                                kind: .person
                            )
                        }
                        if !credit.producers.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.producers_lbl", en: "Producers", ru: "Продюсеры"),
                                values: credit.producers,
                                kind: .person
                            )
                        }
                        if !credit.studios.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.studios", en: "Studios & Engineering", ru: "Студия и сведение"),
                                values: credit.studios,
                                kind: .studio
                            )
                        } else if !credit.engineers.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.engineers", en: "Engineering", ru: "Инженеры"),
                                values: credit.engineers,
                                kind: .person
                            )
                        }
                        if !credit.samples.isEmpty {
                            interactiveCreditRow(
                                label: AMRLocalization.string("booklet.samples", en: "Samples", ru: "Сэмплы"),
                                values: credit.samples,
                                kind: .sample
                            )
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

    @ViewBuilder
    private func studioCreditsMatrixCard(for booklet: BookletInfo) -> some View {
        let production = aggregateChips(
            rawEntries: booklet.trackCredits.flatMap { $0.producers + $0.engineers },
            kind: .person
        )
        let writers = aggregateChips(
            rawEntries: booklet.trackCredits.flatMap { $0.composers.flatMap { Self.splitComposers($0) } },
            kind: .person
        )
        let musicians = aggregateChips(
            rawEntries: booklet.trackCredits.flatMap { $0.vocals + $0.instruments + $0.performers },
            kind: .person
        )
        let studiosAndLabel: [AggregatedCreditChip] = {
            var list = aggregateChips(rawEntries: booklet.trackCredits.flatMap { $0.studios }, kind: .studio)
            if let label = booklet.editorial?.recordLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
                let cleaned = Self.cleanLabelOrStudioQuery(label)
                if !cleaned.isEmpty && !list.contains(where: { $0.name.caseInsensitiveCompare(cleaned) == .orderedSame }) {
                    list.append(AggregatedCreditChip(
                        id: "label:\(cleaned.lowercased())",
                        name: cleaned,
                        rolesText: AMRLocalization.string("booklet.role.label", en: "Label", ru: "Лейбл"),
                        query: cleaned,
                        kind: .label
                    ))
                }
            }
            return list
        }()

        if !production.isEmpty || !writers.isEmpty || !musicians.isEmpty || !studiosAndLabel.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        AMRLocalization.string(
                            "booklet.matrix.title",
                            en: "ALBUM CREDITS & STUDIO PERSONNEL",
                            ru: "УЧАСТНИКИ ЗАПИСИ И СТУДИЙНАЯ КОМАНДА"
                        )
                    )
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(OLEDTheme.cyanICE)

                    Text(
                        AMRLocalization.string(
                            "booklet.matrix.hint",
                            en: "Tap any contributor, studio, or label to explore their works",
                            ru: "Нажмите на участника, студию или лейбл для перехода к работам"
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
                }

                if !production.isEmpty {
                    creditMatrixGroup(
                        title: AMRLocalization.string("booklet.matrix.prod", en: "PRODUCTION, RECORDING & MASTERING", ru: "ПРОДЮСИРОВАНИЕ, ЗАПИСЬ И МАСТЕРИНГ"),
                        chips: production
                    )
                }
                if !writers.isEmpty {
                    creditMatrixGroup(
                        title: AMRLocalization.string("booklet.matrix.writers", en: "WRITERS & COMPOSERS", ru: "АВТОРЫ И КОМПОЗИТОРЫ"),
                        chips: writers
                    )
                }
                if !musicians.isEmpty {
                    creditMatrixGroup(
                        title: AMRLocalization.string("booklet.matrix.musicians", en: "MUSICIANS & VOCALS", ru: "МУЗЫКАНТЫ И ВОКАЛ"),
                        chips: musicians
                    )
                }
                if !studiosAndLabel.isEmpty {
                    creditMatrixGroup(
                        title: AMRLocalization.string("booklet.matrix.studios", en: "STUDIOS & RECORD LABEL", ru: "СТУДИИ И ЛЕЙБЛ"),
                        chips: studiosAndLabel
                    )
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
    }

    private func creditMatrixGroup(title: String, chips: [AggregatedCreditChip]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(OLEDTheme.secondaryText)

            WrappingPillsLayout(spacing: 6) {
                ForEach(chips) { chip in
                    creditChipButton(name: chip.name, role: chip.rolesText, query: chip.query, kind: chip.kind)
                }
            }
        }
    }

    private func interactiveCreditRow(label: String, values: [String], kind: CreditKind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(OLEDTheme.tertiaryText)

            WrappingPillsLayout(spacing: 5) {
                ForEach(Array(values.prefix(16).enumerated()), id: \.offset) { _, raw in
                    let parsed = Self.parseCreditEntry(raw)
                    creditChipButton(name: parsed.name, role: parsed.role, query: parsed.name, kind: kind)
                }
            }
        }
    }

    private func creditChipButton(name: String, role: String?, query: String, kind: CreditKind) -> some View {
        let isStudioTint = (kind == .studio || kind == .label)
        let fgColor: Color = isStudioTint ? OLEDTheme.cyanICE : OLEDTheme.primaryText
        let bgColor: Color = isStudioTint ? OLEDTheme.cyanICE.opacity(0.11) : Color.white.opacity(0.07)
        let borderColor: Color = isStudioTint ? OLEDTheme.cyanICE.opacity(0.28) : Color.white.opacity(0.12)

        return Button {
            handleCreditTap(query: query, kind: kind)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(fgColor)
                if let role, !role.isEmpty {
                    Text(verbatim: "(\(role))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(bgColor, in: Capsule())
            .overlay(Capsule().stroke(borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(session == nil)
    }

    private func aggregateChips(rawEntries: [String], kind: CreditKind) -> [AggregatedCreditChip] {
        var orderedKeys: [String] = []
        var namesByKey: [String: String] = [:]
        var rolesByKey: [String: [String]] = [:]

        for raw in rawEntries {
            let parsed = Self.parseCreditEntry(raw)
            let cleanName = kind == .studio ? Self.cleanLabelOrStudioQuery(parsed.name) : parsed.name
            guard !cleanName.isEmpty else { continue }
            let key = cleanName.lowercased()
            if namesByKey[key] == nil {
                guard orderedKeys.count < 36 else { continue }
                orderedKeys.append(key)
                namesByKey[key] = cleanName
                rolesByKey[key] = []
            }
            if let r = parsed.role, !r.isEmpty {
                var existing = rolesByKey[key] ?? []
                if existing.count < 3 && !existing.contains(where: { $0.caseInsensitiveCompare(r) == .orderedSame }) {
                    existing.append(r)
                    rolesByKey[key] = existing
                }
            }
        }

        return orderedKeys.map { key in
            let displayName = namesByKey[key] ?? key
            let roles = rolesByKey[key] ?? []
            return AggregatedCreditChip(
                id: "\(kind):\(key)",
                name: displayName,
                rolesText: roles.isEmpty ? nil : roles.joined(separator: ", "),
                query: displayName,
                kind: kind
            )
        }
    }

    private static func parseCreditEntry(_ raw: String) -> (name: String, role: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", nil) }
        if let open = trimmed.firstIndex(of: "("), let close = trimmed.lastIndex(of: ")"), open < close {
            let name = trimmed[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            let role = trimmed[trimmed.index(after: open)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                return (String(name), role.isEmpty ? nil : String(role))
            }
        }
        for sep in ["—", "–", ":"] {
            if let range = trimmed.range(of: sep) {
                let left = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                let right = trimmed[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty {
                    return (String(left), right.isEmpty ? nil : String(right))
                }
            }
        }
        return (trimmed, nil)
    }

    private static func splitComposers(_ raw: String) -> [String] {
        let normalized = raw.replacingOccurrences(
            of: #"(?i)(?:[,;/&]|\s+(?:and|и)\s+)"#,
            with: "\u{001F}",
            options: .regularExpression
        )
        return normalized
            .components(separatedBy: "\u{001F}")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func cleanLabelOrStudioQuery(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "℗", with: "")
            .replacingOccurrences(of: "©", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let yearPrefix = s.range(of: #"^\d{4}\s+"#, options: .regularExpression) {
            s.removeSubrange(yearPrefix)
        }
        for boilerplate in ["under exclusive license", "all rights reserved", "a division of"] {
            if let range = s.range(of: boilerplate, options: .caseInsensitive) {
                s = String(s[..<range.lowerBound]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            }
        }
        for suffix in [", Inc.", " Inc.", ", LLC", " LLC", ", Ltd.", " Ltd.", ", Corp.", " Corp."] {
            if s.lowercased().hasSuffix(suffix.lowercased()) {
                s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct PDFKitDocumentView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .horizontal
        view.usePageViewController(true, withViewOptions: nil)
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
    public var session: AMRSessionStore?
    public let onClose: () -> Void

    public init(
        booklet: BookletInfo?,
        transport: (any AMRTransportProtocol)? = nil,
        session: AMRSessionStore? = nil,
        onClose: @escaping () -> Void
    ) {
        self.booklet = booklet
        self.transport = transport ?? session?.currentTransport
        self.session = session
        self.onClose = onClose
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            BookletContentView(
                booklet: booklet,
                transport: transport,
                session: session,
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
        let stack = NavigationStack {
            BookletContentView(
                booklet: activeBooklet,
                transport: transport,
                session: session,
                isLoading: isRefreshing,
                onRefresh: session != nil ? {
                    await reloadBooklet()
                } : nil,
                onTrackPlayed: {
                    dismiss()
                }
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
        if let session {
            stack.amrModalToastOverlay(session: session)
        } else {
            stack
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

private struct BookletCreditSearchHostView: View {
    @Bindable var session: AMRSessionStore
    let initialQuery: String
    let onDismiss: () -> Void
    @State private var searchText: String
    @State private var bridgeFromQuery: String = ""

    init(session: AMRSessionStore, initialQuery: String, onDismiss: @escaping () -> Void) {
        self.session = session
        self.initialQuery = initialQuery
        self.onDismiss = onDismiss
        self._searchText = State(initialValue: initialQuery)
    }

    private var showsBookletBackLabel: Bool {
        let current = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let origin = initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return !current.isEmpty && current.caseInsensitiveCompare(origin) == .orderedSame
    }

    var body: some View {
        SearchAndAIContentView(
            session: session,
            searchText: $searchText,
            bridgeFromQuery: $bridgeFromQuery,
            initialQuery: initialQuery,
            isDesktopSplit: false
        )
        .toolbar {
            if showsBookletBackLabel {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        onDismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                            Text(AMRLocalization.string("booklet.back", en: "Booklet", ru: "Буклет"))
                        }
                    }
                }
            } else {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                        onDismiss()
                    }
                }
            }
        }
    }
}
