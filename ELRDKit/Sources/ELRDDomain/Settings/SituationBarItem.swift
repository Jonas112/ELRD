import Foundation

/// Kachel der festen Lageleiste (Schritt 159, I-131, E139): ein Zähler oder ein
/// Schnellknopf. Welche Kacheln in welcher Reihenfolge erscheinen, stellt jedes
/// Gerät selbst ein; „+ Patient“ steht immer am Ende (E57).
public enum SituationBarItem: String, Codable, CaseIterable, Sendable, Identifiable {
    // SK-Zähler
    case sk1, sk2, sk3, ungesichtet, unverletzt, verstorben
    // Weitere Zähler
    /// Patienten, die noch auf ein Transportmittel warten.
    case waiting
    /// Patienten im Transport.
    case inTransport
    /// Reale Einheiten ohne zugeordneten Patienten.
    case freeUnits
    /// Angeforderte Fahrzeuge (Platzhalter) ohne Fahrzeug.
    case placeholders
    /// Offene Punkte der Lage.
    case openItems
    // Schnellknöpfe
    /// Neuer Tagebucheintrag.
    case journal
    /// Lagemeldung erstellen.
    case situationReport

    public var id: String { rawValue }

    /// Standard: wie bisher die vier SK-Zähler.
    public static let standard: [SituationBarItem] = [.sk1, .sk2, .sk3, .ungesichtet]
    /// Mehr passen nicht in eine Zeile auf dem iPhone.
    public static let maximumCount = 6

    /// SK-Zähler (farbig, Tipp zeigt die Patienten dieser Kategorie).
    public var triage: Sichtungskategorie? {
        switch self {
        case .sk1: .sk1
        case .sk2: .sk2
        case .sk3: .sk3
        case .ungesichtet: .ungesichtet
        case .unverletzt: .unverletzt
        case .verstorben: .verstorben
        default: nil
        }
    }

    /// Schnellknopf statt Zähler.
    public var isAction: Bool { self == .journal || self == .situationReport }

    /// Kurzer Text auf der Kachel.
    public var shortTitle: String {
        if let triage { return triage.shortName }
        switch self {
        case .waiting: return "Warten"
        case .inTransport: return "Transport"
        case .freeUnits: return "Frei"
        case .placeholders: return "Angefordert"
        case .openItems: return "Offen"
        case .journal: return "Tagebuch"
        case .situationReport: return "Lagemeldung"
        default: return ""
        }
    }

    /// Bezeichnung in den Einstellungen und für VoiceOver.
    public var title: String {
        if let triage { return triage.displayName }
        switch self {
        case .waiting: return "Wartende Patienten (ohne Einheit)"
        case .inTransport: return "Patienten im Transport"
        case .freeUnits: return "Freie Einheiten"
        case .placeholders: return "Angeforderte Fahrzeuge (Platzhalter)"
        case .openItems: return "Offene Punkte"
        case .journal: return "Neuer Tagebucheintrag"
        case .situationReport: return "Lagemeldung"
        default: return ""
        }
    }

    /// SF Symbol für Kacheln ohne SK-Farbe.
    public var symbol: String {
        switch self {
        case .waiting: "hourglass"
        case .inTransport: "car.fill"
        case .freeUnits: "checkmark.circle"
        case .placeholders: "clock.badge.questionmark"
        case .openItems: "exclamationmark.circle"
        case .journal: "square.and.pencil"
        case .situationReport: "text.bubble"
        default: "circle"
        }
    }

    /// Gespeicherte Auswahl bereinigt: ohne Doppelte, höchstens `maximumCount`,
    /// leer → Standard.
    public static func normalized(_ items: [SituationBarItem]?) -> [SituationBarItem] {
        guard let items else { return standard }
        var seen = Set<SituationBarItem>()
        let unique = items.filter { seen.insert($0).inserted }
        return unique.isEmpty ? standard : Array(unique.prefix(maximumCount))
    }

    /// Gespeicherte Rohwerte lesen; unbekannte (neuere App-Version) werden übersprungen.
    public static func decodeList(_ raw: [String]?) -> [SituationBarItem]? {
        raw.map { $0.compactMap(SituationBarItem.init(rawValue:)) }
    }
}
