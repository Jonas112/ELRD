import SwiftUI
import ELRDDomain
import ELRDStore

/// Auswahl des zweiten Patienten (ohne Oberfläche testbar).
struct PatientMergeCandidates: Equatable {
    struct Candidate: Identifiable, Equatable {
        let patient: Patient
        let reasons: [String]
        var id: PatientID { patient.id }
    }

    /// Mögliche Doppelte (mit Grund) zuerst, dann alle übrigen nach Nummer.
    static func list(for patientID: PatientID, among patients: [Patient], search: String) -> [Candidate] {
        guard let current = patients.first(where: { $0.id == patientID }) else { return [] }
        let words = search.split(whereSeparator: \.isWhitespace)
        let others = Patient.sortedByNumber(patients).filter { $0.id != patientID }
        let matching = others.filter { patient in
            let haystack = [
                patient.number.description, patient.number.description.replacingOccurrences(of: "-", with: ""),
                patient.fullName, patient.identifyingFeatures ?? "", patient.dispatchPatientNumber ?? "", patient.tagNumber ?? ""
            ].joined(separator: " ")
            return words.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        let candidates = matching.map { Candidate(patient: $0, reasons: current.duplicateReasons(with: $0)) }
        return candidates.filter { !$0.reasons.isEmpty } + candidates.filter(\.reasons.isEmpty)
    }
}

/// Doppelt erfasste Patienten zusammenführen (Schritt 162, I-144): zweiten Patienten
/// wählen, Widersprüche Feld für Feld entscheiden, zusammenführen.
struct PatientMergeSheet: View {
    let store: MissionStore
    let patientID: PatientID
    /// Kennung des bleibenden Patienten nach dem Zusammenführen.
    let onMerged: (PatientID) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: PatientID?

    var body: some View {
        let candidates = PatientMergeCandidates.list(for: patientID, among: store.state.patients, search: search)
        let number = store.state.patients.first { $0.id == patientID }?.number.description ?? ""
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text("Welcher Eintrag beschreibt denselben Menschen wie Patient \(number)? Danach entscheiden Sie bei widersprüchlichen Angaben, welcher Wert gilt.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    HStack(spacing: Spacing.s) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Nummer, Name, Merkmal, Karte oder ILS-Nr.", text: $search)
                            .autocorrectionDisabled()
                    }
                    .inputBox()
                    if candidates.isEmpty {
                        EmptyStateView(
                            systemImage: "person.2.slash",
                            title: "Kein passender Patient",
                            message: search.isEmpty ? "Im Einsatz gibt es keinen weiteren Patienten." : "Suchbegriff ändern oder leeren."
                        )
                    } else {
                        LazyVStack(spacing: Spacing.s) {
                            ForEach(candidates) { candidate in
                                Button { selection = candidate.id } label: { candidateRow(candidate) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(Spacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Surface.canvas)
            .navigationTitle("Zusammenführen mit …")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
            .onAppear {
                // Nur für CI-Bildschirmfotos: gleich die Gegenüberstellung zeigen.
                if AppLaunchOptions.current.demoScreen == .patientMerge, selection == nil {
                    selection = candidates.first?.id
                }
            }
            .navigationDestination(item: $selection) { otherID in
                if let first = store.state.patients.first(where: { $0.id == patientID }),
                   let second = store.state.patients.first(where: { $0.id == otherID }),
                   let merge = PatientMerge(first, second) {
                    PatientMergeCompareView(store: store, initial: merge) { keptID in
                        onMerged(keptID)
                        dismiss()
                    }
                } else {
                    ContentUnavailableView("Patient nicht vorhanden", systemImage: "person.crop.circle.badge.questionmark")
                }
            }
        }
    }

    private func candidateRow(_ candidate: PatientMergeCandidates.Candidate) -> some View {
        let patient = candidate.patient
        return HStack(spacing: Spacing.m) {
            PatientNumberBadge(patient: patient)
            VStack(alignment: .leading, spacing: 2) {
                Text(patient.fullName.isEmpty ? "Name unbekannt" : patient.fullName)
                    .font(.headline)
                    .foregroundStyle(patient.fullName.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                let details = [patient.identifyingFeatures, patient.tagNumber.map { "Karte \($0)" }, patient.dispatchPatientNumber.map { "ILS \($0)" }]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(details.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if !candidate.reasons.isEmpty {
                    Label("Möglicherweise doppelt: \(candidate.reasons.joined(separator: ", "))", systemImage: "person.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(StatusText.warning)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, minHeight: TouchTarget.comfortable, alignment: .leading)
        .background(Surface.elevated, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Mit diesem Patienten zusammenführen")
    }
}

/// Nummer auf SK-Farbe (wie im Kopf des Patienten).
private struct PatientNumberBadge: View {
    let patient: Patient

    var body: some View {
        Text(patient.number.description)
            .font(.headline.weight(.heavy))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.onTriage(patient.triage))
            .frame(minWidth: 64, minHeight: 36)
            .padding(.horizontal, Spacing.xs)
            .background(Color.triage(patient.triage), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .accessibilityLabel("Patient \(patient.number), \(patient.triage.displayName)")
    }
}

/// Gegenüberstellung: Widersprüche wählen, Übernommenes sehen, zusammenführen.
struct PatientMergeCompareView: View {
    let store: MissionStore
    let onMerged: (PatientID) -> Void
    @State private var merge: PatientMerge
    @State private var errorMessage: String?

    init(store: MissionStore, initial: PatientMerge, onMerged: @escaping (PatientID) -> Void) {
        self.store = store
        self.onMerged = onMerged
        _merge = State(initialValue: initial)
    }

    var body: some View {
        let now = Date()
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Spacing.m) { headers }
                    VStack(alignment: .leading, spacing: Spacing.m) { headers }
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(StatusText.warning)
                }
                conflictSection(now: now)
                adoptedSection(now: now)
                Text("Patient \(merge.other.number) kommt danach in den Papierkorb und verweist auf \(merge.kept.number); seine Nummer bleibt vergeben. Im Protokoll stehen nur die Nummern.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(action: perform) {
                    Label("Zusammenführen", systemImage: "arrow.triangle.merge")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: TouchTarget.comfortable)
                }
                .buttonStyle(PrimaryActionStyle())
            }
            .padding(Spacing.xl)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Surface.canvas)
        .navigationTitle("\(merge.kept.number) und \(merge.other.number)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Zusammenführen", action: perform).fontWeight(.bold)
            }
        }
    }

    // MARK: Teile

    @ViewBuilder
    private var headers: some View {
        header(merge.kept, role: "Bleibt (früher angelegt)", systemImage: "person.fill.checkmark")
        header(merge.other, role: "Wird übernommen, dann gelöscht", systemImage: "person.fill.xmark")
    }

    private func header(_ patient: Patient, role: String, systemImage: String) -> some View {
        HStack(spacing: Spacing.m) {
            PatientNumberBadge(patient: patient)
            VStack(alignment: .leading, spacing: 2) {
                Label(role, systemImage: systemImage).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(patient.fullName.isEmpty ? "Name unbekannt" : patient.fullName).font(.headline).lineLimit(1)
                Text("angelegt \(patient.metadata.createdAt.formatted(date: .omitted, time: .shortened)) · \(patient.status.displayName)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .cardStyle()
    }

    @ViewBuilder
    private func conflictSection(now: Date) -> some View {
        let conflicts = merge.conflicts
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(conflicts.isEmpty ? "Keine widersprüchlichen Angaben" : "Bitte wählen – die Angaben widersprechen sich")
                .font(.title3.weight(.bold))
            ForEach(conflicts, id: \.self) { field in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text(field.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    FlowLayout(spacing: Spacing.s) {
                        option(field, .kept, "\(merge.kept.number): \(value(field, merge.kept, now: now))")
                        option(field, .other, "\(merge.other.number): \(value(field, merge.other, now: now))")
                        if field.allowsBoth { option(field, .both, "beide behalten") }
                    }
                }
            }
        }
        .cardStyle()
    }

    private func option(_ field: PatientMerge.Field, _ choice: PatientMerge.Choice, _ title: String) -> some View {
        ChoiceChip(String(title.prefix(80)), isSelected: merge.choice(for: field) == choice) {
            merge.choices[field] = choice
        }
        .accessibilityLabel("\(field.title): \(title)")
    }

    @ViewBuilder
    private func adoptedSection(now: Date) -> some View {
        let lines = adoptedLines(now: now)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Wird von \(merge.other.number) übernommen").font(.title3.weight(.bold))
                ForEach(lines, id: \.self) { line in
                    Label(line, systemImage: "plus.circle").font(.callout)
                }
            }
            .cardStyle()
        }
    }

    private func adoptedLines(now: Date) -> [String] {
        var lines = merge.adoptedFromOther.map { "\($0.title): \(value($0, merge.other, now: now))" }
        let injuries = merge.addedInjuries
        if !injuries.isEmpty {
            lines.append("Verletzungen: \(injuries.map(\.displayText).joined(separator: ", "))")
        }
        let units = merge.addedUnitIDs.compactMap { id in store.state.units.first { $0.id == id }?.displayName }
        if !units.isEmpty { lines.append("Einheiten: \(units.joined(separator: ", "))") }
        if merge.other.isChild, !merge.kept.isChild { lines.append("Kennzeichen „Kind“") }
        if merge.other.isIntubated, !merge.kept.isIntubated { lines.append("Intubiert / beatmet") }
        if merge.other.effectiveTriageHistory.contains(where: \.triage.isTriaged) {
            lines.append("Sichtungsverlauf (zeitlich eingeordnet)")
        }
        return lines
    }

    private func value(_ field: PatientMerge.Field, _ patient: Patient, now: Date) -> String {
        if field == .section {
            return patient.sectionID.flatMap { id in store.state.sections.first { $0.id == id }?.name } ?? "–"
        }
        return PatientMerge.displayValue(field, of: patient, now: now)
    }

    private func perform() {
        do {
            let kept = try store.perform(MergePatients(merge))
            errorMessage = nil
            onMerged(kept.id)
        } catch {
            errorMessage = ErrorText.message(for: error)
        }
    }
}
