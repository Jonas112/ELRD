import Foundation
import ELRDDomain
import ELRDStore

/// Ein offener Punkt in der Lage: etwas, das jetzt jemand erledigen sollte.
///
/// Die Lage zeigt keine bloßen Zahlen, sondern das Dringendste zuerst –
/// mit einem Knopf, der direkt dorthin führt.
public struct OpenItem: Identifiable, Equatable, Sendable {
    public enum Kind: Int, Comparable, Sendable {
        // Reihenfolge = Dringlichkeit.
        case criticalWithoutTransport
        case criticalNotRegistered
        /// Lage übersteigt das alarmierte Stichwort (Schritt 158).
        case alarmEscalation
        /// Lagemeldung an die ILS fällig (Schritt 69).
        case situationReportDue
        case notTriaged
        /// Übergabe an einen Abschnitt wartet auf Annahme (Schritt 160).
        case handoverPending
        case urgentWithoutTransport
        /// SK 3 wartet zu lange ohne Transportmittel (Schritt 69).
        case longWait
        /// Klinik über ihrem Kontingent (Schritt 71).
        case hospitalOverloaded
        /// Führungsspanne überschritten (Schritt 164).
        case spanOfControl
        /// Nachsichtung fällig (Schritt 95).
        case retriageDue
        /// Erwartetes Eintreffen überschritten (Schritt 92).
        case arrivalOverdue
        /// Platzhalter seit langem ohne Fahrzeug (Schritt 69).
        case placeholderOverdue
        /// Verpflegung der eigenen Kräfte fällig (Schritt 165).
        case cateringDue
        case placeholderUnits
        case unreadMessages

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }

        /// Stabiler Schlüssel für Einstellungen und Kennungen (unabhängig von der Reihenfolge).
        public var key: String {
            switch self {
            case .criticalWithoutTransport: "criticalWithoutTransport"
            case .criticalNotRegistered: "criticalNotRegistered"
            case .alarmEscalation: "alarmEscalation"
            case .situationReportDue: "situationReportDue"
            case .notTriaged: "notTriaged"
            case .handoverPending: "handoverPending"
            case .urgentWithoutTransport: "urgentWithoutTransport"
            case .longWait: "longWait"
            case .hospitalOverloaded: "hospitalOverloaded"
            case .spanOfControl: "spanOfControl"
            case .retriageDue: "retriageDue"
            case .arrivalOverdue: "arrivalOverdue"
            case .placeholderOverdue: "placeholderOverdue"
            case .cateringDue: "cateringDue"
            case .placeholderUnits: "placeholderUnits"
            case .unreadMessages: "unreadMessages"
            }
        }

        /// Bezeichnung in den Einstellungen (Schritt 96).
        public var settingsTitle: String {
            switch self {
            case .criticalWithoutTransport: "SK 1 ohne Transportmittel"
            case .criticalNotRegistered: "SK 1 nicht in der Klinik angemeldet"
            case .alarmEscalation: "Alarmstichwort erhöhen"
            case .situationReportDue: "Lagemeldung fällig"
            case .notTriaged: "Patient noch ungesichtet"
            case .handoverPending: "Übergabe wartet auf Annahme"
            case .urgentWithoutTransport: "SK 2 ohne Transportmittel"
            case .longWait: "SK 3 wartet zu lange"
            case .hospitalOverloaded: "Klinik über Kontingent"
            case .spanOfControl: "Führungsspanne überschritten"
            case .retriageDue: "Nachsichtung fällig"
            case .arrivalOverdue: "Eintreffen überfällig"
            case .placeholderOverdue: "Platzhalter lange ohne Fahrzeug"
            case .cateringDue: "Verpflegung der Kräfte fällig"
            case .placeholderUnits: "Platzhalter ohne Fahrzeug"
            case .unreadMessages: "Ungelesene Nachrichten"
            }
        }

        public static let allCases: [Kind] = [
            .criticalWithoutTransport, .criticalNotRegistered, .alarmEscalation, .situationReportDue, .notTriaged,
            .handoverPending, .urgentWithoutTransport, .longWait, .hospitalOverloaded, .spanOfControl, .retriageDue, .arrivalOverdue,
            .placeholderOverdue, .cateringDue, .placeholderUnits, .unreadMessages,
        ]
    }

    public enum Target: Equatable, Sendable {
        case section(WorkspaceSection)
        /// Direkt zum Patienten.
        case patient(PatientID)
        case messages
        case situationReport
        case hospitals
        /// Stichwort erhöhen (Schritt 158): Rückfrage, dann Platzhalter und Tagebucheintrag.
        case raiseAlarm(Alarmstichwort)
        /// Führungsspanne (Schritt 164): Blatt mit Vorschlag für diese Führungskraft.
        case spanOfControl(SpanLeader)
        /// Verpflegung (Schritt 165): Blatt mit Bedarf und Anforderungstext.
        case catering
    }

    public let id: String
    public let kind: Kind
    /// SK-Abzeichen links, falls es um einen Patienten geht.
    public let triage: Sichtungskategorie?
    public let title: String
    public let detail: String
    public let actionTitle: String
    public let target: Target
    /// Seit wann der Punkt besteht (fällig), falls bekannt – für die Reaktionszeit (Schritt 166).
    public var since: Date? = nil
    /// Kennung über Zähleränderungen hinweg (Schritt 166); `nil` = `id`.
    public var trackingKey: String? = nil

    /// Offene Punkte ohne ausgeblendete Arten (Einstellungen) und ohne abgehakte (Schritt 96).
    public static func items(for state: MissionState, now: Date, reminders: ReminderSettings = ReminderSettings()) -> [OpenItem] {
        let hidden = Set(reminders.hiddenOpenItemKinds)
        let acknowledged = Set((state.mission.acknowledgedItems ?? []).map(\.id))
        return allItems(for: state, now: now, reminders: reminders)
            .filter { !hidden.contains($0.kind.key) && !acknowledged.contains($0.id) }
    }

    /// Abgehakte Punkte, die sonst noch angezeigt würden.
    public static func acknowledgedItems(for state: MissionState, now: Date, reminders: ReminderSettings = ReminderSettings()) -> [OpenItem] {
        let hidden = Set(reminders.hiddenOpenItemKinds)
        let acknowledged = Set((state.mission.acknowledgedItems ?? []).map(\.id))
        return allItems(for: state, now: now, reminders: reminders)
            .filter { !hidden.contains($0.kind.key) && acknowledged.contains($0.id) }
    }

    private static func allItems(for state: MissionState, now: Date, reminders: ReminderSettings) -> [OpenItem] {
        var items: [OpenItem] = []
        let patients = Patient.sortedByNumber(state.patients)

        // Schritt 69: Lagemeldung im Takt (ab Einsatzbeginn bzw. letzter Lagemeldung).
        if reminders.situationReportMinutes > 0, !state.mission.isClosed {
            let last = state.lastSituationReportAt ?? state.mission.startedAt
            let since = minutes(since: last, now)
            if since >= reminders.situationReportMinutes {
                items.append(OpenItem(
                    id: state.lastSituationReportAt.map { "situationReport-\(Int($0.timeIntervalSince1970))" } ?? "situationReport-start",
                    kind: .situationReportDue,
                    triage: nil,
                    title: "Lagemeldung an ILS fällig",
                    detail: state.lastSituationReportAt == nil ? "noch keine Lagemeldung, Einsatz läuft seit \(since) min" : "letzte vor \(since) min",
                    actionTitle: "Lagemeldung",
                    target: .situationReport,
                    since: last.addingTimeInterval(Double(reminders.situationReportMinutes) * 60)
                ))
            }
        }

        let tooLong = reminders.transportWaitMinutes
        for patient in patients where patient.outcome == nil {
            // Ohne RTW/KTW/RTH gilt ein Patient als „ohne Transportmittel“, auch mit NEF (E66).
            let needsTransport = !patient.hasTransportUnit(in: state.units)
            let waited = minutes(since: patient.metadata.createdAt, now)
            let overdue = tooLong > 0 && waited >= tooLong
            let problem = overdue ? "wartet zu lange" : "hat kein Transportmittel"
            switch patient.triage {
            case .sk1 where needsTransport:
                items.append(patientItem(patient, .criticalWithoutTransport, problem, waiting(patient, now), "Einheit zuweisen",
                                         since: patient.inCurrentTriageSince))
            case .sk2 where needsTransport:
                items.append(patientItem(patient, .urgentWithoutTransport, problem, waiting(patient, now), "Einheit zuweisen",
                                         since: patient.inCurrentTriageSince))
            case .sk3 where needsTransport && overdue:
                items.append(patientItem(patient, .longWait, problem, waiting(patient, now), "Einheit zuweisen",
                                         since: patient.metadata.createdAt.addingTimeInterval(Double(tooLong) * 60)))
            case .ungesichtet where patient.status == .waiting:
                items.append(patientItem(patient, .notTriaged, "noch nicht gesichtet", "angelegt vor \(minutes(since: patient.metadata.createdAt, now)) min", "Sichten",
                                         since: patient.metadata.createdAt))
            default:
                break
            }
        }
        // Schritt 160: Übergaben zwischen Abschnitten, die noch nicht angenommen sind.
        for patient in patients {
            guard let handover = patient.handover,
                  let target = state.sections.first(where: { $0.id == handover.toSectionID && !$0.metadata.isDeleted }) else { continue }
            let waited = handover.minutesWaiting(now: now)
            let overdue = reminders.handoverMinutes > 0 && waited >= reminders.handoverMinutes
            items.append(OpenItem(
                id: "\(overdue ? "handoverOverdue" : "handover")-\(patient.id.rawValue.uuidString)-\(Int(handover.startedAt.timeIntervalSince1970))",
                kind: .handoverPending,
                triage: patient.triage,
                title: overdue
                    ? "\(patient.displayName): Übergabe seit \(waited) min nicht angenommen"
                    : "\(patient.displayName) an „\(target.name)“ übergeben",
                detail: overdue ? "„\(target.name)“ nachfragen – der Patient gilt als unterwegs" : "wartet auf Annahme durch „\(target.name)“",
                actionTitle: "Patient öffnen",
                target: .patient(patient.id)
            ))
        }

        for patient in patients where patient.triage == .sk1 && patient.status != .released {
            if let destination = patient.destination, patient.registrationState != .angemeldet {
                items.append(patientItem(
                    patient, .criticalNotRegistered, "an Klinik noch nicht angemeldet",
                    "\(destination.name) · \(patient.registrationState.displayName)", "Anmelden"
                ))
            }
        }

        // Schritt 158: Lage übersteigt das alarmierte Stichwort.
        if !state.mission.isClosed, let suggestion = Self.escalation(for: state, reminders: reminders) {
            items.append(Self.item(for: suggestion))
        }

        // Schritt 164: Führungsspanne.
        for finding in SpanOfControl.findings(state, limit: reminders.spanOfControlLimit) {
            items.append(Self.item(for: finding))
        }

        for load in HospitalDistribution.loads(state) where !load.overloadedTriages.isEmpty {
            let detail = load.overloadedTriages.map { triage in
                "\(triage.shortName) \(load.counts[triage] ?? 0) von \(load.quota?.limit(for: triage) ?? 0)"
            }
            items.append(OpenItem(
                id: "hospital-\(load.id)-\(detail.joined(separator: ","))",
                kind: .hospitalOverloaded,
                triage: nil,
                title: "\(load.name) über Kontingent",
                detail: detail.joined(separator: ", "),
                actionTitle: "Kliniken",
                target: .hospitals,
                trackingKey: "hospital-\(load.id)"
            ))
        }

        // Schritt 95: Nachsichtung je Kategorie nach Frist.
        if !state.mission.isClosed {
            for patient in patients where patient.outcome == nil {
                let limit = reminders.retriageMinutes(for: patient.triage)
                guard limit > 0, let last = patient.lastTriagedAt else { continue }
                let since = minutes(since: last, now)
                guard since >= limit else { continue }
                items.append(OpenItem(
                    id: "retriage-\(patient.id.rawValue.uuidString)-\(Int(last.timeIntervalSince1970))",
                    kind: .retriageDue,
                    triage: patient.triage,
                    title: "\(patient.displayName) Nachsichtung fällig",
                    detail: "zuletzt gesichtet vor \(since) min (\(patient.triage.shortName))",
                    actionTitle: "Patient öffnen",
                    target: .patient(patient.id),
                    since: last.addingTimeInterval(Double(limit) * 60)
                ))
            }
        }

        // Schritt 92: Eintreffen überfällig (Platzhalter oder Status 3 mit erwarteter Zeit).
        for unit in state.activeUnits where unit.isArrivalOverdue(now: now) {
            guard let expected = unit.expectedArrival else { continue }
            items.append(OpenItem(
                id: "arrival-\(unit.id.rawValue.uuidString)-\(Int(expected.timeIntervalSince1970))",
                kind: .arrivalOverdue,
                triage: nil,
                title: "\(unit.displayName) noch nicht eingetroffen",
                detail: "erwartet \(expected.formatted(date: .omitted, time: .shortened)) Uhr, seit \(minutes(since: expected, now)) min überfällig – bei der ILS nachfragen",
                actionTitle: "Einheiten",
                target: .section(.organisation),
                since: expected
            ))
        }

        let placeholders = state.activeUnits.filter(\.isPlaceholder)
        // Mit erwarteter Zeit zählt diese (oben), nicht die Wartezeit seit Anforderung.
        let overdue = reminders.placeholderMinutes > 0
            ? placeholders.filter { !$0.isAwaitingArrival && minutes(since: $0.metadata.createdAt, now) >= reminders.placeholderMinutes }
            : []
        if let oldest = overdue.min(by: { $0.metadata.createdAt < $1.metadata.createdAt }) {
            items.append(OpenItem(
                id: "placeholdersOverdue-\(overdue.count)",
                kind: .placeholderOverdue,
                triage: nil,
                title: overdue.count == 1 ? "1 Platzhalter seit \(minutes(since: oldest.metadata.createdAt, now)) min ohne Fahrzeug" : "\(overdue.count) Platzhalter lange ohne Fahrzeug",
                detail: "bei der ILS nachfragen – ältester seit \(minutes(since: oldest.metadata.createdAt, now)) min",
                actionTitle: "Fahrzeug eintragen",
                target: .section(.organisation),
                since: oldest.metadata.createdAt.addingTimeInterval(Double(reminders.placeholderMinutes) * 60),
                trackingKey: Kind.placeholderOverdue.key
            ))
        }

        // Schritt 165: Verpflegung der eigenen Kräfte.
        for due in state.cateringDue(now: now, settings: reminders.catering) {
            items.append(Self.item(for: due, startedAt: state.mission.startedAt, now: now))
        }
        let recent = placeholders.filter { unit in !overdue.contains { $0.id == unit.id } }
        if !recent.isEmpty {
            let placeholders = recent
            let summary = Dictionary(grouping: placeholders, by: \.type)
                .sorted { $0.key.rawValue < $1.key.rawValue }
                .map { "\($0.value.count) \($0.key.shortName)" }
                .joined(separator: ", ")
            items.append(OpenItem(
                id: "placeholders-\(recent.count)",
                kind: .placeholderUnits,
                triage: nil,
                title: placeholders.count == 1 ? "1 Platzhalter ohne Fahrzeug" : "\(placeholders.count) Platzhalter ohne Fahrzeug",
                detail: summary,
                actionTitle: "Fahrzeug eintragen",
                target: .section(.organisation)
            ))
        }

        let unread = state.unreadMessageCount
        if unread > 0 {
            items.append(OpenItem(
                id: "messages-\(unread)",
                kind: .unreadMessages,
                triage: nil,
                title: unread == 1 ? "1 Nachricht nicht gelesen" : "\(unread) Nachrichten nicht gelesen",
                detail: "Nachrichten",
                actionTitle: "Lesen",
                target: .messages
            ))
        }

        // Stabil sortieren: erst Dringlichkeit, innerhalb gleicher Art die Patientenreihenfolge.
        return items.enumerated()
            .sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }
            .map(\.element)
    }

    /// Vorschlag zur Hochstufung mit den eingestellten Schwellen.
    public static func escalation(for state: MissionState, reminders: ReminderSettings) -> AlarmEscalation? {
        let counts = AlarmEscalation.counts(state.patients)
        return AlarmEscalation.evaluate(
            current: state.mission.alarmstichwort,
            patients: counts.patients,
            critical: counts.critical,
            thresholds: reminders.effectiveAlarmThresholds
        )
    }

    static func item(for escalation: AlarmEscalation) -> OpenItem {
        let current = escalation.current.rawValue
        if let suggested = escalation.suggested {
            let added = suggested.additionalSummary(from: escalation.current)
            let beyond = escalation.exceedsHighest ? " – reicht auch nicht, MANV-Alarmierung bei der ILS prüfen" : ""
            return OpenItem(
                id: "alarmEscalation-\(current)-\(suggested.rawValue)",
                kind: .alarmEscalation,
                triage: nil,
                title: "\(suggested.rawValue) auslösen?",
                detail: "\(escalation.situationText) – mehr, als \(current) abdeckt\(added.isEmpty ? "" : "; zusätzlich \(added)")\(beyond)",
                actionTitle: "\(suggested.rawValue) auslösen",
                target: .raiseAlarm(suggested),
                trackingKey: "alarmEscalation-\(current)"
            )
        }
        return OpenItem(
            id: "alarmEscalation-\(current)-beyond",
            kind: .alarmEscalation,
            triage: nil,
            title: "Lage übersteigt \(current)",
            detail: "\(escalation.situationText) – MANV-Alarmierung bei der ILS prüfen, Nachforderung planen",
            actionTitle: "Einheiten",
            target: .section(.organisation),
            trackingKey: "alarmEscalation-\(current)"
        )
    }

    /// Schritt 164: zu große Führungsspanne mit Vorschlag.
    static func item(for finding: SpanFinding) -> OpenItem {
        let who = finding.leader == .missionLead ? "Einsatzleitung" : "Abschnitt „\(finding.leaderTitle)“"
        let action: String
        switch finding.suggestion {
        case .split: action = "Abschnitt teilen"
        case .appointLeader: action = "Leitung einsetzen"
        case .regroupSections, .assignUnits: action = "Vorschlag"
        }
        return OpenItem(
            id: "span-\(finding.leader.key)-\(finding.count)",
            kind: .spanOfControl,
            triage: nil,
            title: "\(who) führt \(finding.count) direkt",
            detail: "mehr als \(finding.limit) (\(finding.breakdown)) – \(finding.suggestionText)",
            actionTitle: action,
            target: .spanOfControl(finding.leader),
            trackingKey: "span-\(finding.leader.key)"
        )
    }

    /// Schritt 165: fällige Verpflegung. Ohne Temperaturwert (der steht mit Quellenangabe im Blatt).
    static func item(for due: CateringDue, startedAt: Date, now: Date) -> OpenItem {
        let duration = max(0, Int(now.timeIntervalSince(startedAt) / 60))
        let running = duration >= 60 ? "\(duration / 60) h \(duration % 60) min" : "\(duration) min"
        var detail = "Einsatz läuft seit \(running)"
        switch due.stage {
        case .drinks:
            detail += " · ca. \(due.liters ?? 0) l für \(due.hours) h"
        case .meal:
            detail += " · Anforderung beim Verpflegungstrupp"
        }
        switch due.stress {
        case .heat: detail += " · Hitze"
        case .cold: detail += " · Kälte, warme Getränke"
        case .normal: break
        }
        return OpenItem(
            id: "catering-\(due.id)",
            kind: .cateringDue,
            triage: nil,
            title: "\(due.stage.title) für \(due.persons) Kräfte anfordern",
            detail: detail,
            actionTitle: "Verpflegung",
            target: .catering,
            since: due.dueAt
        )
    }

    private static func patientItem(
        _ patient: Patient,
        _ kind: Kind,
        _ problem: String,
        _ detail: String,
        _ action: String,
        since: Date? = nil
    ) -> OpenItem {
        OpenItem(
            id: "\(kind.key)-\(patient.id.rawValue.uuidString)",
            kind: kind,
            triage: patient.triage,
            title: "\(patient.displayName) \(problem)",
            detail: detail,
            actionTitle: action,
            target: .patient(patient.id),
            since: since
        )
    }

    private static func waiting(_ patient: Patient, _ now: Date) -> String {
        "wartet seit \(minutes(since: patient.metadata.createdAt, now)) min"
    }

    private static func minutes(since date: Date, _ now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(date) / 60))
    }
}

public extension OpenItem {
    /// Kennung für die Reaktionszeit (Schritt 166); `nil` = nicht auswerten (reine Zustände
    /// wie ungelesene Nachrichten oder wartende Platzhalter).
    var responseKey: String? {
        switch kind {
        case .unreadMessages, .placeholderUnits: nil
        default: trackingKey ?? id
        }
    }
}

private extension Patient {
    /// Seit wann der Patient in seiner jetzigen Kategorie ist (Beginn der letzten Folge
    /// gleicher Einträge im Sichtungsverlauf).
    var inCurrentTriageSince: Date {
        var since: Date?
        for change in effectiveTriageHistory {
            if change.triage == triage {
                if since == nil { since = change.at }
            } else {
                since = nil
            }
        }
        return max(since ?? metadata.createdAt, metadata.createdAt)
    }
}

public extension OpenItem {
    /// Für das Protokoll: Art und ggf. Patientennummer, ohne Namen (Schritt 96).
    func protocolDescription(in state: MissionState) -> String {
        if case .patient(let id) = target, let patient = state.patients.first(where: { $0.id == id }) {
            return "\(kind.settingsTitle) – Patient \(patient.number)"
        }
        return kind.settingsTitle
    }
}

// MARK: - Gruppen (Schritt 129, Lage-Cockpit)

/// Eintrag der Liste „Offene Punkte“: einzeln oder als Gruppe gleicher Art.
public enum OpenItemEntry: Identifiable, Equatable, Sendable {
    case single(OpenItem)
    case group(OpenItemGroup)

    public var id: String {
        switch self {
        case .single(let item): item.id
        case .group(let group): group.id
        }
    }
}

/// Mehrere Punkte derselben Art („4 × SK 3 wartet zu lange“) mit einer Sammelaktion.
public struct OpenItemGroup: Identifiable, Equatable, Sendable {
    public let kind: OpenItem.Kind
    public let items: [OpenItem]

    public var id: String { "group-\(kind.key)" }
    public var triage: Sichtungskategorie? { items.first?.triage }
    public var count: Int { items.count }

    public var title: String {
        let triage = items.first?.triage.map { " \($0.shortName)" } ?? ""
        switch kind {
        case .urgentWithoutTransport, .longWait: return "\(count) Patienten\(triage) warten auf ein Transportmittel"
        case .notTriaged: return "\(count) Patienten noch ungesichtet"
        case .retriageDue: return "\(count) Nachsichtungen fällig"
        case .handoverPending: return "\(count) Übergaben warten auf Annahme"
        case .arrivalOverdue: return "\(count) Einheiten noch nicht eingetroffen"
        default: return "\(count) × \(kind.settingsTitle)"
        }
    }

    /// Nummern bzw. Namen kurz („A-6, A-7, A-8 …“).
    public func detail(numbers: [String]) -> String {
        let shown = numbers.prefix(5).joined(separator: ", ")
        return numbers.count > 5 ? "\(shown) … (+\(numbers.count - 5))" : shown
    }

    public var actionTitle: String {
        switch kind {
        case .notTriaged: "Sichten"
        case .arrivalOverdue: "Einheiten"
        default: "Zur Liste"
        }
    }

    public var target: OpenItem.Target {
        switch kind {
        case .arrivalOverdue: .section(.organisation)
        default: .section(.patients)
        }
    }
}

public extension OpenItem {
    /// Ab so vielen Punkten gleicher Art wird zusammengefasst.
    static let groupThreshold = 3

    /// SK 1 bleibt immer einzeln – nichts davon darf in einer Gruppe verschwinden.
    var isGroupable: Bool {
        switch kind {
        case .urgentWithoutTransport, .longWait, .notTriaged, .retriageDue, .arrivalOverdue, .handoverPending: true
        default: false
        }
    }

    /// Gleichartige Punkte zusammenfassen; Reihenfolge nach Dringlichkeit bleibt.
    static func grouped(_ items: [OpenItem], threshold: Int = groupThreshold) -> [OpenItemEntry] {
        var counts: [Kind: Int] = [:]
        for item in items where item.isGroupable { counts[item.kind, default: 0] += 1 }
        var emitted = Set<Kind>()
        var entries: [OpenItemEntry] = []
        for item in items {
            if item.isGroupable, (counts[item.kind] ?? 0) >= threshold {
                guard !emitted.contains(item.kind) else { continue }
                emitted.insert(item.kind)
                entries.append(.group(OpenItemGroup(kind: item.kind, items: items.filter { $0.kind == item.kind })))
            } else {
                entries.append(.single(item))
            }
        }
        return entries
    }
}
