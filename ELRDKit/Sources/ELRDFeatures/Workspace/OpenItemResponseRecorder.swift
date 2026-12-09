import Foundation
import Observation
import ELRDDomain
import ELRDPersistence
import ELRDStore

// MARK: - Reaktionszeit auf offene Punkte (Schritt 166, I-179, E148)

/// Was gerade offen bzw. abgehakt ist – als Eingabe für den Verlauf.
enum OpenItemResponseTracking {
    static func snapshot(_ state: MissionState, now: Date, reminders: ReminderSettings)
        -> (current: [OpenItemResponseLog.Current], acknowledged: Set<String>) {
        let current = OpenItem.items(for: state, now: now, reminders: reminders).compactMap { item in
            item.responseKey.map { OpenItemResponseLog.Current(key: $0, kindKey: item.kind.key, since: item.since) }
        }
        let acknowledged = Set(OpenItem.acknowledgedItems(for: state, now: now, reminders: reminders).compactMap(\.responseKey))
        return (current, acknowledged)
    }

    /// Auswertung je Art in der Reihenfolge der Dringlichkeit.
    static func stats(_ log: OpenItemResponseLog) -> [OpenItemResponseStat] {
        OpenItemResponseStat.summarize(
            log,
            order: OpenItem.Kind.allCases.map(\.key),
            titles: Dictionary(uniqueKeysWithValues: OpenItem.Kind.allCases.map { ($0.key, $0.settingsTitle) })
        )
    }

    static func documentKey(_ mission: MissionID) -> DocumentKey {
        DocumentKey(rawValue: "openItemLog/\(mission.rawValue.uuidString)")
    }
}

/// Führt je Einsatz mit, wann offene Punkte entstanden und erledigt bzw. abgehakt wurden.
/// Nur auf diesem Gerät (Gerätedokument, nicht abgeglichen, E148); in die Nachbesprechung
/// wird nur die Auswertung übernommen. Enthält keine Namen, nur Kennungen und Zeiten.
@MainActor
@Observable
final class OpenItemResponseRecorder {
    @ObservationIgnored private let repository: (any DocumentRepository)?
    private(set) var logs: [MissionID: OpenItemResponseLog] = [:]

    init(repository: (any DocumentRepository)?) {
        self.repository = repository
    }

    /// Verlauf eines Einsatzes (ohne Speichern zu verändern – auch aus `body` aufrufbar).
    func log(for mission: MissionID) -> OpenItemResponseLog {
        if let cached = logs[mission] { return cached }
        return (try? repository?.document(OpenItemResponseLog.self, key: OpenItemResponseTracking.documentKey(mission))) ?? OpenItemResponseLog()
    }

    func stats(for mission: MissionID) -> [OpenItemResponseStat] {
        OpenItemResponseTracking.stats(log(for: mission))
    }

    /// Nach jeder Änderung und im Minutentakt: neue Punkte öffnen, verschwundene schließen.
    /// Beendete Einsätze bleiben stehen (ihre Punkte gelten als „bei Einsatzende offen“).
    func record(_ state: MissionState, now: Date, settings: AppSettings) {
        guard !state.mission.isClosed else { return }
        let snapshot = OpenItemResponseTracking.snapshot(state, now: now, reminders: settings.reminders)
        var log = log(for: state.mission.id)
        guard log.update(current: snapshot.current, acknowledged: snapshot.acknowledged, now: now) else {
            if logs[state.mission.id] == nil { logs[state.mission.id] = log }
            return
        }
        logs[state.mission.id] = log
        try? repository?.saveDocument(log, key: OpenItemResponseTracking.documentKey(state.mission.id), at: now)
    }
}
