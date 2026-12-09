import Foundation

// MARK: - Stichwort-Hochstufung (Schritt 158, I-127, E138)

extension Alarmstichwort: Comparable {
    /// Reihenfolge RD 1 < RD 2 < … < RD 5.
    public var level: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: Alarmstichwort, rhs: Alarmstichwort) -> Bool { lhs.level < rhs.level }

    /// `true`, wenn `candidate` höher ist als `current` (oder bisher keines bekannt ist).
    public static func isHigher(_ candidate: Alarmstichwort, than current: Alarmstichwort?) -> Bool {
        guard let current else { return true }
        return candidate > current
    }

    /// Einheiten, die beim Hochstufen von `lower` auf dieses Stichwort zusätzlich
    /// gebraucht werden (je Typ die Differenz, nie negativ). Ohne bisheriges Stichwort: alle.
    public func additionalUnits(from lower: Alarmstichwort?) -> [UnitType: Int] {
        var result: [UnitType: Int] = [:]
        for (type, count) in requiredUnits {
            let difference = count - (lower?.requiredUnits[type] ?? 0)
            if difference > 0 { result[type] = difference }
        }
        return result
    }

    /// Zusätzliche Einheiten als flache, stabil sortierte Liste (wie `unitsToCreate`).
    public func additionalUnitsToCreate(from lower: Alarmstichwort?) -> [UnitType] {
        additionalUnits(from: lower)
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .flatMap { type, count in Array(repeating: type, count: count) }
    }

    /// „1 RTW, 1 NEF“ für die zusätzlichen Einheiten; leer, wenn keine.
    public func additionalSummary(from lower: Alarmstichwort?) -> String {
        additionalUnits(from: lower)
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.value) \($0.key.shortName)" }
            .joined(separator: ", ")
    }
}

/// Bis zu wie vielen Verletzten (davon SK 1) ein Stichwort reicht (E138).
public struct AlarmThreshold: Codable, Hashable, Sendable, Identifiable {
    /// Rohwert des Stichworts („RD 3“) – als Text, damit unbekannte Werte lesbar bleiben.
    public var stichwortRaw: String
    /// Höchstzahl Verletzter (SK 1–3 und ungesichtet).
    public var maxPatients: Int
    /// Höchstzahl SK‑1-Patienten.
    public var maxCritical: Int

    public var id: String { stichwortRaw }
    public var stichwort: Alarmstichwort? { Alarmstichwort(rawValue: stichwortRaw) }

    public init(_ stichwort: Alarmstichwort, maxPatients: Int, maxCritical: Int) {
        stichwortRaw = stichwort.rawValue
        self.maxPatients = max(0, maxPatients)
        self.maxCritical = max(0, maxCritical)
    }

    /// Standard aus der Fahrzeugtabelle: so viele Verletzte wie RTW, so viele SK 1 wie NEF.
    public static func standard(for stichwort: Alarmstichwort) -> AlarmThreshold {
        AlarmThreshold(
            stichwort,
            maxPatients: stichwort.requiredUnits[.rtw] ?? 0,
            maxCritical: stichwort.requiredUnits[.nef] ?? 0
        )
    }

    public static var standardList: [AlarmThreshold] { Alarmstichwort.allCases.map(standard(for:)) }

    /// Reicht das Stichwort für diese Lage?
    public func covers(patients: Int, critical: Int) -> Bool {
        patients <= maxPatients && critical <= maxCritical
    }
}

/// Vorschlag, das Alarmstichwort zu erhöhen.
public struct AlarmEscalation: Equatable, Sendable {
    /// Bisheriges Stichwort.
    public let current: Alarmstichwort
    /// Kleinstes höheres Stichwort, das reicht; reicht keines, das höchste.
    /// `nil` nur, wenn schon das höchste Stichwort alarmiert ist.
    public let suggested: Alarmstichwort?
    /// Auch das höchste Stichwort reicht nicht (MANV-Alarmierung bei der ILS prüfen).
    public let exceedsHighest: Bool
    /// Verletzte (SK 1–3 und ungesichtet).
    public let patients: Int
    /// Davon SK 1.
    public let critical: Int

    /// „5 Verletzte, davon 2 SK 1“.
    public var situationText: String {
        let base = patients == 1 ? "1 Verletzter" : "\(patients) Verletzte"
        return critical > 0 ? "\(base), davon \(critical) SK 1" : base
    }

    /// Zählt die Verletzten: alle aktiven Patienten außer unverletzt und verstorben –
    /// auch schon abtransportierte, denn sie haben Fahrzeuge gebunden.
    public static func counts(_ patients: some Sequence<Patient>) -> (patients: Int, critical: Int) {
        var total = 0
        var critical = 0
        for patient in patients where !patient.metadata.isDeleted {
            switch patient.triage {
            case .sk1:
                total += 1
                critical += 1
            case .sk2, .sk3, .ungesichtet:
                total += 1
            case .unverletzt, .verstorben:
                break
            }
        }
        return (total, critical)
    }

    /// Vorschlag, wenn die Lage das bisherige Stichwort übersteigt; sonst `nil`.
    /// Ohne bekanntes Stichwort gibt es keinen Vorschlag (es ist unklar, was alarmiert ist).
    public static func evaluate(
        current: Alarmstichwort?,
        patients: Int,
        critical: Int,
        thresholds: [AlarmThreshold]
    ) -> AlarmEscalation? {
        guard let current else { return nil }
        func threshold(_ stichwort: Alarmstichwort) -> AlarmThreshold {
            thresholds.first { $0.stichwort == stichwort } ?? .standard(for: stichwort)
        }
        guard !threshold(current).covers(patients: patients, critical: critical) else { return nil }
        let higher = Alarmstichwort.allCases.filter { $0 > current }
        let covering = higher.first { threshold($0).covers(patients: patients, critical: critical) }
        return AlarmEscalation(
            current: current,
            suggested: covering ?? higher.last,
            exceedsHighest: covering == nil,
            patients: patients,
            critical: critical
        )
    }
}
