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
    @AppStorage("mapPoster.paper") private var paper: MapPosterLayout.Paper = .a4
    @AppStorage("mapPoster.orientation") private var orientation: MapPosterLayout.Orientation = .landscape
    @AppStorage("mapPoster.grid") private var grid: MapPosterLayout.Grid = .two
    @State private var pdf: Data?
    @State private var shareURL: URL?
    @State private var progress: Int?
    @State private var errorMessage: String?

    private var layout: MapPosterLayout { MapPosterLayout(paper: paper, orientation: orientation, grid: grid) }
    private var area: MapPosterRenderer.Area { MapPosterRenderer.area(covering: visibleRect, layout: layout) }
    private var title: String { "Lagekarte \(mission.title.isEmpty ? "Einsatz" : mission.title)" }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                options
                    .padding(Spacing.l)
                    .background(Surface.canvas)
                Divider()
                result
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                HStack(alignment: .top, spacing: Spacing.l) { pickers }
                VStack(alignment: .leading, spacing: Spacing.m) { pickers }
            }
            .disabled(progress != nil)
            let denominator = layout.scaleDenominator(metersAcross: area.metersAcross)
            Label("\(layout.summary) · Maßstab ca. \(MapPosterLayout.scaleText(denominator))", systemImage: "ruler")
                .font(.headline)
            Text("Ausschnitt wie auf dem Bildschirm, passend zum Format erweitert. Kartengrundlage im Ausdruck: Apple Karten. Jede Seite trägt ihre Kennung (A1 oben links), eine Klebefläche zum Nachbarn, Maßstab und Nordpfeil. Für den richtigen Maßstab in Originalgröße drucken, nicht „An Seite anpassen“.")
                .font(.callout)
                .foregroundStyle(.secondary)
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
        picker("Seiten", selection: $grid, options: MapPosterLayout.Grid.allCases.map { ($0, $0.title) })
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
        let name = ReportFileName.make(template: "Lagekarte \(layout.paper.title) \(layout.grid.rawValue)x\(layout.grid.rawValue)", mission: mission, date: Date())
        shareURL = try? ReportFileName.write(data, named: name)
    }
}
