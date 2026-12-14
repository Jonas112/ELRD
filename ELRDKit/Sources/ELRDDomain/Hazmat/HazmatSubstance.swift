import Foundation

/// Stoff aus der Stoffliste: UN-Nummer von der unteren Hälfte der Warntafel, deutscher
/// Name, übliche Gefahrnummer(n) und Klasse nach ADR.
public struct HazmatSubstance: Hashable, Codable, Sendable, Identifiable {
    /// Vierstellige UN-Nummer (z. B. 1203).
    public let unNumber: Int
    public let name: String
    /// Übliche Gefahrnummern; je nach Zubereitung kann eine andere auf der Tafel stehen.
    public let hazardNumbers: [String]
    /// Klasse nach ADR, z. B. „2.1“ oder „3“; leer, wenn nicht bekannt.
    public let adrClass: String
    /// Zusätzlicher Hinweis (frei, z. B. aus der eigenen Liste).
    public let note: String?

    public var id: Int { unNumber }

    public init(unNumber: Int, name: String, hazardNumbers: [String] = [], adrClass: String = "", note: String? = nil) {
        self.unNumber = unNumber
        self.name = name
        self.hazardNumbers = hazardNumbers
        self.adrClass = adrClass
        self.note = note
    }

    /// „UN 1203“.
    public var unText: String { Self.unText(unNumber) }

    public static func unText(_ number: Int) -> String {
        "UN " + digits(number)
    }

    /// Vierstellig mit führenden Nullen, z. B. „0081“.
    public static func digits(_ number: Int) -> String {
        let text = String(number)
        return text.count >= 4 ? text : String(repeating: "0", count: 4 - text.count) + text
    }

    /// Liest „1203“, „UN 1203“ oder „un1203“; `nil` bei ungültiger Nummer.
    public static func parseUN(_ text: String) -> Int? {
        var cleaned = text.uppercased().filter { !$0.isWhitespace }
        if cleaned.hasPrefix("UN") { cleaned.removeFirst(2) }
        guard cleaned.count == 4, cleaned.allSatisfy(\.isASCII), cleaned.allSatisfy(\.isNumber),
              let value = Int(cleaned), value > 0 else { return nil }
        return value
    }

    /// Klasse 1 (Explosivstoffe): UN 0001–0599.
    public static func isExplosive(un: Int) -> Bool { (1...599).contains(un) }
}

/// Stoffliste: mitgelieferte Kernliste, ergänzt oder ersetzt durch eine eigene Liste (CSV).
public struct HazmatCatalog: Equatable, Sendable {
    public let substances: [Int: HazmatSubstance]

    public init(_ list: [HazmatSubstance]) {
        var map: [Int: HazmatSubstance] = [:]
        for substance in list { map[substance.unNumber] = substance }
        substances = map
    }

    /// Kernliste und eigene Liste; eigene Einträge haben Vorrang. `replacesCore`: nur die eigene Liste.
    public static func combined(custom: [HazmatSubstance], replacesCore: Bool) -> HazmatCatalog {
        HazmatCatalog((replacesCore ? [] : HazmatCoreList.substances) + custom)
    }

    public func substance(un: Int) -> HazmatSubstance? { substances[un] }

    /// Suche nach Name oder Nummer, für die Auswahlliste.
    public func search(_ text: String, limit: Int = 30) -> [HazmatSubstance] {
        let query = text.trimmingCharacters(in: .whitespaces)
        let sorted = substances.values.sorted { $0.unNumber < $1.unNumber }
        guard !query.isEmpty else { return Array(sorted.prefix(limit)) }
        let digits = query.filter(\.isNumber)
        return Array(sorted.filter { substance in
            (!digits.isEmpty && HazmatSubstance.digits(substance.unNumber).hasPrefix(digits))
                || substance.name.localizedStandardContains(query)
        }.prefix(limit))
    }

    // MARK: CSV

    /// Fehler beim Einlesen einer eigenen Liste.
    public struct ImportResult: Equatable, Sendable {
        public let substances: [HazmatSubstance]
        /// Zeilennummern (ab 1), die nicht gelesen werden konnten.
        public let skippedLines: [Int]
    }

    /// Liest eine Liste im Format `UN;Name;Gefahrnummer;Klasse;Hinweis` (Semikolon oder Komma,
    /// Kopfzeile erlaubt). Mehrere Gefahrnummern durch „/“ trennen.
    public static func parseCSV(_ text: String) -> ImportResult {
        var result: [HazmatSubstance] = []
        var skipped: [Int] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let separator: Character = line.contains(";") ? ";" : ","
            let fields = line.split(separator: separator, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            guard fields.count >= 2, let un = HazmatSubstance.parseUN(fields[0]), !fields[1].isEmpty else {
                // Kopfzeile ohne Fehlermeldung überspringen.
                if index == 0 { continue }
                skipped.append(index + 1)
                continue
            }
            let numbers = fields.count > 2
                ? fields[2].split(separator: "/").compactMap { HazardNumber(String($0))?.description }
                : []
            let adrClass = fields.count > 3 ? fields[3] : ""
            let note = fields.count > 4 && !fields[4].isEmpty ? fields[4] : nil
            result.append(HazmatSubstance(unNumber: un, name: fields[1], hazardNumbers: numbers, adrClass: adrClass, note: note))
        }
        return ImportResult(substances: result, skippedLines: skipped)
    }
}

/// Erst-Absperrabstände (Vorschlag bis zur Festlegung durch die Feuerwehr), nach FwDV 500.
public struct HazmatSettings: Codable, Hashable, Sendable {
    /// Gefahrenbereich (Radius in m).
    public var dangerZoneMeters: Int = 50
    /// Absperrbereich (Radius in m).
    public var cordonMeters: Int = 100
    /// Bei Explosionsgefahr, giftigem Gas oder unbekanntem Stoff.
    public var escalatedDangerZoneMeters: Int = 100
    public var escalatedCordonMeters: Int = 200
    /// Nur die eigene Liste verwenden (sonst ergänzt sie die Kernliste).
    public var customListReplacesCore: Bool = false

    public init() {}

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = HazmatSettings()
        dangerZoneMeters = try container.decodeIfPresent(Int.self, forKey: .dangerZoneMeters) ?? defaults.dangerZoneMeters
        cordonMeters = try container.decodeIfPresent(Int.self, forKey: .cordonMeters) ?? defaults.cordonMeters
        escalatedDangerZoneMeters = try container.decodeIfPresent(Int.self, forKey: .escalatedDangerZoneMeters) ?? defaults.escalatedDangerZoneMeters
        escalatedCordonMeters = try container.decodeIfPresent(Int.self, forKey: .escalatedCordonMeters) ?? defaults.escalatedCordonMeters
        customListReplacesCore = try container.decodeIfPresent(Bool.self, forKey: .customListReplacesCore) ?? defaults.customListReplacesCore
    }

    /// Auswahl in den Einstellungen (m).
    public static let distanceChoices = [25, 50, 75, 100, 150, 200, 300, 500, 800, 1000]
}

/// Einschätzung eines Gefahrguts aus UN-Nummer und Gefahrnummer: Deutung, Hinweise und
/// vorgeschlagene Erst-Absperrung.
public struct HazmatAssessment: Equatable, Sendable {
    public enum Escalation: String, Sendable {
        case explosive, flammableGas, violentReaction, toxicGas, unknown

        public var reason: String {
            switch self {
            case .explosive: "Explosivstoff (Klasse 1)"
            case .flammableGas: "entzündbares Gas – Explosionsgefahr"
            case .violentReaction: "Gefahr einer heftigen Reaktion"
            case .toxicGas: "giftiges Gas"
            case .unknown: "Stoff unbekannt"
            }
        }
    }

    public let unNumber: Int?
    public let hazardNumber: HazardNumber?
    public let substance: HazmatSubstance?
    /// Gründe für größere Abstände; leer = Standard.
    public let escalations: [Escalation]
    public let dangerZoneMeters: Int
    public let cordonMeters: Int

    public init(unNumber: Int?, hazardNumber: HazardNumber?, catalog: HazmatCatalog, settings: HazmatSettings) {
        self.unNumber = unNumber
        let substance = unNumber.flatMap(catalog.substance(un:))
        self.substance = substance
        // Ohne Angabe auf der Tafel: übliche Gefahrnummer aus der Liste, wenn eindeutig.
        let fallback = substance?.hazardNumbers.count == 1 ? substance?.hazardNumbers.first.flatMap(HazardNumber.init) : nil
        let number = hazardNumber ?? fallback
        self.hazardNumber = number

        var escalations: [Escalation] = []
        if let unNumber, HazmatSubstance.isExplosive(un: unNumber) { escalations.append(.explosive) }
        if let number {
            if number.isFlammableGas { escalations.append(.flammableGas) }
            if number.isViolentReaction { escalations.append(.violentReaction) }
            if number.isToxicGas { escalations.append(.toxicGas) }
        }
        if substance == nil && number == nil && !escalations.contains(.explosive) { escalations.append(.unknown) }
        self.escalations = escalations
        let escalated = !escalations.isEmpty
        dangerZoneMeters = escalated ? settings.escalatedDangerZoneMeters : settings.dangerZoneMeters
        cordonMeters = escalated ? settings.escalatedCordonMeters : settings.cordonMeters
    }

    /// Gefahren in der Reihenfolge der Gefahrnummer.
    public var hazards: [Hazard] { hazardNumber?.hazards ?? [] }

    /// Hinweise für den Rettungsdienst: Grundregeln, je Gefahr, „X“.
    public var advice: [String] {
        var lines = ["Anfahrt und Aufstellung mit dem Wind im Rücken; Rettungsdienst arbeitet außerhalb des Absperrbereichs, die Feuerwehr legt die Bereiche fest."]
        lines += hazards.map(\.advice)
        if hazardNumber?.reactsWithWater == true {
            lines.append("„X“: reagiert gefährlich mit Wasser – nicht mit Wasser spülen oder löschen, bevor die Feuerwehr es freigibt.")
        }
        if escalations.contains(.explosive) {
            lines.append("Explosivstoff: größtmöglicher Abstand, Deckung suchen; Patientenablage außerhalb der Sichtlinie.")
        }
        if escalations.contains(.unknown) {
            lines.append("Stoff unbekannt: wie ein giftiger Stoff behandeln, bis die Feuerwehr ihn bestimmt hat.")
        }
        return lines
    }

    /// Titel, z. B. „UN 1203 – Benzin“, „UN 9999 – Stoff nicht in der Liste“ oder „Gefahrgut, Stoff unbekannt“.
    public var title: String {
        switch (unNumber, substance) {
        case let (un?, substance?): "\(HazmatSubstance.unText(un)) – \(substance.name)"
        case let (un?, nil): HazmatSubstance.isExplosive(un: un)
            ? "\(HazmatSubstance.unText(un)) – Explosivstoff"
            : "\(HazmatSubstance.unText(un)) – Stoff nicht in der Liste"
        case (nil, _): hazardNumber.map { "Gefahrnummer \($0)" } ?? "Gefahrgut, Stoff unbekannt"
        }
    }

    /// Text für Tagebuch und Lagemeldung (ohne Personenbezug).
    public var journalText: String {
        var lines = ["Gefahrgut: \(title)"]
        if let hazardNumber { lines.append("Gefahrnummer \(hazardNumber): \(hazardNumber.meaning)") }
        if let adrClass = substance?.adrClass, !adrClass.isEmpty { lines.append("Klasse \(adrClass)") }
        var distance = "Vorschlag Erstabsperrung: Gefahrenbereich \(dangerZoneMeters) m, Absperrbereich \(cordonMeters) m"
        if !escalations.isEmpty { distance += " (erhöht: \(escalations.map(\.reason).joined(separator: ", ")))" }
        lines.append(distance + " – bis zur Festlegung durch die Feuerwehr.")
        return lines.joined(separator: "\n")
    }

    /// Kurzzeile für die Gefahren der Lagemeldung.
    public var hazardLine: String {
        var text = "Gefahrgut \(title)"
        if let hazardNumber { text += " (Gefahrnummer \(hazardNumber))" }
        return text
    }
}
