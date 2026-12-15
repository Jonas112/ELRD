import SwiftUI
import ELRDDomain
import ELRDStore
import ELRDCloud

/// Einsatzdaten bearbeiten, Einsatz beenden oder wieder öffnen.
///
/// Erreichbar über einen Tipp auf den Einsatztitel in der Lageleiste.
struct MissionDetailsView: View {
    let store: MissionStore
    let people: [PersonChoice]

    @Environment(\.dismiss) private var dismiss
    @State private var form: MissionEditForm
    @State private var errorMessage: String?
    @State private var confirmsClose = false
    @State private var showsNearby = false
    @Environment(\.attachmentStore) private var attachments
    @Environment(CloudSyncCoordinator.self) private var cloud: CloudSyncCoordinator?
    @Environment(AppSettingsStore.self) private var appSettings: AppSettingsStore?
    @State private var cloudInvite: CloudInvite?
    @State private var confirmsCloudDisconnect = false
    @State private var cloudError: String?
    /// Schritt 152: Verknüpfung mit Alamos FE2.
    @Environment(AlamosInbox.self) private var alamos: AlamosInbox?
    @State private var confirmsUnlink = false

    init(store: MissionStore, people: [PersonChoice]) {
        self.store = store
        self.people = people
        _form = State(initialValue: MissionEditForm(mission: store.state.mission))
    }

    var body: some View {
        let mission = store.state.mission
        let problems = form.problems(applyingTo: mission)
        NavigationStack {
            Form {
                if mission.isClosed { closedSection(mission) }

                Group {
                    missionSection(mission)
                    timeSection(mission)
                    commanderSection
                }
                .disabled(mission.isClosed)

                if !mission.isClosed { alamosSection(mission) }

                // Mehrere Geräte: früh im Einsatz gebraucht, daher weit oben.
                if let cloud {
                    CloudShareSection(store: store, cloud: cloud, invite: $cloudInvite, confirmsDisconnect: $confirmsCloudDisconnect, errorMessage: $cloudError)
                }

                if !problems.isEmpty {
                    Section {
                        ForEach(problems, id: \.message) { problem in
                            Label(problem.message, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(StatusText.warning)
                        }
                    }
                }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StatusText.warning)
                    }
                }

                if !mission.isClosed { closeSection }
                if !store.state.trash.isEmpty { trashSection(store.state.trash, canRestore: !mission.isClosed) }
                Section {
                    Button { showsNearby = true } label: {
                        Label("Mit Gerät in der Nähe abgleichen", systemImage: "arrow.triangle.2.circlepath")
                            .frame(minHeight: TouchTarget.minimum)
                    }
                } header: {
                    Text("Abgleich vor Ort")
                } footer: {
                    Text("Ohne Internet und ohne Server: beide Geräte tauschen alle Daten dieses Einsatzes aus.")
                }
            }
            .environment(\.defaultMinListRowHeight, TouchTarget.comfortable)
            .navigationTitle("Einsatzdaten")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsNearby) {
                NearbySyncView(session: makeNearbySession())
            }
            .cloudSharePresentation(store: store, cloud: cloud, invite: $cloudInvite, confirmsDisconnect: $confirmsCloudDisconnect, errorMessage: $cloudError)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { if save() { dismiss() } }
                        .fontWeight(.bold)
                        .disabled(!problems.isEmpty)
                }
            }
            .confirmationDialog("Einsatz beenden?", isPresented: $confirmsClose, titleVisibility: .visible) {
                Button(closingWarnings.isEmpty ? "Einsatz beenden" : "Trotzdem beenden", role: .destructive, action: closeMission)
            } message: {
                Text(closeMessage)
            }
        }
        .interactiveDismissDisabled(form.hasChanges)
    }

    // MARK: Abschnitte

    private func closedSection(_ mission: Mission) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label("Einsatz beendet", systemImage: "flag.checkered")
                    .font(.title3.weight(.bold))
                if let endedAt = mission.endedAt {
                    Text("Ende: \(endedAt.formatted(date: .numeric, time: .shortened)). Zum Ändern zuerst wieder öffnen.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, Spacing.s)
            Button(action: reopenMission) {
                Label("Einsatz wieder öffnen", systemImage: "arrow.uturn.backward")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: TouchTarget.comfortable)
            }
        }
    }

    private func missionSection(_ mission: Mission) -> some View {
        Section("Einsatz") {
            LabeledContent("Einsatznummer", value: mission.displayNumber())
            labeledField("Meldebild", prompt: "z. B. 3 Pkw, eine Person eingeklemmt", text: $form.reason)
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Einsatzart").foregroundStyle(.secondary)
                FlowLayout(spacing: Spacing.s) {
                    ForEach((appSettings?.settings ?? AppSettings()).missionTypeChoices(including: mission.type), id: \.self) { type in
                        ChoiceChip(type.chipLabel, isSelected: form.type == type, minHeight: 48, background: Surface.elevated) {
                            form.type = form.type == type ? nil : type
                        }
                    }
                }
            }
            .padding(.vertical, Spacing.s)
            // Schritt 158: Grundlage der Stichwort-Hochstufung; hier nur korrigieren, ohne Platzhalter.
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Alarmstichwort").foregroundStyle(.secondary)
                FlowLayout(spacing: Spacing.s) {
                    ForEach(Alarmstichwort.allCases) { stichwort in
                        ChoiceChip(stichwort.rawValue, isSelected: form.alarmstichwort == stichwort, minHeight: 48, background: Surface.elevated) {
                            form.alarmstichwort = form.alarmstichwort == stichwort ? nil : stichwort
                        }
                    }
                }
                Text("Nur zur Korrektur – legt keine Platzhalter an. Erhöhen mit Nachforderung: über den Vorschlag in der Lage oder „Einheiten“ › Alarmstichwort.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, Spacing.s)
            labeledField("Einsatzort", prompt: "Adresse oder Beschreibung", text: $form.location)
            labeledField("ILS-Einsatznummer", prompt: "Freitext", text: $form.dispatchNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
        }
    }

    /// Schritt 152: mit einem FE2-Einsatz verknüpfen bzw. die Verknüpfung lösen.
    @ViewBuilder
    private func alamosSection(_ mission: Mission) -> some View {
        if let reference = mission.externalAlarm {
            Section {
                LabeledContent("FE2-Einsatznummer", value: reference.externalID)
                LabeledContent("Übernommener Stand", value: "\(reference.revision)")
                Button("Verknüpfung lösen", role: .destructive) { confirmsUnlink = true }
                    .frame(minHeight: TouchTarget.minimum)
                    .disabled(!store.isEnabled(.missionEditing))
                    .confirmationDialog("Verknüpfung mit Alamos FE2 lösen?", isPresented: $confirmsUnlink, titleVisibility: .visible) {
                        Button("Lösen", role: .destructive) { perform(UnlinkExternalAlarm()) }
                    } message: {
                        Text("Weitere Änderungen aus FE2 kommen dann nicht mehr an. Bereits Übernommenes bleibt im Einsatz.")
                    }
            } header: {
                Text("Alamos FE2")
            } footer: {
                Text("Neue Fahrzeuge, Patienten und Meldungen aus FE2 erscheinen oben im Einsatz zum Übernehmen.")
            }
        } else if let alamos, alamos.isEnabled {
            let candidates = alamos.visibleAlarms.filter { !$0.isClosed }
            Section {
                if candidates.isEmpty {
                    Text("Keine offenen Einsätze aus Alamos FE2.").foregroundStyle(.secondary)
                } else {
                    Menu {
                        ForEach(candidates) { alarm in
                            Button {
                                perform(LinkExternalAlarm(alarm: alarm, offersMissing: true), thenDismiss: true)
                            } label: {
                                Text([alarm.data.keyword, alarm.data.title, alarm.data.location?.city].compactMap { $0 }.joined(separator: " · "))
                                Text("Einsatznummer \(alarm.externalId)")
                            }
                        }
                    } label: {
                        Label("Mit FE2-Einsatz verknüpfen …", systemImage: "link")
                            .frame(minHeight: TouchTarget.minimum)
                    }
                    .disabled(!store.isEnabled(.missionEditing))
                }
            } header: {
                Text("Alamos FE2")
            } footer: {
                Text("Danach erscheint alles aus FE2, was dem Einsatz noch fehlt (Fahrzeuge, Patienten, Alarmtext), oben im Einsatz zum Übernehmen.")
            }
        }
    }

    private func perform(_ command: some MissionCommand, thenDismiss: Bool = false) {
        do {
            try store.perform(command)
            errorMessage = nil
            if thenDismiss { dismiss() }
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }

    private func timeSection(_ mission: Mission) -> some View {
        Section("Zeit") {
            DatePicker("Beginn", selection: $form.startedAt)
            if let ended = Binding($form.endedAt) {
                DatePicker("Ende", selection: ended)
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                LabeledContent(mission.isClosed ? "Dauer" : "Läuft seit") {
                    Text(ElapsedTimeFormat.string(from: form.startedAt, to: form.endedAt ?? context.date))
                        .monospacedDigit()
                }
            }
        }
    }

    private var commanderSection: some View {
        Section("Einsatzleiter und Fahrzeug") {
            Picker("Einsatzleiter", selection: $form.commanderID) {
                Text("nicht festgelegt").tag(UserID?.none)
                ForEach(people) { person in
                    Text(person.detail.isEmpty ? person.name : "\(person.name) · \(person.detail)")
                        .tag(Optional(person.id))
                }
            }
            kilometerField("km bei Beginn", text: $form.odometerStart)
            kilometerField("km bei Ende", text: $form.odometerEnd)
            if case let start?? = MissionEditForm.parseKilometers(form.odometerStart),
               case let end?? = MissionEditForm.parseKilometers(form.odometerEnd), end >= start {
                LabeledContent("Gefahren", value: "\(end - start) km")
            }
        }
    }

    private var closeSection: some View {
        Section {
            Button { confirmsClose = true } label: {
                Label("Einsatz beenden", systemImage: "flag.checkered")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: TouchTarget.large)
            }
            .listRowBackground(ActionFill.primary)
        } footer: {
            Text("Danach ist der Einsatz schreibgeschützt. Er kann jederzeit wieder geöffnet werden.")
        }
    }

    private func makeNearbySession() -> NearbySyncSession {
        let mission = store.state.mission
        let session = NearbySyncSession(
            displayName: store.sessionDisplayName,
            missionID: store.missionID,
            missionTitle: "\(mission.displayNumber()) \(mission.title)",
            makeExchange: { [store, attachments] _ in store.makeNearbyExchange(files: attachments) }
        )
        session.onImported = { [store] in try? store.reload() }
        return session
    }

    /// Papierkorb (Schritt 54): gelöschte Patienten, Tagebucheinträge, Kartenobjekte.
    private func trashSection(_ items: [TrashItem], canRestore: Bool) -> some View {
        Section {
            ForEach(items) { item in
                HStack(spacing: Spacing.m) {
                    Image(systemName: item.kind.systemImage)
                        .foregroundStyle(.secondary)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).lineLimit(2)
                        Text("\(item.kind.displayName) · gelöscht \(item.deletedAt.formatted(date: .omitted, time: .shortened))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Spacing.s)
                    if canRestore {
                        Button("Wiederherstellen") { restore(item) }
                            .buttonStyle(.borderless)
                            .font(.headline)
                    }
                }
                .frame(minHeight: TouchTarget.comfortable)
            }
        } header: {
            Text("Papierkorb")
        } footer: {
            Text("Gelöschtes bleibt im Einsatz gespeichert. Wiederherstellen wird im Protokoll vermerkt.")
        }
    }

    private func restore(_ item: TrashItem) {
        do {
            try store.perform(RestoreDeleted(item))
            errorMessage = nil
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }

    // MARK: Bausteine

    private func labeledField(_ label: String, prompt: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(label, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
        }
    }

    private func kilometerField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(label, text: text, prompt: Text("–"))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
    }

    /// Schritt 104: Hinweise vor dem Beenden (beenden bleibt möglich).
    private var closingWarnings: [String] {
        let settings = appSettings?.settings ?? AppSettings()
        return MissionClosingCheck.warnings(for: store.state, checklist: settings.checklist(for: store.state.mission.type))
    }

    private var closeMessage: String {
        let hint = "Danach ist der Einsatz schreibgeschützt und kann wieder geöffnet werden."
        let warnings = closingWarnings
        guard !warnings.isEmpty else { return hint }
        return "Noch offen:\n" + warnings.map { "• \($0)" }.joined(separator: "\n") + "\n\n" + hint
    }

    // MARK: Aktionen

    /// Speichert geänderte Felder. `false`, wenn das nicht ging.
    @discardableResult
    private func save() -> Bool {
        guard form.hasChanges, !store.state.mission.isClosed else { return true }
        let form = form
        do {
            try store.perform(EditMission { form.apply(to: &$0) })
            errorMessage = nil
            return true
        } catch {
            errorMessage = ErrorText.message(for: error)
            return false
        }
    }

    private func closeMission() {
        guard save() else { return }
        do {
            try store.perform(CloseMission())
            dismiss()
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }

    private func reopenMission() {
        do {
            try store.perform(ReopenMission())
            form = MissionEditForm(mission: store.state.mission)
            errorMessage = nil
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}
