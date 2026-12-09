import Foundation

// MARK: - Reaktionszeit auf offene Punkte (Schritt 166, I-179)

/// Ein offener Punkt, wie ihn dieses Gerät gesehen hat: seit wann er bestand und
/// wann er erledigt bzw. abgehakt wurde. Ohne Namen, nur Kennungen.
public struct OpenItemObservation: Codable, Hashable, Sendable {
    /// Stabile Kennung des Punkts (z. B. Art + Patient).
    public let key: String
    /// Art (`OpenItem.Kind.key`).
    public let kindKey: String
    /// Entstanden (fällig geworden); bei unbekanntem Zeitpunkt: zuerst gesehen.
    public let since: Date
    public var resolvedAt: Date?
    /// Erledigt durch „zur Kenntnis genommen“ statt durch die Lage.
    public var acknowledged: Bool

    public init(key: String, kindKey: String, since: Date, resolvedAt: Date? = nil, acknowledged: Bool = false) {
        self.key = key
        self.kindKey = kindKey
        self.since = since
        self.resolvedAt = resolvedAt
        self.acknowledged = acknowledged
    }

    public var isOpen: Bool { resolvedAt == nil }
}

/// Verlauf der offenen Punkte eines Einsatzes auf einem Gerät (E148: lokal, nicht abgeglichen).
public struct OpenItemResponseLog: Codable, Hashable, Sendable {
    /// Gerade sichtbarer Punkt.
    public struct Current: Equatable, Sendable {
        public let key: String
        public let kindKey: String
        /// Fälligkeit, falls bekannt (sonst gilt „jetzt“).
        public let since: Date?

        public init(key: String, kindKey: String, since: Date?) {
            self.key = key
            self.kindKey = kindKey
            self.since = since
        }
    }

    public var observations: [OpenItemObservation]

    public init(observations: [OpenItemObservation] = []) {
        self.observations = observations
    }

    /// Gleicht mit den sichtbaren Punkten ab: neue öffnen, verschwundene schließen.
    /// `acknowledged` = Kennungen, die gerade abgehakt sind. Liefert `true` bei Änderung.
    @discardableResult
    public mutating func update(current: [Current], acknowledged: Set<String>, now: Date) -> Bool {
        var changed = false
        let visible = Dictionary(current.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for index in observations.indices where observations[index].isOpen && visible[observations[index].key] == nil {
            observations[index].resolvedAt = max(now, observations[index].since)
            observations[index].acknowledged = acknowledged.contains(observations[index].key)
            changed = true
        }
        let open = Set(observations.filter(\.isOpen).map(\.key))
        for item in current where !open.contains(item.key) {
            // Nach einer Pause (App geschlossen) zählt die bekannte Fälligkeit, nicht das späte
            // Sehen – aber nie vor der letzten Erledigung desselben Punkts (kehrt er zurück,
            // läuft eine neue Zeit).
            let lastResolved = observations.filter { $0.key == item.key }.compactMap(\.resolvedAt).max() ?? .distantPast
            let since = min(max(item.since ?? now, lastResolved), now)
            observations.append(OpenItemObservation(key: item.key, kindKey: item.kindKey, since: since))
            changed = true
        }
        return changed
    }
}

/// Auswertung je Art offener Punkte (für Nachbesprechung und Bericht; abgeglichen
/// als Teil der Nachbesprechung).
public struct OpenItemResponseStat: Codable, Hashable, Sendable, Identifiable {
    public let kindKey: String
    public let title: String
    /// Punkte insgesamt.
    public let count: Int
    /// Davon erledigt (Lage geändert) bzw. nur abgehakt.
    public let resolved: Int
    public let acknowledged: Int
    /// Noch offen (beim Übernehmen bzw. Einsatzende).
    public let stillOpen: Int
    /// Median und längste Zeit bis erledigt/abgehakt (Minuten).
    public let medianMinutes: Int?
    public let longestMinutes: Int?
    /// Beginn des am längsten offenen Punkts.
    public let longestSince: Date?

    public var id: String { kindKey }

    public init(kindKey: String, title: String, count: Int, resolved: Int, acknowledged: Int, stillOpen: Int,
                medianMinutes: Int?, longestMinutes: Int?, longestSince: Date?) {
        self.kindKey = kindKey
        self.title = title
        self.count = count
        self.resolved = resolved
        self.acknowledged = acknowledged
        self.stillOpen = stillOpen
        self.medianMinutes = medianMinutes
        self.longestMinutes = longestMinutes
        self.longestSince = longestSince
    }

    /// Auswertung je Art in der Reihenfolge `order` (Dringlichkeit); `titles` liefert die Bezeichnung.
    public static func summarize(_ log: OpenItemResponseLog, order: [String], titles: [String: String]) -> [OpenItemResponseStat] {
        let groups = Dictionary(grouping: log.observations, by: \.kindKey)
        let sortedKeys = groups.keys.sorted { lhs, rhs in
            (order.firstIndex(of: lhs) ?? .max, lhs) < (order.firstIndex(of: rhs) ?? .max, rhs)
        }
        return sortedKeys.compactMap { key in
            guard let entries = groups[key], !entries.isEmpty else { return nil }
            let closed = entries.filter { !$0.isOpen }
            let durations = closed.map { entry in
                (minutes: max(0, Int(((entry.resolvedAt ?? entry.since).timeIntervalSince(entry.since) / 60).rounded())), since: entry.since)
            }
            let longest = durations.max { $0.minutes < $1.minutes }
            return OpenItemResponseStat(
                kindKey: key,
                title: titles[key] ?? key,
                count: entries.count,
                resolved: closed.filter { !$0.acknowledged }.count,
                acknowledged: closed.filter(\.acknowledged).count,
                stillOpen: entries.count - closed.count,
                medianMinutes: median(durations.map(\.minutes)),
                longestMinutes: longest?.minutes,
                longestSince: longest?.since
            )
        }
    }

    static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return Int((Double(sorted[middle - 1] + sorted[middle]) / 2).rounded())
        }
        return sorted[middle]
    }

    /// Eine Zeile für Text und Bericht, z. B. „SK 1 ohne Transportmittel: 4×, Median 3 min, längste 9 min (+42 min), 1 abgehakt“.
    public func summaryLine(missionStart: Date) -> String {
        var parts = ["\(count)×"]
        if let medianMinutes { parts.append("Median \(medianMinutes) min") }
        if let longestMinutes {
            var text = "längste \(longestMinutes) min"
            if let longestSince {
                text += " (ab +\(max(0, Int(longestSince.timeIntervalSince(missionStart) / 60))) min)"
            }
            parts.append(text)
        }
        if acknowledged > 0 { parts.append("\(acknowledged) nur abgehakt") }
        if stillOpen > 0 { parts.append("\(stillOpen) noch offen") }
        return "\(title): \(parts.joined(separator: ", "))"
    }
}
