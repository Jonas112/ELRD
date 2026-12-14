import Foundation

// MARK: - Witterung (Schritt 165, I-177)

/// Belastung durch das Wetter – entscheidet über Trinkmenge und warme Getränke.
public enum WeatherStress: String, Codable, Sendable, CaseIterable, Identifiable, DisplayNamed {
    case normal
    case heat
    case cold

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .normal: "normal"
        case .heat: "Hitze"
        case .cold: "Kälte"
        }
    }
}

/// Wetter am Einsatzort: automatisch (Apple Wetter, WeatherKit) oder von Hand gewählt.
/// Eine Angabe von Hand hat Vorrang und wird nicht vom Wetterdienst überschrieben.
public struct MissionWeather: Codable, Hashable, Sendable {
    /// Lufttemperatur in °C; `nil` bei Angabe von Hand ohne Messwert.
    public var temperatureCelsius: Double?
    /// Von Hand gewählte Belastung; `nil` = aus der Temperatur ableiten.
    public var manualStress: WeatherStress?
    public var observedAt: Date

    public init(temperatureCelsius: Double? = nil, manualStress: WeatherStress? = nil, observedAt: Date) {
        self.temperatureCelsius = temperatureCelsius
        self.manualStress = manualStress
        self.observedAt = observedAt
    }

    public var isManual: Bool { manualStress != nil }

    /// Belastung: von Hand gewählt, sonst aus der Temperatur mit den eingestellten Grenzen.
    public func stress(settings: CateringSettings) -> WeatherStress {
        if let manualStress { return manualStress }
        guard let temperatureCelsius else { return .normal }
        if temperatureCelsius >= Double(settings.heatFromCelsius) { return .heat }
        if temperatureCelsius <= Double(settings.coldUpToCelsius) { return .cold }
        return .normal
    }
}

// MARK: - Verpflegung

/// Stufe der Verpflegung der eigenen Kräfte.
public enum CateringStage: String, Codable, Sendable, CaseIterable, Identifiable {
    case drinks
    case meal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .drinks: "Getränke"
        case .meal: "Warme Mahlzeit"
        }
    }
}

/// Angeforderte Verpflegung (im Einsatz gespeichert, damit die nächste Stufe ab hier zählt).
public struct CateringRequest: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let stage: CateringStage
    public let requestedAt: Date
    public let persons: Int
    /// Getränkemenge in Litern (nur bei Getränken).
    public let liters: Int?

    public init(id: UUID = UUID(), stage: CateringStage, requestedAt: Date, persons: Int, liters: Int? = nil) {
        self.id = id
        self.stage = stage
        self.requestedAt = requestedAt
        self.persons = max(0, persons)
        self.liters = liters.map { max(0, $0) }
    }
}

/// Einstellungen der Verpflegungsberechnung (Vorgabe Jonas: Getränke ab 2 h, warme
/// Mahlzeit ab 4 h, danach alle 4 h). Mengen und Temperaturgrenzen sind ein Vorschlag.
public struct CateringSettings: Codable, Hashable, Sendable {
    /// Getränke ab … Minuten nach Einsatzbeginn; 0 = keine Erinnerung.
    public var drinksAfterMinutes: Int = 120
    /// Bei Hitze früher: Getränke ab … Minuten.
    public var heatDrinksAfterMinutes: Int = 60
    /// Warme Mahlzeit ab … Minuten; 0 = keine Erinnerung.
    public var mealAfterMinutes: Int = 240
    /// Danach erneut alle … Minuten (Getränke und Mahlzeit, ab der letzten Anforderung).
    public var repeatMinutes: Int = 240
    /// Trinkmenge je Kraft und Stunde in Zehntellitern (5 = 0,5 l), bei Hitze das Doppelte.
    public var deciliterPerPersonHour: Int = 5
    /// Ab dieser Temperatur gilt „Hitze“, bis zu dieser „Kälte“ (°C).
    public var heatFromCelsius: Int = 25
    public var coldUpToCelsius: Int = 5
    /// Besatzung, wenn bei einem Fahrzeug keine eingetragen ist.
    public var assumedCrewPerUnit: Int = 2

    public init() {}

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CateringSettings()
        drinksAfterMinutes = try container.decodeIfPresent(Int.self, forKey: .drinksAfterMinutes) ?? defaults.drinksAfterMinutes
        heatDrinksAfterMinutes = try container.decodeIfPresent(Int.self, forKey: .heatDrinksAfterMinutes) ?? defaults.heatDrinksAfterMinutes
        mealAfterMinutes = try container.decodeIfPresent(Int.self, forKey: .mealAfterMinutes) ?? defaults.mealAfterMinutes
        repeatMinutes = try container.decodeIfPresent(Int.self, forKey: .repeatMinutes) ?? defaults.repeatMinutes
        deciliterPerPersonHour = try container.decodeIfPresent(Int.self, forKey: .deciliterPerPersonHour) ?? defaults.deciliterPerPersonHour
        heatFromCelsius = try container.decodeIfPresent(Int.self, forKey: .heatFromCelsius) ?? defaults.heatFromCelsius
        coldUpToCelsius = try container.decodeIfPresent(Int.self, forKey: .coldUpToCelsius) ?? defaults.coldUpToCelsius
        assumedCrewPerUnit = try container.decodeIfPresent(Int.self, forKey: .assumedCrewPerUnit) ?? defaults.assumedCrewPerUnit
    }

    /// Auswahl in den Einstellungen (Minuten).
    public static let delayChoices = [0, 60, 90, 120, 180, 240, 300, 360]
    public static let repeatChoices = [120, 180, 240, 300, 360]
}

/// Fällige Verpflegungsstufe mit hochgerechneter Menge.
public struct CateringDue: Equatable, Sendable, Identifiable {
    public let stage: CateringStage
    /// Seit wann fällig.
    public let dueAt: Date
    public let persons: Int
    /// Getränke für den Zeitraum bis zur nächsten Stufe (Liter, aufgerundet).
    public let liters: Int?
    /// Zeitraum, für den gerechnet wird (Stunden).
    public let hours: Int
    public let stress: WeatherStress

    public init(stage: CateringStage, dueAt: Date, persons: Int, liters: Int?, hours: Int, stress: WeatherStress) {
        self.stage = stage
        self.dueAt = dueAt
        self.persons = persons
        self.liters = liters
        self.hours = hours
        self.stress = stress
    }

    public var id: String { "\(stage.rawValue)-\(Int(dueAt.timeIntervalSince1970))" }
}

/// Rechnet aus Einsatzdauer, Personalstärke und Wetter, welche Verpflegung fällig ist.
public enum CateringPlanner {
    /// Fällige Stufen (Getränke vor Mahlzeit). Leer, wenn niemand vor Ort ist.
    public static func due(
        startedAt: Date,
        now: Date,
        persons: Int,
        requests: [CateringRequest],
        weather: MissionWeather?,
        settings: CateringSettings
    ) -> [CateringDue] {
        guard persons > 0 else { return [] }
        let stress = weather?.stress(settings: settings) ?? .normal
        let hours = max(1, Int((Double(settings.repeatMinutes) / 60).rounded(.up)))
        var result: [CateringDue] = []
        for stage in CateringStage.allCases {
            guard let dueAt = nextDue(stage, startedAt: startedAt, requests: requests, stress: stress, settings: settings),
                  now >= dueAt else { continue }
            result.append(CateringDue(
                stage: stage,
                dueAt: dueAt,
                persons: persons,
                liters: stage == .drinks ? liters(persons: persons, hours: hours, stress: stress, settings: settings) : nil,
                hours: hours,
                stress: stress
            ))
        }
        return result
    }

    /// Nächster Zeitpunkt einer Stufe: erste ab Einsatzbeginn, danach ab der letzten Anforderung.
    public static func nextDue(
        _ stage: CateringStage,
        startedAt: Date,
        requests: [CateringRequest],
        stress: WeatherStress,
        settings: CateringSettings
    ) -> Date? {
        let first: Int
        switch stage {
        case .drinks:
            guard settings.drinksAfterMinutes > 0 else { return nil }
            first = stress == .heat ? min(settings.heatDrinksAfterMinutes, settings.drinksAfterMinutes) : settings.drinksAfterMinutes
        case .meal:
            guard settings.mealAfterMinutes > 0 else { return nil }
            first = settings.mealAfterMinutes
        }
        if let last = requests.filter({ $0.stage == stage }).map(\.requestedAt).max() {
            return last.addingTimeInterval(Double(max(30, settings.repeatMinutes)) * 60)
        }
        return startedAt.addingTimeInterval(Double(first) * 60)
    }

    /// Liter für `persons` Kräfte über `hours` Stunden; bei Hitze doppelt, aufgerundet.
    public static func liters(persons: Int, hours: Int, stress: WeatherStress, settings: CateringSettings) -> Int {
        let deciliters = persons * hours * settings.deciliterPerPersonHour * (stress == .heat ? 2 : 1)
        return Int((Double(deciliters) / 10).rounded(.up))
    }

    /// Text der Anforderung für den Verpflegungstrupp bzw. die ILS (ohne Personendaten).
    public static func requestText(
        _ due: CateringDue,
        missionNumber: String,
        location: String,
        weather: MissionWeather?,
        now: Date
    ) -> String {
        var parts = ["Anforderung Verpflegung – Einsatz \(missionNumber)"]
        if !location.isEmpty { parts[0] += ", \(location)" }
        switch due.stage {
        case .drinks:
            let kind = due.stress == .cold ? "warme Getränke (Tee)" : "Getränke (Wasser)"
            parts.append("\(kind) für ca. \(due.persons) Einsatzkräfte, ca. \(due.liters ?? 0) l für die nächsten \(due.hours) h.")
        case .meal:
            parts.append("Warme Mahlzeit für ca. \(due.persons) Einsatzkräfte, dazu Getränke.")
        }
        switch due.stress {
        case .heat: parts.append("Hitze am Einsatzort\(temperatureText(weather)) – bitte reichlich Wasser.")
        case .cold: parts.append("Kälte am Einsatzort\(temperatureText(weather)) – bitte warme Getränke.")
        case .normal: break
        }
        parts.append("Stand \(now.formatted(date: .omitted, time: .shortened)) Uhr.")
        return parts.joined(separator: "\n")
    }

    private static func temperatureText(_ weather: MissionWeather?) -> String {
        guard let value = weather?.temperatureCelsius else { return "" }
        return " (\(Int(value.rounded())) °C)"
    }
}
