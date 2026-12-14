import Foundation
import ELRDDomain

// MARK: - „Was ist neu?“ (Schritt 167, I-247, E149)

/// Ab wann Änderungen gesammelt werden.
public enum ChangeReference: Hashable, Codable, Sendable {
    /// Seit dem letzten Blick auf die Lage auf diesem Gerät (Standard).
    case lastSeen
    /// Seit der letzten Lagemeldung (für alle Geräte gleich).
    case lastSituationReport
    /// Die letzten n Minuten.
    case minutes(Int)

    /// Auswahl in der Oberfläche, in dieser Reihenfolge.
    public static let choices: [ChangeReference] = [.lastSeen, .lastSituationReport, .minutes(15), .minutes(30), .minutes(60)]

    public var title: String {
        switch self {
        case .lastSeen: "Seit meinem letzten Blick"
        case .lastSituationReport: "Seit der letzten Lagemeldung"
        case let .minutes(minutes): "Letzte \(minutes) Minuten"
        }
    }
}

/// Änderungen im Einsatz seit einem Zeitpunkt – kurz genug, um nach einem Gespräch
/// in 20 Sekunden wieder im Bild zu sein. Patienten erscheinen nur mit Nummer.
public struct MissionChanges: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public enum Kind: String, CaseIterable, Sendable {
            case newPatient, triageChange, departure, release
            case unitArrived, unitNew, unitRequested
            case situationReport, message, journal, mapObject
        }

        public let id: String
        public let kind: Kind
        public let at: Date
        public let title: String
        public let detail: String?
        /// SK-Abzeichen, falls es um einen Patienten geht.
        public let triage: Sichtungskategorie?
        /// Verschlechterung, neuer SK‑1-Patient, verstorben oder Warnung – hervorheben.
        public let isAlert: Bool
        /// Wohin ein Tipp führt.
        public let subject: LogSubject?
    }

    /// Beginn des Zeitraums.
    public let since: Date
    /// Neueste zuerst.
    public let items: [Item]

    public var isEmpty: Bool { items.isEmpty }

    public func count(_ kinds: Item.Kind...) -> Int {
        items.filter { kinds.contains($0.kind) }.count
    }

    /// Kurzfassung für die Kopfzeile, z. B. „3 neue Patienten (1× SK 1) · 2 SK-Änderungen · 1 Abfahrt“.
    public var summary: String {
        var parts: [String] = []
        let newPatients = items.filter { $0.kind == .newPatient }
        if !newPatients.isEmpty {
            let critical = newPatients.filter { $0.triage == .sk1 }.count
            let text = newPatients.count == 1 ? "1 neuer Patient" : "\(newPatients.count) neue Patienten"
            parts.append(critical > 0 ? "\(text) (\(critical)× SK 1)" : text)
        }
        func add(_ count: Int, _ one: String, _ many: String) {
            guard count > 0 else { return }
            parts.append(count == 1 ? "1 \(one)" : "\(count) \(many)")
        }
        add(count(.triageChange), "SK-Änderung", "SK-Änderungen")
        add(count(.departure), "Abfahrt", "Abfahrten")
        add(count(.release), "Entlassung", "Entlassungen")
        add(count(.unitArrived, .unitNew), "Einheit eingetroffen", "Einheiten eingetroffen")
        add(count(.unitRequested), "Einheit angefordert", "Einheiten angefordert")
        add(count(.situationReport), "Lagemeldung", "Lagemeldungen")
        add(count(.message), "Nachricht", "Nachrichten")
        add(count(.journal), "Tagebucheintrag", "Tagebucheinträge")
        add(count(.mapObject), "Kartenobjekt", "Kartenobjekte")
        return parts.isEmpty ? "Nichts Neues" : parts.joined(separator: " · ")
    }

    public var alertCount: Int { items.filter(\.isAlert).count }

    /// Beginn des Zeitraums für die gewählte Bezugsart. Ohne Bezugspunkt (noch nie
    /// hingeschaut, noch keine Lagemeldung) gilt der Einsatzbeginn.
    public static func start(
        of reference: ChangeReference,
        lastSeen: Date?,
        state: MissionState,
        now: Date
    ) -> Date {
        switch reference {
        case .lastSeen: lastSeen ?? state.mission.startedAt
        case .lastSituationReport: state.lastSituationReportAt ?? state.mission.startedAt
        case let .minutes(minutes): now.addingTimeInterval(-Double(minutes) * 60)
        }
    }

    /// Sammelt alle Änderungen nach `since` (ausschließlich) bis `now` (einschließlich).
    public static func collect(_ state: MissionState, since: Date, now: Date) -> MissionChanges {
        let window = { (date: Date) in date > since && date <= now }
        var items: [Item] = []

        for patient in state.patients.active where patient.mergedInto == nil {
            let number = patient.number.description
            let createdAt = patient.metadata.createdAt
            let history = patient.effectiveTriageHistory
            if window(createdAt) {
                // Kategorie bei der Anlage; spätere Änderungen erscheinen einzeln.
                let initial = history.first?.triage ?? patient.triage
                items.append(Item(
                    id: "patient-\(patient.id.rawValue)",
                    kind: .newPatient,
                    at: createdAt,
                    title: "Neuer Patient \(number)",
                    detail: initial.displayName,
                    triage: initial,
                    isAlert: initial == .sk1,
                    subject: .patient(patient.id)
                ))
            }
            for (index, change) in history.enumerated() where index > 0 && window(change.at) {
                let previous = history[index - 1].triage
                guard previous != change.triage else { continue } // Nachsichtung ohne Änderung
                items.append(Item(
                    id: "triage-\(patient.id.rawValue)-\(change.at.timeIntervalSince1970)",
                    kind: .triageChange,
                    at: change.at,
                    title: "Patient \(number): \(previous.shortName) → \(change.triage.shortName)",
                    detail: isWorsening(from: previous, to: change.triage) ? "verschlechtert" : nil,
                    triage: change.triage,
                    isAlert: isWorsening(from: previous, to: change.triage),
                    subject: .patient(patient.id)
                ))
            }
            switch patient.outcome {
            case let .transported(startedAt)? where window(startedAt):
                let units = state.units.active.filter { patient.unitIDs.contains($0.id) }.map(\.displayName)
                let target = patient.destination.map { "nach \($0.name)" }
                let detail = ([target] + [units.isEmpty ? nil : "mit " + units.joined(separator: ", ")])
                    .compactMap { $0 }.joined(separator: " ")
                items.append(Item(
                    id: "departure-\(patient.id.rawValue)",
                    kind: .departure,
                    at: startedAt,
                    title: "Patient \(number) abgefahren",
                    detail: detail.isEmpty ? nil : detail,
                    triage: patient.triage,
                    isAlert: false,
                    subject: .patient(patient.id)
                ))
            case let .released(at, _)? where window(at):
                items.append(Item(
                    id: "release-\(patient.id.rawValue)",
                    kind: .release,
                    at: at,
                    title: "Patient \(number) vor Ort entlassen",
                    detail: nil,
                    triage: patient.triage,
                    isAlert: false,
                    subject: .patient(patient.id)
                ))
            default:
                break
            }
        }

        for unit in state.units.active {
            let createdAt = unit.metadata.createdAt
            if window(createdAt) {
                items.append(Item(
                    id: "unit-\(unit.id.rawValue)",
                    kind: unit.isPlaceholder ? .unitRequested : .unitNew,
                    at: createdAt,
                    title: unit.isPlaceholder ? "\(unit.type.shortName) angefordert" : "\(unit.displayName) neu im Einsatz",
                    detail: unit.isPlaceholder ? unit.displayName : unit.type.shortName,
                    triage: nil,
                    isAlert: false,
                    subject: .unit(unit.id)
                ))
            }
            if let arrivedAt = unit.arrivedAt, window(arrivedAt) {
                items.append(Item(
                    id: "arrival-\(unit.id.rawValue)",
                    kind: .unitArrived,
                    at: arrivedAt,
                    title: "\(unit.displayName) eingetroffen",
                    detail: nil,
                    triage: nil,
                    isAlert: false,
                    subject: .unit(unit.id)
                ))
            }
        }

        // Maßgeblich ist, wann der Eintrag erfasst wurde – auch nachgetragene sind neu.
        for entry in state.journal.active where window(entry.metadata.createdAt) {
            let at = entry.metadata.createdAt
            if entry.category == .situationReport {
                items.append(Item(
                    id: "journal-\(entry.id.rawValue)",
                    kind: .situationReport,
                    at: at,
                    title: "Lagemeldung abgegeben",
                    detail: firstLine(entry.text),
                    triage: nil,
                    isAlert: false,
                    subject: .journalEntry(entry.id)
                ))
            } else if entry.origin == .manual, entry.category == nil, entry.checklistItemID == nil {
                items.append(Item(
                    id: "journal-\(entry.id.rawValue)",
                    kind: .journal,
                    at: at,
                    title: "Tagebuch \(entry.number)",
                    detail: firstLine(entry.text),
                    triage: nil,
                    isAlert: false,
                    subject: .journalEntry(entry.id)
                ))
            }
        }

        for message in state.messages.active where message.kind != .system && window(message.sentAt) {
            items.append(Item(
                id: "message-\(message.id.rawValue)",
                kind: .message,
                at: message.sentAt,
                title: message.kind == .warning ? "Warnung von \(message.senderName)" : "Nachricht von \(message.senderName)",
                detail: firstLine(message.text),
                triage: nil,
                isAlert: message.kind == .warning,
                subject: .message(message.id)
            ))
        }

        for object in state.mapObjects.active where window(object.metadata.createdAt) {
            items.append(Item(
                id: "map-\(object.id.rawValue)",
                kind: .mapObject,
                at: object.metadata.createdAt,
                title: "Neu auf der Lagekarte: \(object.displayName)",
                detail: nil,
                triage: nil,
                isAlert: false,
                subject: .mapObject(object.id)
            ))
        }

        items.sort { ($0.at, $0.id) > ($1.at, $1.id) }
        return MissionChanges(since: since, items: items)
    }

    /// Verschlechterung: neue Kategorie dringlicher (SK 3 → 2 → 1) oder „verstorben“.
    public static func isWorsening(from old: Sichtungskategorie, to new: Sichtungskategorie) -> Bool {
        if new == .verstorben { return true }
        let ranked: [Sichtungskategorie] = [.sk1, .sk2, .sk3, .unverletzt]
        guard let newRank = ranked.firstIndex(of: new) else { return false }
        guard let oldRank = ranked.firstIndex(of: old) else { return new == .sk1 }
        return newRank < oldRank
    }

    private static func firstLine(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return nil }
        return line.count > 120 ? String(line.prefix(119)) + "…" : line
    }
}
