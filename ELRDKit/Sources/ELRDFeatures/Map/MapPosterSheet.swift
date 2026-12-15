import SwiftUI
import MapKit
import ELRDDomain
import ELRDStore

/// Großausdruck der Lagekarte (Schritt 163, I-145): Papier, Ausrichtung und
/// Seitenzahl wählen, PDF erstellen, ansehen, drucken oder teilen.
struct MapPosterSheet: View {
    let mission: Mission
    /// Sichtbarer Kartenausschnitt beim Öffnen.
    let visibleRect: MKMapRect
    let overlays: [SituationSnapshotRenderer.Overlay]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("mapPoster.paper") private var paper: MapPosterLayout.Paper = .a4
    @AppStorage("mapPoster.orientation") private var orientation: MapPosterLayout.Orientation = .landscape
    @AppStorage("mapPoster.columns") private var columns = 2
    @AppStorage("mapPoster.rows") private var rows = 2
    @State private var pdf: Data?
    @State private var shareURL: URL?
    @State private var progress: Int?
    @State private var errorMessage: String?

    private var grid: MapPosterLayout.Grid { MapPosterLayout.Grid(columns: columns, rows: rows) }
    private var layout: MapPosterLayout { MapPosterLayout(paper: paper, orientation: orientation, grid: grid) }
    private var area: MapPosterRenderer.Area { MapPosterRenderer.area(covering: visibleRect, layout: layout) }
    private var title: String { "Lagekarte \(mission.title.isEmpty ? "Einsatz" : mission.title)" }

    var body: some View {
        NavigationStack {
            Group {
                if horizontalSizeClass == .compact && pdf == nil {
                    // iPhone ohne PDF: Einstellungen und „PDF erstellen“ in einer Spalte zum Scrollen.
                    ScrollView {
                        VStack(spacing: 0) {
                            options.padding(Spacing.l)
                            Divider()
                            result.frame(minHeight: 320)
                        }
                    }
                    .background(Surface.canvas)
                } else {
                    VStack(spacing: 0) {
                        if horizontalSizeClass == .compact {
                            // iPhone mit PDF: Einstellungen scrollbar, die Vorschau behält Platz.
                            ScrollView { options.padding(Spacing.l) }
                                .frame(maxHeight: 300)
                                .background(Surface.canvas)
                        } else {
                            options
                                .padding(Spacing.l)
                                .background(Surface.canvas)
                        }
                        Divider()
                        result
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .navigationTitle("Großausdruck")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }.fontWeight(.bold)
                }
                if let pdf {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if let shareURL {
                            ShareLink(item: shareURL) { Label("Teilen", systemImage: "square.and.arrow.up") }
                        }
                        Button {
                            ReportPrinting.print(pdf, jobName: title)
                        } label: {
                            Label("Drucken", systemImage: "printer")
                        }
                    }
                }
            }
            .onChange(of: layout) { _, _ in reset() }
            .task {
                // Nur für CI-Bildschirmfotos: gleich erstellen.
                if AppLaunchOptions.current.demoScreen == .mapPoster, pdf == nil { await create() }
            }
        }
    }

    // MARK: Teile

    private var options: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Spacing.xl) {
                    VStack(alignment: .leading, spacing: Spacing.m) { pickers }
                    pagePicker
                }
                VStack(alignment: .leading, spacing: Spacing.m) {
                    pickers
                    pagePicker
                }
            }
            .disabled(progress != nil)
            let denominator = layout.scaleDenominator(metersAcross: area.metersAcross)
            Label("\(layout.summary) · Maßstab ca. \(MapPosterLayout.scaleText(denominator))", systemImage: "ruler")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text("Ausschnitt wie auf dem Bildschirm, passend zum Format erweitert. Kartengrundlage im Ausdruck: Apple Karten. Jede Seite trägt ihre Kennung (A1 oben links), eine Klebefläche zum Nachbarn, Maßstab und Nordpfeil. Für den richtigen Maßstab in Originalgröße drucken, nicht „An Seite anpassen“.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(StatusText.warning)
            }
        }
    }

    @ViewBuilder
    private var pickers: some View {
        picker("Papier", selection: $paper, options: MapPosterLayout.Paper.allCases.map { ($0, $0.title) })
        picker("Ausrichtung", selection: $orientation, options: MapPosterLayout.Orientation.allCases.map { ($0, $0.title) })
    }

    /// Schritt 169: Seiten nebeneinander × untereinander frei wählen (1–5 je Richtung).
    private var pagePicker: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Seiten – Feld antippen: so viele nebeneinander und untereinander")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PosterGridPicker(columns: $columns, rows: $rows, orientation: orientation)
        }
    }

    private func picker<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [(Value, String)]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            SegmentedChoice(options: options, selection: selection)
        }
        .frame(minWidth: 200, alignment: .leading)
    }

    @ViewBuilder
    private var result: some View {
        if let pdf {
            PDFPreview(data: pdf)
        } else if let progress {
            VStack(spacing: Spacing.m) {
                ProgressView(value: Double(progress), total: Double(layout.pageCount))
                    .frame(maxWidth: 320)
                Text(progress < layout.pageCount ? "Seite \(progress + 1) von \(layout.pageCount) wird erstellt …" : "PDF wird zusammengestellt …")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .padding(Spacing.xl)
        } else {
            EmptyStateView(
                systemImage: "square.grid.2x2",
                title: "Plan aus \(layout.pageCount) Seiten",
                message: "Erstellt je Seite ein eigenes, scharfes Kartenbild mit allen eingeblendeten Abschnitten, Zeichen und Formen.",
                actionTitle: "PDF erstellen"
            ) {
                Task { await create() }
            }
        }
    }

    // MARK: Aktionen

    private func reset() {
        pdf = nil
        shareURL = nil
        errorMessage = nil
    }

    private func create() async {
        guard progress == nil else { return }
        reset()
        guard area.width > 0, area.height > 0 else {
            errorMessage = "Die Karte ist noch nicht bereit. Blatt schließen und erneut öffnen."
            return
        }
        progress = 0
        let request = MapPosterRenderer.Request(layout: layout, area: area, overlays: overlays, title: title, createdAt: Date())
        let data = await MapPosterRenderer.render(request) { progress = $0 }
        progress = nil
        guard let data else {
            errorMessage = "Das Kartenbild ließ sich nicht erzeugen. Ohne Internet fehlen Apple-Karten-Kacheln – später erneut versuchen."
            return
        }
        pdf = data
        let name = ReportFileName.make(template: "Lagekarte \(layout.paper.title) \(layout.grid.columns)x\(layout.grid.rows)", mission: mission, date: Date())
        shareURL = try? ReportFileName.write(data, named: name)
    }
}

/// Raster zum Antippen (wie „Tabelle einfügen“): Feld in Spalte 3, Zeile 2 wählt
/// 3 Seiten nebeneinander und 2 untereinander. Felder in Seitenform (hoch/quer).
struct PosterGridPicker: View {
    @Binding var columns: Int
    @Binding var rows: Int
    let orientation: MapPosterLayout.Orientation

    private let maximum = MapPosterLayout.Grid.maximum

    var body: some View {
        let selected = MapPosterLayout.Grid(columns: columns, rows: rows)
        let cellWidth: CGFloat = orientation == .landscape ? 58 : 44
        let cellHeight: CGFloat = orientation == .landscape ? 44 : 58
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Spacing.l) {
                cells(selected, width: cellWidth, height: cellHeight)
                summary(selected)
            }
            VStack(alignment: .leading, spacing: Spacing.m) {
                cells(selected, width: cellWidth, height: cellHeight)
                summary(selected)
            }
        }
    }

    private func cells(_ selected: MapPosterLayout.Grid, width cellWidth: CGFloat, height cellHeight: CGFloat) -> some View {
        Grid(horizontalSpacing: Spacing.xs, verticalSpacing: Spacing.xs) {
            ForEach(1...maximum, id: \.self) { row in
                GridRow {
                    ForEach(1...maximum, id: \.self) { column in
                        let isOn = column <= selected.columns && row <= selected.rows
                        Button {
                            columns = column
                            rows = row
                            Haptics.tap()
                        } label: {
                            RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                .fill(isOn ? AnyShapeStyle(ActionFill.selected) : AnyShapeStyle(Surface.card))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                        .strokeBorder(isOn ? Color.clear : Color.secondary.opacity(0.4), lineWidth: 1)
                                }
                                .overlay {
                                    if isOn {
                                        Text(MapPosterLayout.label(row: row - 1, column: column - 1))
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: cellWidth, height: cellHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(column) nebeneinander, \(row) untereinander")
                        .accessibilityAddTraits(column == selected.columns && row == selected.rows ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func summary(_ selected: MapPosterLayout.Grid) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(selected.title)
                .font(.title.weight(.heavy).monospacedDigit())
            Text(selected.pageCount == 1 ? "1 Seite" : "\(selected.pageCount) Seiten")
                .font(.headline)
                .foregroundStyle(.secondary)
            if selected.pageCount > 9 {
                Text("Dauert etwas länger")
                    .font(.subheadline)
                    .foregroundStyle(StatusText.warning)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
