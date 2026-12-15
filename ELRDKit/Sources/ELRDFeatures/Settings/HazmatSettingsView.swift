import SwiftUI
import UniformTypeIdentifiers
import ELRDDomain

/// Einstellungen › Einsatzhilfen › Gefahrgut (Schritt 168): Erst-Absperrabstände und
/// eigene Stoffliste (CSV, nur auf diesem Gerät).
struct HazmatSettingsView: View {
    @Environment(AppSettingsStore.self) private var store: AppSettingsStore?
    @Environment(HazmatLibrary.self) private var library: HazmatLibrary?
    @State private var showsImporter = false
    @State private var importMessage: String?
    @State private var errorMessage: String?
    @State private var confirmsClear = false

    var body: some View {
        let hazmat = store?.settings.reminders.hazmat ?? HazmatSettings()
        Form {
            Section {
                picker("Gefahrenbereich", value: hazmat.dangerZoneMeters) { $0.dangerZoneMeters = $1 }
                picker("Absperrbereich", value: hazmat.cordonMeters) { $0.cordonMeters = $1 }
            } header: {
                Text("Standard")
            } footer: {
                Text("Nach FwDV 500: Gefahrenbereich 50 m, Absperrbereich 100 m.")
            }
            Section {
                picker("Gefahrenbereich", value: hazmat.escalatedDangerZoneMeters) { $0.escalatedDangerZoneMeters = $1 }
                picker("Absperrbereich", value: hazmat.escalatedCordonMeters) { $0.escalatedCordonMeters = $1 }
            } header: {
                Text("Erhöht")
            } footer: {
                Text("Bei Explosivstoffen, entzündbaren oder giftigen Gasen, Gefahr einer heftigen Reaktion und unbekanntem Stoff.")
            }
            if hazmat != HazmatSettings() {
                Section {
                    Button("Standard wiederherstellen") { save { $0 = HazmatSettings() } }
                        .frame(minHeight: TouchTarget.minimum)
                }
            }
            Section {
                LabeledContent("Kernliste", value: "\(HazmatCoreList.substances.count) Stoffe")
                if let library, !library.custom.isEmpty {
                    LabeledContent("Eigene Liste", value: "\(library.custom.count) Stoffe")
                    if let importedAt = library.importedAt {
                        LabeledContent("Eingelesen", value: importedAt.formatted(date: .abbreviated, time: .shortened))
                    }
                    Toggle("Nur die eigene Liste verwenden", isOn: Binding(
                        get: { hazmat.customListReplacesCore },
                        set: { on in save { $0.customListReplacesCore = on } }
                    ))
                    .frame(minHeight: TouchTarget.minimum)
                }
                Button {
                    showsImporter = true
                } label: {
                    Label(library?.custom.isEmpty == false ? "Eigene Liste ersetzen …" : "Eigene Liste einlesen (CSV) …", systemImage: "square.and.arrow.down")
                        .frame(minHeight: TouchTarget.minimum)
                }
                if library?.custom.isEmpty == false {
                    Button("Eigene Liste löschen …", role: .destructive) { confirmsClear = true }
                        .frame(minHeight: TouchTarget.minimum)
                }
                if let importMessage {
                    Label(importMessage, systemImage: "checkmark.circle.fill").foregroundStyle(StatusText.success)
                }
            } header: {
                Text("Stoffliste")
            } footer: {
                Text("Die Kernliste enthält häufige Stoffe im Straßenverkehr. Eine eigene Liste ergänzt sie; gleiche UN-Nummern ersetzen den Eintrag der Kernliste. Mit Kopfzeile werden die Spalten am Namen erkannt: UN, Name, Gefahrnummer, Klasse, Nebengefahr, Gefahrzettel, Verpackungsgruppe, Hinweis für Einsatzkräfte. Ohne Kopfzeile: UN;Name;Gefahrnummer;Klasse;Hinweis. Mehrere Gefahrnummern mit „/“ trennen. Die eigene Liste bleibt auf diesem Gerät.")
            }
        }
        .navigationTitle("Gefahrgut")
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            switch result {
            case .success(let url): importList(url)
            case .failure(let error): errorMessage = ErrorText.message(for: error)
            }
        }
        .confirmationDialog("Eigene Stoffliste löschen?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                library?.clear()
                importMessage = nil
                save { $0.customListReplacesCore = false }
            }
        }
        .alert("Nicht möglich", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func importList(_ url: URL) {
        guard let library else { return }
        do {
            let result = try library.importFile(url)
            var message = "\(result.substances.count) Stoffe eingelesen."
            if !result.skippedLines.isEmpty {
                let lines = result.skippedLines.prefix(5).map(String.init).joined(separator: ", ")
                message += " Nicht lesbar: Zeile \(lines)\(result.skippedLines.count > 5 ? " …" : "")."
            }
            if !result.unreadableHazardNumberLines.isEmpty {
                let lines = result.unreadableHazardNumberLines.prefix(5).map(String.init).joined(separator: ", ")
                message += " Ungültige Gefahrnummer (Stoff trotzdem übernommen): Zeile \(lines)\(result.unreadableHazardNumberLines.count > 5 ? " …" : "")."
            }
            importMessage = message
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }

    private func picker(_ title: String, value: Int, set: @escaping (inout HazmatSettings, Int) -> Void) -> some View {
        Picker(title, selection: Binding(get: { value }, set: { new in save { set(&$0, new) } })) {
            ForEach(Array(Set(HazmatSettings.distanceChoices + [value])).sorted(), id: \.self) { meters in
                Text("\(meters) m").tag(meters)
            }
        }
        .frame(minHeight: TouchTarget.minimum)
    }

    private func save(_ change: (inout HazmatSettings) -> Void) {
        do {
            try store?.update { change(&$0.reminders.hazmat) }
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}
