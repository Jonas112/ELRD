import Foundation
import ELRDDomain

// MARK: - Führungsspanne (Schritt 164, I-176, E146)

/// Wer führt: die Einsatzleitung oder eine Abschnittsleitung.
public enum SpanLeader: Hashable, Sendable {
    case missionLead
    case section(SectionID)

    /// Kennung für offene Punkte und Mitteilungen.
    public var key: String {
        switch self {
        case .missionLead: "lead"
        case .section(let id): id.rawValue.uuidString
        }
    }
}

/// Vorschlag, wie die Führungsspanne wieder passt.
public enum SpanSuggestion: Equatable, Sendable {
    /// Abschnitt teilen: diese Einheiten in einen neuen Abschnitt mit eigener Leitung.
    case split(source: SectionID, name: String, units: [UnitID])
    /// Abschnitt ohne Leitung: Abschnittsleitung einsetzen – dann führt die Einsatzleitung nur noch sie.
    case appointLeader(SectionID)
    /// Zu viele Abschnitte: zusammenfassen oder eine Führungsebene (Unterabschnitte) einziehen.
    case regroupSections
    /// Einheiten ohne Abschnitt: Abschnitten zuordnen.
    case assignUnits
}

/// Zu große Führungsspanne einer Führungskraft.
public struct SpanFinding: Equatable, Sendable, Identifiable {
    public let leader: SpanLeader
    /// „Einsatzleitung“ bzw. Name des Abschnitts.
    public let leaderTitle: String
    /// Direkt Unterstellte (Abschnittsleitungen zählen je 1, Einheiten je 1).
    public let count: Int
    public let limit: Int
    /// Kurzbeschreibung der Unterstellten, z. B. „3 Abschnitte, 4 Einheiten ohne Abschnittsleitung“.
    public let breakdown: String
    public let suggestion: SpanSuggestion

    public var id: String { leader.key }

    /// Text des Vorschlags (für offene Punkte und das Blatt).
    public var suggestionText: String {
        switch suggestion {
        case .split(_, let name, let units):
            return "Abschnitt teilen: z. B. \(units.count) Einheiten in „\(name)“ mit eigener Leitung"
        case .appointLeader:
            return "Abschnittsleitung einsetzen – dann führt die Einsatzleitung nur noch diese"
        case .regroupSections:
            return "Abschnitte zusammenfassen oder Unterabschnitte bilden"
        case .assignUnits:
            return "Einheiten Abschnitten mit Leitung zuordnen"
        }
    }
}

/// Führungsspanne: wie viele Einheiten bzw. Abschnittsleitungen eine Führungskraft direkt
/// führt. Gezählt werden nur tatsächliche Fahrzeuge (keine Platzhalter), alle Abschnitte
/// einschließlich Initialabschnitt (Jonas). Ohne Abschnittsleitung führt die Einsatzleitung
/// die Einheiten des Abschnitts selbst.
public enum SpanOfControl {
    public static func findings(_ state: MissionState, limit: Int) -> [SpanFinding] {
        guard limit > 0, !state.mission.isClosed else { return [] }
        let sections = state.activeSections
        let units = state.activeUnits.filter { !$0.isPlaceholder }
        let initial = sections.first(where: \.isInitial)?.id
        let known = Set(sections.map(\.id))
        func sectionID(of unit: MissionUnit) -> SectionID? {
            if let id = unit.sectionID, known.contains(id) { return id }
            return initial
        }
        let members = Dictionary(grouping: units, by: sectionID)
        var result: [SpanFinding] = []

        // Einsatzleitung: Abschnittsleitungen + Einheiten in Abschnitten ohne Leitung + ohne Abschnitt.
        let led = sections.filter(\.hasLeader)
        let unled = sections.filter { !$0.hasLeader }
        let unledUnits = unled.reduce(0) { $0 + (members[$1.id]?.count ?? 0) }
        let loose = members[nil]?.count ?? 0
        let leadCount = led.count + unledUnits + loose
        if leadCount > limit {
            var parts: [String] = []
            if !led.isEmpty { parts.append(led.count == 1 ? "1 Abschnittsleitung" : "\(led.count) Abschnittsleitungen") }
            if unledUnits > 0 { parts.append("\(unledUnits) Einheiten in Abschnitten ohne Leitung") }
            if loose > 0 { parts.append("\(loose) Einheiten ohne Abschnitt") }
            let biggest = unled.max { (members[$0.id]?.count ?? 0) < (members[$1.id]?.count ?? 0) }
            let suggestion: SpanSuggestion
            if let biggest, (members[biggest.id]?.count ?? 0) >= 2 {
                suggestion = .appointLeader(biggest.id)
            } else if loose >= 2 {
                suggestion = .assignUnits
            } else {
                suggestion = .regroupSections
            }
            result.append(SpanFinding(leader: .missionLead, leaderTitle: "Einsatzleitung", count: leadCount, limit: limit,
                                      breakdown: parts.joined(separator: ", "), suggestion: suggestion))
        }

        // Abschnittsleitungen: ihre Einheiten.
        for section in led {
            let own = members[section.id] ?? []
            guard own.count > limit else { continue }
            let (name, picked) = splitProposal(section: section, units: own, limit: limit)
            result.append(SpanFinding(
                leader: .section(section.id), leaderTitle: section.name, count: own.count, limit: limit,
                breakdown: ForceOverview.summary(Dictionary(grouping: own, by: \.type).mapValues(\.count)),
                suggestion: .split(source: section.id, name: name, units: picked)
            ))
        }
        return result
    }

    /// Welche Einheiten zusammen in einen neuen Abschnitt passen: die größte Gruppe
    /// gleichen Typs, wenn danach beide Teile in die Spanne passen; sonst die Hälfte,
    /// nach Typ sortiert (gleiche Typen bleiben beieinander).
    static func splitProposal(section: MissionSection, units: [MissionUnit], limit: Int) -> (String, [UnitID]) {
        let byType = Dictionary(grouping: units, by: \.type)
        // Größte Gruppe; bei Gleichstand der kleinere Typ (stabil).
        if let best = byType.max(by: { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }),
           best.value.count >= 2, best.value.count <= limit, units.count - best.value.count <= limit, best.value.count < units.count {
            return ("\(section.name) – \(best.key.shortName)", best.value.map(\.id))
        }
        let sorted = units.sorted { ($0.type.rawValue, $0.displayName) < ($1.type.rawValue, $1.displayName) }
        let half = (units.count + 1) / 2
        return ("\(section.name) 2", sorted.suffix(half).map(\.id))
    }
}

public extension MissionSection {
    /// Abschnitt mit eingetragener Leitung (Name oder Rufname).
    var hasLeader: Bool {
        !(leaderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(leaderCallsign ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Teilt einen Abschnitt (Schritt 164): neuer Abschnitt mit Leitung, die gewählten
/// Einheiten wechseln dorthin – in einem Schritt (ein Protokolleintrag je Einheit).
public struct SplitSection: MissionCommand {
    public let name: String
    public let unitIDs: [UnitID]
    public let leaderName: String
    public let leaderCallsign: String
    public let radioChannel: String

    public init(name: String, unitIDs: [UnitID], leaderName: String = "", leaderCallsign: String = "", radioChannel: String = "") {
        self.name = name
        self.unitIDs = unitIDs
        self.leaderName = leaderName
        self.leaderCallsign = leaderCallsign
        self.radioChannel = radioChannel
    }

    @discardableResult
    public func execute(_ draft: inout MissionDraft) throws -> MissionSection {
        guard !unitIDs.isEmpty else { throw CommandError.invalid("Bitte mindestens eine Einheit wählen.") }
        let section = try AddSection(name: name, makeInitial: false).execute(&draft)
        for unit in unitIDs { try MoveUnit(unitID: unit, to: section.id).execute(&draft) }
        if !(leaderName.trimmed.isEmpty && leaderCallsign.trimmed.isEmpty && radioChannel.trimmed.isEmpty) {
            try SetSectionLeader(sectionID: section.id, name: leaderName, callsign: leaderCallsign, radioChannel: radioChannel).execute(&draft)
        }
        return draft.get(MissionSection.self, id: section.id) ?? section
    }
}

// MARK: - Verpflegung (Schritt 165, I-177)

public extension MissionState {
    /// Personalstärke für die Verpflegung: eingetragene Besatzungen, für Fahrzeuge ohne
    /// Angabe die angenommene Besatzung (Platzhalter zählen nicht – sie sind noch nicht da).
    func cateringPersons(settings: CateringSettings) -> (total: Int, estimated: Int) {
        let real = activeUnits.filter { !$0.isPlaceholder }
        let known = real.compactMap(\.crewCount).filter { $0 > 0 }.reduce(0, +)
        let estimated = real.filter { ($0.crewCount ?? 0) <= 0 }.count * max(0, settings.assumedCrewPerUnit)
        return (known + estimated, estimated)
    }

    /// Fällige Verpflegung (leer bei beendetem Einsatz).
    func cateringDue(now: Date, settings: CateringSettings) -> [CateringDue] {
        guard !mission.isClosed else { return [] }
        return CateringPlanner.due(
            startedAt: mission.startedAt,
            now: now,
            persons: cateringPersons(settings: settings).total,
            requests: mission.cateringRequests ?? [],
            weather: mission.weather,
            settings: settings
        )
    }
}

/// Vermerkt eine Verpflegungsanforderung (Einsatz + Tagebuch). Die nächste Stufe
/// gleicher Art zählt ab jetzt.
public struct RecordCateringRequest: MissionCommand {
    public let stage: CateringStage
    public let persons: Int
    public let liters: Int?
    /// Text der Anforderung fürs Tagebuch.
    public let text: String

    public init(stage: CateringStage, persons: Int, liters: Int?, text: String) {
        self.stage = stage
        self.persons = persons
        self.liters = liters
        self.text = text
    }

    @discardableResult
    public func execute(_ draft: inout MissionDraft) throws -> CateringRequest {
        guard persons > 0 else { throw CommandError.invalid("Bitte die Zahl der Einsatzkräfte angeben.") }
        let request = CateringRequest(stage: stage, requestedAt: draft.context.now, persons: persons, liters: liters)
        try draft.updateMission { $0.cateringRequests = ($0.cateringRequests ?? []) + [request] }
        let body = text.trimmed.isEmpty ? "\(stage.title) für \(persons) Einsatzkräfte angefordert." : text.trimmed
        _ = try draft.addJournalEntry(text: "Verpflegung angefordert: \(body)", origin: .automatic)
        draft.log(.mission, "Verpflegung angefordert: \(stage.title), \(persons) Kräfte", subject: .mission(draft.missionID))
        return request
    }
}

/// Wetter am Einsatzort setzen (Apple Wetter oder von Hand). Automatische Werte
/// überschreiben keine Angabe von Hand; Protokoll nur, wenn sich die Belastung ändert.
public struct SetMissionWeather: MissionCommand {
    public let weather: MissionWeather?
    /// `true`: Wert vom Wetterdienst – nur übernehmen, wenn nichts von Hand gesetzt ist.
    public let isAutomatic: Bool
    public let settings: CateringSettings

    public init(_ weather: MissionWeather?, isAutomatic: Bool, settings: CateringSettings = CateringSettings()) {
        self.weather = weather
        self.isAutomatic = isAutomatic
        self.settings = settings
    }

    public func execute(_ draft: inout MissionDraft) throws {
        let before = draft.mission.weather
        if isAutomatic, before?.isManual == true { return }
        guard before != weather else { return }
        // Kleine Schwankungen nicht abgleichen.
        if isAutomatic, let old = before?.temperatureCelsius, let new = weather?.temperatureCelsius,
           abs(old - new) < 1, before?.stress(settings: settings) == weather?.stress(settings: settings),
           let observed = weather?.observedAt, let previous = before?.observedAt, observed.timeIntervalSince(previous) < 3 * 3600 {
            return
        }
        let target = weather
        try draft.updateMission { $0.weather = target }
        let oldStress = before?.stress(settings: settings) ?? .normal
        let newStress = weather?.stress(settings: settings) ?? .normal
        if oldStress != newStress || !isAutomatic {
            let source = weather == nil ? "zurückgesetzt" : (weather?.isManual == true ? "von Hand" : "Apple Wetter")
            draft.log(.mission, "Witterung: \(newStress.displayName) (\(source))", subject: .mission(draft.missionID))
        }
    }
}
