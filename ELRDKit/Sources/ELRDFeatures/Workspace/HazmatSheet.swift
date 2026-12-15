import SwiftUI
import Observation
import UIKit
import VisionKit
import ELRDDomain
import ELRDPersistence
import ELRDStore

// MARK: - Gefahrgut nachschlagen (Schritt 168, I-246, E150)

/// Eigene Stoffliste aus einer CSV-Datei, nur auf diesem Gerät (Gerätedokument).
@MainActor
@Observable
final class HazmatLibrary {
    private struct Stored: Codable {
        var substances: [HazmatSubstance]
        var importedAt: Date
    }

    @ObservationIgnored private let repository: (any DocumentRepository)?
    private(set) var custom: [HazmatSubstance] = []
    private(set) var importedAt: Date?

    private static let key = DocumentKey(rawValue: "hazmat/customList")

    init(repository: (any DocumentRepository)?) {
        self.repository = repository
        if let stored = try? repository?.document(Stored.self, key: Self.key) {
            custom = stored.substances
            importedAt = stored.importedAt
        }
    }

    func catalog(_ settings: HazmatSettings) -> HazmatCatalog {
        HazmatCatalog.combined(custom: custom, replacesCore: settings.customListReplacesCore && !custom.isEmpty)
    }

    /// Liest die Datei (UTF-8, sonst Windows-1252 wie aus Excel) und ersetzt die eigene Liste.
    func importFile(_ url: URL) throws -> HazmatCatalog.ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
            throw CommandError.invalid("Die Datei ist keine Textdatei.")
        }
        let result = HazmatCatalog.parseCSV(text)
        guard !result.substances.isEmpty else {
            throw CommandError.invalid("In der Datei wurde kein Stoff erkannt. Erwartet: Kopfzeile mit UN und Name, oder UN;Name;Gefahrnummer;Klasse;Hinweis")
        }
        let now = Date()
        try repository?.saveDocument(Stored(substances: result.substances, importedAt: now), key: Self.key, at: now)
        custom = result.substances
        importedAt = now
        return result
    }

    func clear() {
        try? repository?.deleteDocument(key: Self.key)
        custom = []
        importedAt = nil
    }
}

/// Blatt „Gefahrgut“: Warntafel eingeben oder scannen, Stoff und Gefahren sehen,
/// Erst-Absperrung als Kreise und Tagebucheintrag übernehmen.
struct HazmatSheet: View {
    let store: MissionStore
    let settings: HazmatSettings

    @Environment(\.dismiss) private var dismiss
    @Environment(HazmatLibrary.self) private var library: HazmatLibrary?
    @State private var hazardText = AppLaunchOptions.current.demoScreen == .hazmat ? "33" : ""
    @State private var unText = AppLaunchOptions.current.demoScreen == .hazmat ? "1203" : ""
    @State private var scanning = false
    @State private var drawsCircles = true
    @State private var addsToHazards = true
    @State private var errorMessage: String?

    private var catalog: HazmatCatalog {
        library?.catalog(settings) ?? HazmatCatalog.combined(custom: [], replacesCore: false)
    }

    private var assessment: HazmatAssessment {
        HazmatAssessment(
            unNumber: HazmatSubstance.parseUN(unText),
            hazardNumber: HazardNumber(hazardText),
            catalog: catalog,
            settings: settings
        )
    }

    private var center: GeoCoordinate? { store.state.mission.coordinate }
    private var canEdit: Bool { !store.state.mission.isClosed && store.isEnabled(.missionEditing) }

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        let assessment = assessment
        NavigationStack {
            Form {
                plateSection
                resultSection(assessment)
                distanceSection(assessment)
                Section {
                    ForEach(assessment.advice, id: \.self) { line in
                        Text(line).fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("Hinweise für den Rettungsdienst")
                }
                if canEdit { applySection }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle.fill").foregroundStyle(StatusText.warning) }
                }
            }
            .navigationTitle("Gefahrgut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                if canEdit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Übernehmen") { apply(assessment) }.fontWeight(.bold)
                    }
                }
            }
        }
    }

    // MARK: Warntafel

    private var plateSection: some View {
        Section {
            if scanning {
                HazardPlateScannerView { hazard, un in
                    if let hazard { hazardText = hazard.description }
                    unText = HazmatSubstance.digits(un)
                    scanning = false
                    Haptics.success()
                }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .accessibilityLabel("Kamera: Warntafel ins Bild halten")
                Button("Scannen beenden", role: .cancel) { scanning = false }
                    .frame(minHeight: TouchTarget.minimum)
            } else {
                HStack {
                    Spacer()
                    WarningPlateEditor(hazardText: $hazardText, unText: $unText)
                    Spacer()
                }
                .padding(.vertical, Spacing.s)
                if scannerAvailable {
                    Button {
                        errorMessage = nil
                        scanning = true
                    } label: {
                        Label("Warntafel scannen", systemImage: "camera.viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: TouchTarget.comfortable)
                    }
                }
                NavigationLink {
                    HazmatSearchView(catalog: catalog) { substance in
                        unText = HazmatSubstance.digits(substance.unNumber)
                        if substance.hazardNumbers.count == 1 { hazardText = substance.hazardNumbers[0] }
                    }
                } label: {
                    Label("Stoff in der Liste suchen", systemImage: "magnifyingglass")
                        .frame(minHeight: TouchTarget.minimum)
                }
            }
        } header: {
            Text("Warntafel")
        } footer: {
            Text("Oben die Gefahrnummer (z. B. 33, X423), unten die UN-Nummer (4 Ziffern). Leer lassen, wenn der Stoff unbekannt ist.")
        }
    }

    // MARK: Ergebnis

    private func resultSection(_ assessment: HazmatAssessment) -> some View {
        Section {
            Text(assessment.title).font(.title3.weight(.bold))
            if let number = assessment.hazardNumber {
                LabeledContent("Gefahrnummer \(number.description)") {
                    Text(number.meaning).multilineTextAlignment(.trailing)
                }
            }
            if let substance = assessment.substance {
                // Schritt 170: alle Angaben der Stoffliste.
                if let note = substance.note {
                    Label {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Hinweis für Einsatzkräfte").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(note).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(StatusText.warning)
                    }
                    .padding(.vertical, Spacing.xxs)
                }
                if !substance.adrClass.isEmpty {
                    detailRow("Klasse", HazmatAssessment.classText(substance.adrClass))
                }
                if let subsidiary = substance.subsidiaryHazard {
                    detailRow("Nebengefahr", HazmatClass.split(subsidiary).map(HazmatAssessment.classText).joined(separator: ", "))
                }
                if let labels = substance.labels, !labels.isEmpty {
                    LabeledContent("Gefahrzettel") {
                        HStack(spacing: Spacing.xs) {
                            ForEach(labels, id: \.self) { label in
                                Text(label)
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .padding(.horizontal, Spacing.s)
                                    .padding(.vertical, Spacing.xxs)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                            .strokeBorder(Color.primary, lineWidth: 1.5)
                                    }
                                    .accessibilityLabel("Gefahrzettel \(label), \(HazmatClass.title(label) ?? "")")
                            }
                        }
                    }
                    .frame(minHeight: TouchTarget.minimum)
                }
                if let group = substance.packingGroup {
                    detailRow("Verpackungsgruppe", HazmatClass.packingGroupText(group))
                }
                if let unreadable = substance.unreadableHazardNumber {
                    detailRow("Gefahrnummer laut Liste", "„\(unreadable)“ – keine gültige Nummer, Tafel prüfen")
                }
                if let entered = HazardNumber(hazardText), !substance.hazardNumbers.isEmpty,
                   !substance.hazardNumbers.contains(entered.description) {
                    Label("Laut Liste üblich: \(substance.hazardNumbers.joined(separator: " oder ")) – Tafel prüfen.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(StatusText.warning)
                }
            } else if let un = assessment.unNumber, !HazmatSubstance.isExplosive(un: un) {
                Text("Nicht in der Stoffliste. Name über die Feuerwehr bzw. das Beförderungspapier klären.")
                    .foregroundStyle(.secondary)
            }
            if !hazardText.isEmpty && HazardNumber(hazardText) == nil {
                Label("„\(hazardText)“ ist keine gültige Gefahrnummer.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(StatusText.warning)
            }
            if !unText.isEmpty && HazmatSubstance.parseUN(unText) == nil {
                Label("Die UN-Nummer hat vier Ziffern.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(StatusText.warning)
            }
        } header: {
            Text("Stoff")
        }
    }

    /// Zeile „Titel … Wert“, bricht auf schmalen Bildschirmen um.
    private func detailRow(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            LabeledContent(title) { Text(value).multilineTextAlignment(.trailing) }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value)
            }
        }
        .frame(minHeight: TouchTarget.minimum)
    }

    private func distanceSection(_ assessment: HazmatAssessment) -> some View {
        Section {
            distanceRow("Gefahrenbereich", meters: assessment.dangerZoneMeters, color: Color(RecordHazmat.dangerZoneColor))
            distanceRow("Absperrbereich", meters: assessment.cordonMeters, color: Color(RecordHazmat.cordonColor))
            if !assessment.escalations.isEmpty {
                Label("Erhöht: \(assessment.escalations.map(\.reason).joined(separator: ", "))", systemImage: "exclamationmark.octagon.fill")
                    .foregroundStyle(StatusText.critical)
            }
        } header: {
            Text("Erstabsperrung (Vorschlag)")
        } footer: {
            Text("Vorschlag nach FwDV 500 bis zur Festlegung durch die Feuerwehr. Werte unter Einstellungen › Einsatzhilfen › Gefahrgut.")
        }
    }

    private func distanceRow(_ title: String, meters: Int, color: Color) -> some View {
        LabeledContent {
            Text("\(meters) m").font(.title3.weight(.bold).monospacedDigit())
        } label: {
            Label {
                Text(title)
            } icon: {
                Circle().strokeBorder(color, lineWidth: 3).frame(width: 20, height: 20)
            }
        }
        .frame(minHeight: TouchTarget.minimum)
    }

    private var applySection: some View {
        Section {
            Toggle("Kreise auf der Lagekarte um den Einsatzort", isOn: $drawsCircles)
                .disabled(center == nil)
                .frame(minHeight: TouchTarget.minimum)
            Toggle("In die Gefahren der Lagemeldung", isOn: $addsToHazards)
                .frame(minHeight: TouchTarget.minimum)
        } header: {
            Text("Übernehmen")
        } footer: {
            Text(center == nil
                 ? "Ohne Einsatzort auf der Karte entstehen keine Kreise. Ein Tagebucheintrag entsteht immer."
                 : "Die Kreise lassen sich auf der Lagekarte verschieben und in der Größe ändern. Ein Tagebucheintrag entsteht immer.")
        }
    }

    private func apply(_ assessment: HazmatAssessment) {
        do {
            try store.perform(RecordHazmat(assessment, center: drawsCircles ? center : nil, addsToHazards: addsToHazards))
            Haptics.success()
            dismiss()
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}

/// Nachgebildete orangefarbene Warntafel mit zwei Eingabefeldern.
struct WarningPlateEditor: View {
    @Binding var hazardText: String
    @Binding var unText: String

    /// Warntafel-Orange (RAL 2011) mit schwarzer Schrift – hell und dunkel gleich, wie die echte Tafel.
    static let plateColor = Color(red: 0.93, green: 0.45, blue: 0.0)

    var body: some View {
        VStack(spacing: 0) {
            field("Gefahrnummer", text: $hazardText, keyboard: .asciiCapable, placeholder: "33")
            Rectangle().fill(Color.black).frame(height: 4)
            field("UN-Nummer", text: $unText, keyboard: .numberPad, placeholder: "1203")
        }
        .frame(width: 240)
        .background(Self.plateColor, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Color.black, lineWidth: 4)
        }
        .environment(\.colorScheme, .light)
    }

    private func field(_ label: String, text: Binding<String>, keyboard: UIKeyboardType, placeholder: String) -> some View {
        TextField(label, text: text, prompt: Text(placeholder).foregroundStyle(Color.black.opacity(0.3)))
            .keyboardType(keyboard)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .multilineTextAlignment(.center)
            .font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(Color.black)
            .frame(height: 64)
            .accessibilityLabel(label)
    }
}

/// Stoffliste durchsuchen (Name oder UN-Nummer).
struct HazmatSearchView: View {
    let catalog: HazmatCatalog
    let onPick: (HazmatSubstance) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        List(catalog.search(query, limit: 200)) { substance in
            Button {
                onPick(substance)
                dismiss()
            } label: {
                HStack(spacing: Spacing.m) {
                    Text(HazmatSubstance.digits(substance.unNumber))
                        .font(.headline.monospacedDigit())
                        .frame(width: 56, alignment: .leading)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(substance.name).foregroundStyle(Color.primary)
                        let facts = [
                            substance.hazardNumbers.isEmpty ? nil : "Gefahrnummer \(substance.hazardNumbers.joined(separator: " oder "))",
                            substance.adrClass.isEmpty ? nil : "Klasse \(substance.adrClass)",
                            substance.packingGroup.map { "VG \($0)" },
                        ].compactMap { $0 }
                        if !facts.isEmpty {
                            Text(facts.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: TouchTarget.minimum)
            }
        }
        .searchable(text: $query, prompt: "Name oder UN-Nummer")
        .navigationTitle("Stoffliste")
        .overlay {
            if catalog.search(query, limit: 1).isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }
}

/// Kamera mit Texterkennung (VisionKit): meldet Gefahrnummer und UN-Nummer der Warntafel.
struct HazardPlateScannerView: UIViewControllerRepresentable {
    let onPlate: (HazardNumber?, Int) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning { try? controller.startScanning() }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPlate: onPlate) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onPlate: (HazardNumber?, Int) -> Void
        private var reported = false
        /// Wie oft nur die UN-Nummer erkannt wurde – danach ohne Gefahrnummer melden
        /// (manche Tafeln tragen oben keine Nummer).
        private var unOnlyCount = 0

        init(onPlate: @escaping (HazardNumber?, Int) -> Void) {
            self.onPlate = onPlate
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            evaluate(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            evaluate(allItems)
        }

        private func evaluate(_ items: [RecognizedItem]) {
            guard !reported else { return }
            let texts = items.compactMap { item -> String? in
                if case .text(let text) = item { return text.transcript }
                return nil
            }
            let reading = HazardPlateReading.parse(texts)
            guard let un = reading.un else { return }
            if reading.hazard == nil {
                unOnlyCount += 1
                guard unOnlyCount >= 15 else { return }
            }
            reported = true
            onPlate(reading.hazard, un)
        }
    }
}
