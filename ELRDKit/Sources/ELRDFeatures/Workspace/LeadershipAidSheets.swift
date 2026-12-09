import SwiftUI
import ELRDDomain
import ELRDStore

// MARK: - Führungsspanne (Schritt 164, I-176)

/// Blatt zu einer überschrittenen Führungsspanne: wer wie viele direkt führt und ein
/// Vorschlag – Abschnitt teilen (neuer Abschnitt mit Leitung, Einheiten vorausgewählt)
/// oder Abschnittsleitung einsetzen. Nichts geschieht ohne Bestätigung.
struct SpanOfControlSheet: View {
    let store: MissionStore
    let leader: SpanLeader
    let limit: Int

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selected: Set<UnitID> = []
    @State private var leaderName = ""
    @State private var leaderCallsign = ""
    @State private var radioChannel = ""
    @State private var prepared = false
    @State private var errorMessage: String?

    private var finding: SpanFinding? {
        SpanOfControl.findings(store.state, limit: limit).first { $0.leader == leader }
    }

    private var canEdit: Bool { !store.state.mission.isClosed && store.isEnabled(.missionEditing) }

    var body: some View {
        NavigationStack {
            Form {
                if let finding {
                    Section {
                        LabeledContent(finding.leader == .missionLead ? "Einsatzleitung" : "Abschnitt „\(finding.leaderTitle)“") {
                            Text("\(finding.count) direkt").monospacedDigit().foregroundStyle(StatusText.warning)
                        }
                        .frame(minHeight: TouchTarget.minimum)
                        Text(finding.breakdown).foregroundStyle(.secondary)
                    } footer: {
                        Text("Eine Führungskraft kann etwa 2 bis \(finding.limit) Einheiten oder Abschnitte sicher führen. Darüber gehen Rückmeldungen und Aufträge im Funkverkehr unter. Die Grenze lässt sich unter Einstellungen › Einsatzhilfen ändern.")
                    }
                    suggestion(finding)
                } else {
                    Section {
                        Label("Die Führungsspanne passt wieder.", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(StatusText.success)
                            .frame(minHeight: TouchTarget.minimum)
                    }
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle.fill").foregroundStyle(StatusText.warning) }
                }
            }
            .navigationTitle("Führungsspanne")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { confirmButton }
            }
            .onAppear(perform: prepare)
        }
    }

    /// Hauptaktion je Vorschlag (rechts, fett).
    @ViewBuilder
    private var confirmButton: some View {
        if let finding, canEdit {
            switch finding.suggestion {
            case .split:
                Button("Abschnitt bilden") { split() }
                    .fontWeight(.bold)
                    .disabled(selected.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
            case .appointLeader:
                Button("Eintragen") { appoint(finding) }
                    .fontWeight(.bold)
                    .disabled(leaderName.trimmingCharacters(in: .whitespaces).isEmpty
                        && leaderCallsign.trimmingCharacters(in: .whitespaces).isEmpty)
            case .regroupSections, .assignUnits:
                Button("Fertig") { dismiss() }.fontWeight(.bold)
            }
        } else {
            Button("Fertig") { dismiss() }.fontWeight(.bold)
        }
    }

    @ViewBuilder
    private func suggestion(_ finding: SpanFinding) -> some View {
        switch finding.suggestion {
        case .split(let source, _, _):
            let units = store.state.activeUnits.filter { !$0.isPlaceholder && ($0.sectionID == source || isInitialFallback($0, source)) }
            Section {
                TextField("Name des neuen Abschnitts", text: $name)
                    .frame(minHeight: TouchTarget.minimum)
                ForEach(units) { unit in
                    Toggle(isOn: Binding(
                        get: { selected.contains(unit.id) },
                        set: { on in if on { selected.insert(unit.id) } else { selected.remove(unit.id) } }
                    )) {
                        Text("\(unit.displayName) · \(unit.typeDisplayName)")
                    }
                    .frame(minHeight: TouchTarget.minimum)
                }
            } header: {
                Text("Vorschlag: Abschnitt teilen")
            } footer: {
                Text("Vorausgewählt sind Einheiten, die zusammenpassen (gleicher Typ, sonst etwa die Hälfte). Danach führen beide Abschnittsleitungen \(selected.count) bzw. \(units.count - selected.count) Einheiten.")
            }
            leaderFields(title: "Leitung des neuen Abschnitts")
        case .appointLeader(let sectionID):
            let section = store.state.activeSections.first { $0.id == sectionID }
            let count = store.state.activeUnits.filter { !$0.isPlaceholder && $0.sectionID == sectionID }.count
            Section {
                Text("„\(section?.name ?? "Abschnitt")“ hat noch keine Leitung – die Einsatzleitung führt dessen \(count) Einheiten selbst.")
            } header: {
                Text("Vorschlag: Abschnittsleitung einsetzen")
            }
            leaderFields(title: "Leitung „\(section?.name ?? "Abschnitt")“")
        case .regroupSections:
            Section("Vorschlag") {
                Text("Abschnitte mit ähnlichem Auftrag zusammenfassen oder eine Führungsebene einziehen (z. B. Unterabschnitte unter einer gemeinsamen Leitung). Das geht unter „Einheiten“ per Ziehen und in „Führung“.")
            }
        case .assignUnits:
            Section("Vorschlag") {
                Text("Einheiten ohne Abschnitt unter „Einheiten“ in Abschnitte mit eigener Leitung ziehen.")
            }
        }
    }

    private func leaderFields(title: String) -> some View {
        Section(title) {
            TextField("Name", text: $leaderName).frame(minHeight: TouchTarget.minimum)
            TextField("Funkrufname", text: $leaderCallsign).frame(minHeight: TouchTarget.minimum)
            TextField("Funkkanal", text: $radioChannel).frame(minHeight: TouchTarget.minimum)
        }
    }

    /// Einheiten ohne Abschnitt gehören zum Initialabschnitt.
    private func isInitialFallback(_ unit: MissionUnit, _ source: SectionID) -> Bool {
        unit.sectionID == nil && store.state.activeSections.first(where: \.isInitial)?.id == source
    }

    private func prepare() {
        guard !prepared, let finding else { return }
        prepared = true
        if case .split(_, let proposedName, let units) = finding.suggestion {
            name = proposedName
            selected = Set(units)
        }
    }

    private func split() {
        do {
            let section = try store.perform(SplitSection(
                name: name, unitIDs: store.state.activeUnits.map(\.id).filter { selected.contains($0) },
                leaderName: leaderName, leaderCallsign: leaderCallsign, radioChannel: radioChannel
            ))
            Haptics.success()
            AccessibilityNotification.Announcement("Abschnitt \(section.name) gebildet").post()
            dismiss()
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }

    private func appoint(_ finding: SpanFinding) {
        guard case .appointLeader(let sectionID) = finding.suggestion else { return }
        do {
            try store.perform(SetSectionLeader(sectionID: sectionID, name: leaderName, callsign: leaderCallsign, radioChannel: radioChannel))
            Haptics.success()
            dismiss()
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}

// MARK: - Verpflegung (Schritt 165, I-177)

/// Blatt „Verpflegung“: Personalstärke, Einsatzdauer, Witterung (Apple Wetter oder von
/// Hand), fällige Stufen mit Menge und fertigem Anforderungstext. „Als angefordert
/// vermerken“ schreibt ins Tagebuch; die nächste Stufe zählt ab dann.
struct CateringSheet: View {
    let store: MissionStore
    let settings: CateringSettings

    @Environment(\.dismiss) private var dismiss
    @State private var stage: CateringStage = .drinks
    @State private var persons = 0
    @State private var text = ""
    @State private var generated = ""
    @State private var prepared = false
    @State private var errorMessage: String?

    private var canEdit: Bool { !store.state.mission.isClosed && store.isEnabled(.missionEditing) }
    private var weather: MissionWeather? { store.state.mission.weather }
    private var stress: WeatherStress { weather?.stress(settings: settings) ?? .normal }

    var body: some View {
        let now = Date()
        let due = store.state.cateringDue(now: now, settings: settings)
        let estimate = store.state.cateringPersons(settings: settings)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Einsatz läuft seit") { Text(durationText(now)).monospacedDigit() }
                        .frame(minHeight: TouchTarget.minimum)
                    Stepper(value: $persons, in: 0...999) {
                        LabeledContent("Einsatzkräfte") { Text("\(persons)").monospacedDigit() }
                    }
                    .frame(minHeight: TouchTarget.minimum)
                    .disabled(!canEdit)
                } footer: {
                    Text(estimate.estimated > 0
                        ? "Aus den Besatzungen: \(estimate.total), davon \(estimate.estimated) geschätzt (\(settings.assumedCrewPerUnit) je Fahrzeug ohne Angabe). Führungskräfte ohne eigenes Fahrzeug bitte dazuzählen."
                        : "Aus den eingetragenen Besatzungen. Führungskräfte ohne eigenes Fahrzeug bitte dazuzählen.")
                }
                weatherSection
                Section {
                    Picker("Stufe", selection: $stage) {
                        ForEach(CateringStage.allCases) { stage in
                            Text(title(stage, due: due)).tag(stage)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: TouchTarget.minimum)
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                        .accessibilityLabel("Text der Anforderung")
                    ShareLink(item: text) {
                        Label("Teilen oder kopieren", systemImage: "square.and.arrow.up")
                            .frame(minHeight: TouchTarget.minimum)
                    }
                } header: {
                    Text("Anforderung")
                } footer: {
                    Text(nextText(due: due))
                }
                if !(store.state.mission.cateringRequests ?? []).isEmpty {
                    Section("Bisher angefordert") {
                        ForEach((store.state.mission.cateringRequests ?? []).sorted { $0.requestedAt > $1.requestedAt }) { request in
                            LabeledContent(request.stage.title) {
                                Text("\(request.requestedAt.formatted(date: .omitted, time: .shortened)) · \(request.persons) Kräfte\(request.liters.map { " · \($0) l" } ?? "")")
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.triangle.fill").foregroundStyle(StatusText.warning) }
                }
            }
            .navigationTitle("Verpflegung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Als angefordert vermerken", action: record)
                        .fontWeight(.bold)
                        .disabled(!canEdit || persons <= 0)
                }
            }
            .onAppear { prepare(due: due, estimate: estimate.total) }
            .onChange(of: stage) { regenerate(force: false) }
            .onChange(of: persons) { regenerate(force: false) }
            .onChange(of: store.state.mission.weather) { regenerate(force: false) }
        }
    }

    // MARK: Witterung

    private var weatherSection: some View {
        Section {
            Picker("Witterung", selection: Binding(
                get: { weather?.manualStress },
                set: { setManual($0) }
            )) {
                Text(weather?.temperatureCelsius != nil && weather?.isManual == false ? "automatisch (\(stressFromTemperature.displayName))" : "automatisch")
                    .tag(WeatherStress?.none)
                ForEach(WeatherStress.allCases) { value in
                    Text(value.displayName).tag(WeatherStress?.some(value))
                }
            }
            .frame(minHeight: TouchTarget.minimum)
            .disabled(!canEdit)
            if let temperature = weather?.temperatureCelsius, weather?.isManual == false, let observed = weather?.observedAt {
                LabeledContent("Temperatur") {
                    Text("\(Int(temperature.rounded())) °C · \(observed.formatted(date: .omitted, time: .shortened)) Uhr").monospacedDigit()
                }
                WeatherAttributionView()
            }
        } header: {
            Text("Witterung")
        } footer: {
            Text("Bei Hitze (ab \(settings.heatFromCelsius) °C) doppelte Trinkmenge und Getränke schon ab \(settings.heatDrinksAfterMinutes) min; bei Kälte (bis \(settings.coldUpToCelsius) °C) warme Getränke. Automatisch über Apple Wetter am Einsatzort, sobald ein Ort auf der Karte gesetzt ist und Netz besteht.")
        }
    }

    private var stressFromTemperature: WeatherStress {
        var automatic = weather
        automatic?.manualStress = nil
        return automatic?.stress(settings: settings) ?? .normal
    }

    private func setManual(_ value: WeatherStress?) {
        var updated = weather ?? MissionWeather(observedAt: Date())
        updated.manualStress = value
        if value == nil, updated.temperatureCelsius == nil {
            run(SetMissionWeather(nil, isAutomatic: false, settings: settings))
        } else {
            run(SetMissionWeather(updated, isAutomatic: false, settings: settings))
        }
    }

    // MARK: Text

    private func title(_ stage: CateringStage, due: [CateringDue]) -> String {
        due.contains { $0.stage == stage } ? "\(stage.title) (fällig)" : stage.title
    }

    private func nextText(due: [CateringDue]) -> String {
        let next = CateringStage.allCases.compactMap { stage -> String? in
            guard !due.contains(where: { $0.stage == stage }),
                  let date = CateringPlanner.nextDue(stage, startedAt: store.state.mission.startedAt,
                                                     requests: store.state.mission.cateringRequests ?? [], stress: stress, settings: settings)
            else { return nil }
            return "\(stage.title) ab \(date.formatted(date: .omitted, time: .shortened)) Uhr"
        }
        let base = "Getränke ab \(settings.drinksAfterMinutes / 60) h, warme Mahlzeit ab \(settings.mealAfterMinutes / 60) h, danach alle \(settings.repeatMinutes / 60) h ab der letzten Anforderung."
        return next.isEmpty ? base : "Nächste Erinnerung: \(next.joined(separator: ", ")). \(base)"
    }

    private func currentDue(now: Date) -> CateringDue {
        let hours = max(1, Int((Double(settings.repeatMinutes) / 60).rounded(.up)))
        return CateringDue(
            stage: stage,
            dueAt: now,
            persons: persons,
            liters: stage == .drinks ? CateringPlanner.liters(persons: persons, hours: hours, stress: stress, settings: settings) : nil,
            hours: hours,
            stress: stress
        )
    }

    private func prepare(due: [CateringDue], estimate: Int) {
        guard !prepared else { return }
        prepared = true
        persons = estimate
        if let first = due.first { stage = first.stage }
        regenerate(force: true)
    }

    private func regenerate(force: Bool) {
        guard force || text == generated else { return }
        let mission = store.state.mission
        let fresh = CateringPlanner.requestText(currentDue(now: Date()), missionNumber: mission.displayNumber(),
                                                location: mission.location, weather: mission.weather, now: Date())
        text = fresh
        generated = fresh
    }

    private func durationText(_ now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(store.state.mission.startedAt) / 60))
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    private func record() {
        let due = currentDue(now: Date())
        run(RecordCateringRequest(stage: stage, persons: persons, liters: due.liters, text: text))
        if errorMessage == nil {
            Haptics.success()
            dismiss()
        }
    }

    private func run<C: MissionCommand>(_ command: C) {
        do {
            _ = try store.perform(command)
            errorMessage = nil
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}
