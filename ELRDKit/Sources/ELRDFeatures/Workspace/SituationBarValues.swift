import Foundation
import ELRDDomain
import ELRDStore

/// Zahlen der Lageleiste (Schritt 159): je Kachel der aktuelle Wert.
enum SituationBarValues {
    static func values(_ state: MissionState, openItemCount: Int) -> [SituationBarItem: Int] {
        var result: [SituationBarItem: Int] = [:]
        let triage = Patient.countsByTriage(state.patients)
        let status = PatientStatusCounts(patients: state.patients)
        for item in SituationBarItem.allCases {
            if let category = item.triage {
                result[item] = triage[category] ?? 0
                continue
            }
            switch item {
            case .waiting: result[item] = status.waiting
            case .inTransport: result[item] = status.inTransport
            case .freeUnits: result[item] = freeUnits(state)
            case .placeholders: result[item] = state.activeUnits.filter(\.isPlaceholder).count
            case .openItems: result[item] = openItemCount
            default: break
            }
        }
        return result
    }

    /// Reale Einheiten, denen kein offener Patient zugeordnet ist.
    static func freeUnits(_ state: MissionState) -> Int {
        let bound = Set(state.patients.active.filter { $0.status != .released }.flatMap(\.unitIDs))
        return state.activeUnits.filter { !$0.isPlaceholder && !bound.contains($0.id) }.count
    }
}
