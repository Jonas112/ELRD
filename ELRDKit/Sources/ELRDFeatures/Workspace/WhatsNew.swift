import SwiftUI
import Observation
import ELRDDomain
import ELRDPersistence
import ELRDStore

// MARK: - „Was ist neu?“ (Schritt 167, I-247, E149)

/// Merkt je Einsatz, wann zuletzt auf diesem Gerät auf die Lage geschaut wurde, und die
/// gewählte Bezugsart. Nur auf diesem Gerät (Gerätedokument, nicht abgeglichen).
@MainActor
@Observable
final class WhatsNewTracker {
    private struct Seen: Codable { var lastSeen: Date }
    private struct Preference: Codable { var reference: ChangeReference }

    @ObservationIgnored private let repository: (any DocumentRepository)?
    private var seen: [MissionID: Date] = [:]
    private var loadedReference: ChangeReference?

    init(repository: (any DocumentRepository)?) {
        self.repository = repository
    }

    private static let referenceKey = DocumentKey(rawValue: "whatsNew/reference")
    private static func seenKey(_ mission: MissionID) -> DocumentKey {
        DocumentKey(rawValue: "whatsNew/\(mission.rawValue.uuidString)")
    }

    /// Gewählte Bezugsart (Standard: letzter Blick).
    var reference: ChangeReference {
        get {
            if let loadedReference { return loadedReference }
            return (try? repository?.document(Preference.self, key: Self.referenceKey))?.reference ?? .lastSeen
        }
        set {
            loadedReference = newValue
            try? repository?.saveDocument(Preference(reference: newValue), key: Self.referenceKey, at: Date())
        }
    }

    /// Letzter Blick auf die Lage dieses Einsatzes; `nil` = noch nie.
    func lastSeen(_ mission: MissionID) -> Date? {
        if let cached = seen[mission] { return cached }
        return (try? repository?.document(Seen.self, key: Self.seenKey(mission)))?.lastSeen
    }

    func markSeen(_ mission: MissionID, at date: Date) {
        if let previous = lastSeen(mission), previous >= date { return }
        seen[mission] = date
        try? repository?.saveDocument(Seen(lastSeen: date), key: Self.seenKey(mission), at: date)
    }
}

enum WhatsNewNavigation {
    /// Wohin ein Tipp auf eine Änderung führt.
    static func target(_ subject: LogSubject?) -> OpenItem.Target? {
        switch subject {
        case .patient(let id)?: .patient(id)
        case .unit?, .section?: .section(.organisation)
        case .journalEntry?: .section(.journal)
        case .mapObject?: .section(.map)
        case .message?: .messages
        case .mission?, nil: nil
        }
    }

    static func symbol(_ kind: MissionChanges.Item.Kind) -> String {
        switch kind {
        case .newPatient: "person.badge.plus"
        case .triageChange: "arrow.up.arrow.down"
        case .departure: "car.side.arrowtriangle.right"
        case .release: "figure.walk"
        case .unitArrived, .unitNew: "checkmark.circle"
        case .unitRequested: "clock.badge.questionmark"
        case .situationReport: "antenna.radiowaves.left.and.right"
        case .message: "bubble.left"
        case .journal: "book.closed"
        case .mapObject: "map"
        }
    }

    /// „seit 14:20“ bzw. „seit Einsatzbeginn“.
    static func sinceText(_ since: Date, state: MissionState) -> String {
        since <= state.mission.startedAt
            ? "seit Einsatzbeginn"
            : "seit \(since.formatted(date: .omitted, time: .shortened))"
    }
}

/// Karte oben im Lage-Cockpit: Kurzfassung, die wichtigsten Änderungen, „Gesehen“.
struct WhatsNewCard: View {
    let store: MissionStore
    let now: Date
    let onTarget: (OpenItem.Target) -> Void

    @Environment(WhatsNewTracker.self) private var tracker: WhatsNewTracker?
    @Environment(\.scenePhase) private var scenePhase
    /// Bezugspunkt dieses Besuchs: beim Öffnen der Lage festgehalten, damit die Liste
    /// beim Hinschauen nicht verschwindet.
    @State private var visitReference: Date?
    @State private var reference: ChangeReference = .lastSeen
    @State private var showsAll = false

    static let visibleRows = 5

    private var since: Date {
        let lastSeen = visitReference ?? tracker?.lastSeen(store.missionID)
        return MissionChanges.start(of: reference, lastSeen: lastSeen, state: store.state, now: now)
    }

    var body: some View {
        let changes = MissionChanges.collect(store.state, since: since, now: now)
        VStack(alignment: .leading, spacing: 0) {
            header(changes)
            if !changes.isEmpty {
                ForEach(changes.items.prefix(Self.visibleRows)) { item in
                    Divider().padding(.leading, Spacing.xl)
                    WhatsNewRow(item: item) { open(item) }
                }
                if changes.items.count > Self.visibleRows {
                    Divider()
                    Button {
                        showsAll = true
                    } label: {
                        Label("Alle \(changes.items.count) Änderungen", systemImage: "list.bullet")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: TouchTarget.minimum, alignment: .leading)
                            .padding(.horizontal, Spacing.xl)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .onAppear {
            reference = tracker?.reference ?? .lastSeen
            visitReference = tracker?.lastSeen(store.missionID)
        }
        .onDisappear { markSeen() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: markSeen()
            case .active: visitReference = tracker?.lastSeen(store.missionID)
            default: break
            }
        }
        .sheet(isPresented: $showsAll) {
            WhatsNewSheet(store: store, changes: changes) { target in
                showsAll = false
                onTarget(target)
            }
            .formSheet()
        }
    }

    /// iPhone: Knöpfe neben die Überschrift, Kurzfassung darunter in voller Breite.
    private func header(_ changes: MissionChanges) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    HStack(spacing: Spacing.s) {
                        titleText
                        alertLabel(changes)
                    }
                    summaryText(changes)
                }
                .frame(minWidth: 360, alignment: .leading)
                Spacer(minLength: Spacing.s)
                referenceMenu
                seenButton(changes)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.s) {
                    titleText
                    Spacer(minLength: Spacing.xs)
                    referenceMenu
                    seenButton(changes)
                }
                alertLabel(changes)
                summaryText(changes)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, changes.isEmpty ? Spacing.m : Spacing.l)
    }

    private var titleText: some View {
        Text("Was ist neu?")
            .font(.title2.weight(.bold))
            .lineLimit(1)
            .fixedSize()
    }

    @ViewBuilder
    private func alertLabel(_ changes: MissionChanges) -> some View {
        if changes.alertCount > 0 {
            Label("\(changes.alertCount) wichtig", systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(StatusText.critical)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func summaryText(_ changes: MissionChanges) -> some View {
        Text("\(changes.summary) – \(WhatsNewNavigation.sinceText(changes.since, state: store.state))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func seenButton(_ changes: MissionChanges) -> some View {
        if reference == .lastSeen && !changes.isEmpty {
            Button {
                markSeen()
                visitReference = now
                Haptics.success()
            } label: {
                Label("Gesehen", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minHeight: TouchTarget.minimum)
            }
            .buttonStyle(.bordered)
            .hoverEffect(.highlight)
            .accessibilityHint("Merkt sich jetzt als letzten Blick.")
        }
    }

    private var referenceMenu: some View {
        Menu {
            Picker("Zeitraum", selection: Binding(get: { reference }, set: { choose($0) })) {
                ForEach(ChangeReference.choices, id: \.self) { choice in
                    Text(choice.title).tag(choice)
                }
            }
        } label: {
            Label("Zeitraum", systemImage: "clock.arrow.circlepath")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
        }
        .hoverEffect(.highlight)
        .accessibilityLabel("Zeitraum: \(reference.title)")
    }

    private func choose(_ choice: ChangeReference) {
        reference = choice
        tracker?.reference = choice
    }

    private func markSeen() {
        tracker?.markSeen(store.missionID, at: Date())
    }

    private func open(_ item: MissionChanges.Item) {
        guard let target = WhatsNewNavigation.target(item.subject) else { return }
        onTarget(target)
    }
}

/// Eine Änderung: Symbol bzw. SK-Abzeichen, Text, Uhrzeit.
struct WhatsNewRow: View {
    let item: MissionChanges.Item
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                Group {
                    if let triage = item.triage {
                        TriageBadge(triage, size: .small)
                    } else {
                        Image(systemName: WhatsNewNavigation.symbol(item.kind))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(item.isAlert ? StatusText.critical : Color.secondary)
                    }
                }
                .frame(width: 48)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(item.title)
                        .font(.body.weight(item.isAlert ? .semibold : .regular))
                        .foregroundStyle(item.isAlert ? StatusText.critical : Color.primary)
                    if let detail = item.detail {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: Spacing.s)
                Text(item.at.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Spacing.xl)
            .frame(maxWidth: .infinity, minHeight: TouchTarget.comfortable, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(WhatsNewNavigation.target(item.subject) == nil)
        .accessibilityElement(children: .combine)
    }
}

/// Alle Änderungen des Zeitraums, darunter das Protokoll desselben Zeitraums.
struct WhatsNewSheet: View {
    let store: MissionStore
    let changes: MissionChanges
    let onTarget: (OpenItem.Target) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let log = store.state.visibleLog.filter { $0.timestamp > changes.since }.reversed()
        NavigationStack {
            List {
                Section {
                    ForEach(changes.items) { item in
                        WhatsNewRow(item: item) { open(item.subject) }
                            .listRowInsets(EdgeInsets())
                    }
                } header: {
                    Text(changes.summary)
                }
                if !log.isEmpty {
                    Section {
                        ForEach(Array(log)) { entry in
                            Button { open(entry.subject) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                                    Text(entry.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(entry.message)
                                        .foregroundStyle(Color.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(minHeight: TouchTarget.minimum)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Protokoll im selben Zeitraum")
                    }
                }
            }
            .navigationTitle("Was ist neu? – \(WhatsNewNavigation.sinceText(changes.since, state: store.state))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.fontWeight(.bold) }
            }
        }
    }

    private func open(_ subject: LogSubject?) {
        guard let target = WhatsNewNavigation.target(subject) else { return }
        onTarget(target)
    }
}
