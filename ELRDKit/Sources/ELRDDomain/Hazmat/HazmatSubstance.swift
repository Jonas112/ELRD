import Foundation

/// Stoff aus der Stoffliste: UN-Nummer von der unteren Hälfte der Warntafel, Name,
/// übliche Gefahrnummer(n), Klasse, Nebengefahr, Gefahrzettel, Verpackungsgruppe und
/// Hinweis für Einsatzkräfte (Spalten der eigenen CSV, Schritt 170).
public struct HazmatSubstance: Hashable, Codable, Sendable, Identifiable {
    /// Vierstellige UN-Nummer (z. B. 1203).
    public let unNumber: Int
    public let name: String
    /// Übliche Gefahrnummern; je nach Zubereitung kann eine andere auf der Tafel stehen.
    public let hazardNumbers: [String]
    /// Klasse nach ADR, z. B. „2.1“ oder „3“; leer, wenn nicht bekannt.
    public let adrClass: String
    /// Hinweis für Einsatzkräfte (aus der Liste).
    public let note: String?
    /// Nebengefahr(en), z. B. „6.1“ oder „6.1 + 8“.
    public var subsidiaryHazard: String? = nil
    /// Gefahrzettel, z. B. ["3", "6.1"].
    public var labels: [String]? = nil
    /// Verpackungsgruppe I, II oder III.
    public var packingGroup: String? = nil
    /// Gefahrnummer aus der Liste, die keine gültige Kemler-Zahl ist (z. B. „3“) – nur zur Anzeige.
    public var unreadableHazardNumber: String? = nil

    public var id: Int { unNumber }

    public init(
        unNumber: Int,
        name: String,
        hazardNumbers: [String] = [],
        adrClass: String = "",
        note: String? = nil,
        subsidiaryHazard: String? = nil,
        labels: [String]? = nil,
        packingGroup: String? = nil,
        unreadableHazardNumber: String? = nil
    ) {
        self.unNumber = unNumber
        self.name = name
        self.hazardNumbers = hazardNumbers
        self.adrClass = adrClass
        self.note = note
        self.subsidiaryHazard = subsidiaryHazard
        self.labels = labels
        self.packingGroup = packingGroup
        self.unreadableHazardNumber = unreadableHazardNumber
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

    /// Klasse, Nebengefahren und Gefahrzettel zusammen, ohne Doppelte (z. B. ["4.3", "6.1"]).
    public var hazardClasses: [String] {
        var result: [String] = []
        let parts = [adrClass] + (subsidiaryHazard.map(HazmatClass.split) ?? []) + (labels ?? [])
        for part in parts {
            let code = part.trimmingCharacters(in: .whitespaces)
            if !code.isEmpty && !result.contains(code) { result.append(code) }
        }
        return result
    }
}

/// Klassen nach ADR bzw. Gefahrzettel, mit Bedeutung.
public enum HazmatClass {
    /// Bedeutung einer Klasse oder eines Gefahrzettels, z. B. „4.3“ → „mit Wasser entzündbare Gase“.
    public static func title(_ code: String) -> String? {
        let code = code.trimmingCharacters(in: .whitespaces)
        if code.hasPrefix("1") && (code == "1" || code.hasPrefix("1.")) { return "explosive Stoffe" }
        switch code {
        case "2": return "Gase"
        case "2.1": return "entzündbare Gase"
        case "2.2": return "nicht entzündbare, nicht giftige Gase"
        case "2.3": return "giftige Gase"
        case "3": return "entzündbare flüssige Stoffe"
        case "4.1": return "entzündbare feste Stoffe"
        case "4.2": return "selbstentzündliche Stoffe"
        case "4.3": return "Stoffe, die mit Wasser entzündbare Gase bilden"
        case "5.1": return "entzündend (oxidierend) wirkende Stoffe"
        case "5.2": return "organische Peroxide"
        case "6.1": return "giftige Stoffe"
        case "6.2": return "ansteckungsgefährliche Stoffe"
        case "7", "7A", "7B", "7C", "7D", "7E": return "radioaktive Stoffe"
        case "8": return "ätzende Stoffe"
        case "9", "9A": return "verschiedene gefährliche Stoffe"
        default: return nil
        }
    }

    /// Gefahren eines Gefahrzettels bzw. einer Klasse (für Hinweise).
    static func hazards(_ code: String) -> [Hazard] {
        let code = code.trimmingCharacters(in: .whitespaces)
        switch code {
        case let c where c.hasPrefix("2"): return code == "2.3" ? [.gas, .toxic] : (code == "2.1" ? [.gas, .flammableLiquid] : [.gas])
        case "3": return [.flammableLiquid]
        case "4.1", "4.2", "4.3": return [.flammableSolid]
        case "5.1", "5.2": return [.oxidizing]
        case "6.1", "6.2": return [.toxic]
        case let c where c.hasPrefix("7"): return [.radioactive]
        case "8": return [.corrosive]
        case "9", "9A": return [.miscellaneous]
        default: return []
        }
    }

    /// „6.1 + 8“, „6.1, 8“ oder „6.1/8“ → ["6.1", "8"].
    public static func split(_ text: String) -> [String] {
        text.split(whereSeparator: { "+,/ ".contains($0) }).map(String.init).filter { !$0.isEmpty }
    }

    /// Verpackungsgruppe mit Bedeutung, z. B. „II – mittlere Gefahr“.
    public static func packingGroupText(_ group: String) -> String {
        switch group.trimmingCharacters(in: .whitespaces).uppercased() {
        case "I": "I – hohe Gefahr"
        case "II": "II – mittlere Gefahr"
        case "III": "III – geringe Gefahr"
        default: group
        }
    }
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

    /// Ergebnis beim Einlesen einer eigenen Liste.
    public struct ImportResult: Equatable, Sendable {
        public let substances: [HazmatSubstance]
        /// Zeilennummern (ab 1), die nicht gelesen werden konnten.
        public let skippedLines: [Int]
        /// Zeilennummern mit einer Gefahrnummer, die keine gültige Kemler-Zahl ist (Stoff wird trotzdem übernommen).
        public var unreadableHazardNumberLines: [Int] = []
    }

    /// Spalten einer Liste.
    enum Column: CaseIterable {
        case un, name, hazardNumber, adrClass, subsidiary, labels, packingGroup, note

        /// Erkennt eine Spalte am Kopf, z. B. „Name (ADR 2025, Originalbezeichnung)“ oder „Hinweis für Einsatzkräfte“.
        static func from(header: String) -> Column? {
            let text = header.lowercased()
            if text.contains("nebengefahr") { return .subsidiary }
            if text.contains("zettel") || text.contains("label") { return .labels }
            if text.contains("verpackung") { return .packingGroup }
            if text.contains("gefahrnummer") || text.contains("kemler") || text.contains("nummer zur kennzeichnung") { return .hazardNumber }
            if text.contains("hinweis") || text.contains("bemerkung") { return .note }
            if text.contains("klasse") { return .adrClass }
            if text.contains("name") || text.contains("bezeichnung") || text.contains("stoff") { return .name }
            if text.trimmingCharacters(in: .whitespaces) == "un" || text.contains("un-nummer") || text.contains("un nummer") { return .un }
            return nil
        }

        /// Ohne Kopfzeile: bisheriges Format, bei 8 Spalten das erweiterte.
        static func positional(count: Int) -> [Column?] {
            count >= 8
                ? [.un, .name, .hazardNumber, .adrClass, .subsidiary, .labels, .packingGroup, .note]
                : [.un, .name, .hazardNumber, .adrClass, .note]
        }
    }

    /// Liest eine Liste mit Semikolon oder Komma. Mit Kopfzeile werden die Spalten an ihren
    /// Namen erkannt (UN, Name, Gefahrnummer, Klasse, Nebengefahr, Gefahrzettel,
    /// Verpackungsgruppe, Hinweis), sonst gilt `UN;Name;Gefahrnummer;Klasse;Hinweis`.
    /// Felder in Anführungszeichen dürfen Trennzeichen enthalten. Mehrere Gefahrnummern durch „/“.
    public static func parseCSV(_ text: String) -> ImportResult {
        var result: [HazmatSubstance] = []
        var skipped: [Int] = []
        var unreadable: [Int] = []
        var columns: [Column?]?
        let lines = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        let separator: Character = (lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "").contains(";") ? ";" : ","
        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let fields = splitFields(line, separator: separator)
            if columns == nil {
                if HazmatSubstance.parseUN(fields[0]) == nil {
                    // Kopfzeile: Spalten an den Namen erkennen.
                    let mapped = fields.map(Column.from(header:))
                    columns = mapped.contains(.un) && mapped.contains(.name) ? mapped : Column.positional(count: fields.count)
                    continue
                }
                columns = Column.positional(count: fields.count)
            }
            var values: [Column: String] = [:]
            for (position, column) in (columns ?? []).enumerated() {
                guard let column, fields.indices.contains(position) else { continue }
                let value = fields[position]
                if !value.isEmpty, values[column] == nil { values[column] = value }
            }
            guard let un = values[.un].flatMap(HazmatSubstance.parseUN), let name = values[.name] else {
                skipped.append(index + 1)
                continue
            }
            let rawNumbers = values[.hazardNumber].map { $0.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) } } ?? []
            let numbers = rawNumbers.compactMap { HazardNumber($0)?.description }
            let invalid = rawNumbers.filter { HazardNumber($0) == nil && !$0.isEmpty }
            if !invalid.isEmpty { unreadable.append(index + 1) }
            let labels = values[.labels].map(HazmatClass.split)
            result.append(HazmatSubstance(
                unNumber: un,
                name: name,
                hazardNumbers: numbers,
                adrClass: values[.adrClass] ?? "",
                note: values[.note],
                subsidiaryHazard: values[.subsidiary],
                labels: labels?.isEmpty == false ? labels : nil,
                packingGroup: values[.packingGroup],
                unreadableHazardNumber: invalid.isEmpty ? nil : invalid.joined(separator: "/")
            ))
        }
        return ImportResult(substances: result, skippedLines: skipped, unreadableHazardNumberLines: unreadable)
    }

    /// Teilt eine CSV-Zeile; Felder in "…" dürfen das Trennzeichen enthalten, "" steht für ".
    static func splitFields(_ line: String, separator: Character) -> [String] {
        let characters = Array(line)
        var fields: [String] = []
        var current = ""
        var quoted = false
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if quoted {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        current.append("\"")
                        index += 1
                    } else {
                        quoted = false
                    }
                } else {
                    current.append(character)
                }
            } else if character == "\"" && current.trimmingCharacters(in: .whitespaces).isEmpty {
                current = ""
                quoted = true
            } else if character == separator {
                fields.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
            index += 1
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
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
        // Schritt 170: auch Klasse, Nebengefahr und Gefahrzettel aus der Liste zählen.
        let classes = substance?.hazardClasses ?? []
        let isExplosiveClass = classes.contains { $0 == "1" || $0.hasPrefix("1.") }
        if (unNumber.map(HazmatSubstance.isExplosive(un:)) ?? false) || isExplosiveClass { escalations.append(.explosive) }
        if number?.isFlammableGas == true || classes.contains("2.1") { escalations.append(.flammableGas) }
        if number?.isViolentReaction == true { escalations.append(.violentReaction) }
        if number?.isToxicGas == true || classes.contains("2.3") { escalations.append(.toxicGas) }
        if substance == nil && number == nil && !escalations.contains(.explosive) { escalations.append(.unknown) }
        self.escalations = escalations
        let escalated = !escalations.isEmpty
        dangerZoneMeters = escalated ? settings.escalatedDangerZoneMeters : settings.dangerZoneMeters
        cordonMeters = escalated ? settings.escalatedCordonMeters : settings.cordonMeters
    }

    /// Gefahren in der Reihenfolge der Gefahrnummer, ergänzt um Klasse, Nebengefahr und Gefahrzettel.
    public var hazards: [Hazard] {
        var result = hazardNumber?.hazards ?? []
        for code in substance?.hazardClasses ?? [] {
            for hazard in HazmatClass.hazards(code) where !result.contains(hazard) { result.append(hazard) }
        }
        return result
    }

    /// Stoff bildet mit Wasser Gase („X“ auf der Tafel oder Klasse/Gefahrzettel 4.3).
    public var reactsWithWater: Bool {
        hazardNumber?.reactsWithWater == true || (substance?.hazardClasses.contains("4.3") ?? false)
    }

    /// Hinweise für den Rettungsdienst: Grundregeln, je Gefahr, „X“.
    public var advice: [String] {
        var lines = ["Anfahrt und Aufstellung mit dem Wind im Rücken; Rettungsdienst arbeitet außerhalb des Absperrbereichs, die Feuerwehr legt die Bereiche fest."]
        lines += hazards.map(\.advice)
        if reactsWithWater {
            lines.append("Reagiert gefährlich mit Wasser – nicht mit Wasser spülen oder löschen, bevor die Feuerwehr es freigibt.")
        }
        if substance?.packingGroup?.trimmingCharacters(in: .whitespaces).uppercased() == "I" {
            lines.append("Verpackungsgruppe I: hohe Gefahr – besonders vorsichtig vorgehen.")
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
        if let substance {
            if !substance.adrClass.isEmpty { lines.append("Klasse \(HazmatAssessment.classText(substance.adrClass))") }
            if let subsidiary = substance.subsidiaryHazard { lines.append("Nebengefahr \(subsidiary)") }
            if let labels = substance.labels, !labels.isEmpty { lines.append("Gefahrzettel \(labels.joined(separator: ", "))") }
            if let group = substance.packingGroup { lines.append("Verpackungsgruppe \(HazmatClass.packingGroupText(group))") }
            if let note = substance.note { lines.append("Hinweis: \(note)") }
        }
        var distance = "Vorschlag Erstabsperrung: Gefahrenbereich \(dangerZoneMeters) m, Absperrbereich \(cordonMeters) m"
        if !escalations.isEmpty { distance += " (erhöht: \(escalations.map(\.reason).joined(separator: ", ")))" }
        lines.append(distance + " – bis zur Festlegung durch die Feuerwehr.")
        return lines.joined(separator: "\n")
    }

    /// „4.3 (Stoffe, die mit Wasser entzündbare Gase bilden)“.
    public static func classText(_ code: String) -> String {
        HazmatClass.title(code).map { "\(code) (\($0))" } ?? code
    }

    /// Kurzzeile für die Gefahren der Lagemeldung.
    public var hazardLine: String {
        var text = "Gefahrgut \(title)"
        if let hazardNumber { text += " (Gefahrnummer \(hazardNumber))" }
        return text
    }
}
