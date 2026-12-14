import Foundation

// MARK: - Gefahrgut (Schritt 168, I-246, E150)

/// Nummer zur Kennzeichnung der Gefahr (Kemler-Zahl) von der oberen Hälfte der orangefarbenen
/// Warntafel, z. B. „33“, „268“ oder „X423“. Deutung nach ADR 5.3.2.3.
public struct HazardNumber: Hashable, Codable, Sendable, CustomStringConvertible {
    /// „X“ vorangestellt: reagiert gefährlich mit Wasser.
    public let reactsWithWater: Bool
    /// Ziffern ohne „X“, 2 oder 3 Stellen.
    public let digits: String

    /// Liest eine Eingabe wie „x 423“, „ 33 “ oder „268“; `nil`, wenn es keine gültige Nummer ist.
    public init?(_ text: String) {
        let cleaned = text.uppercased().filter { !$0.isWhitespace }
        let water = cleaned.hasPrefix("X")
        let digits = water ? String(cleaned.dropFirst()) : cleaned
        guard (2...3).contains(digits.count), digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
              let first = digits.first, ("2"..."9").contains(first) else { return nil }
        self.reactsWithWater = water
        self.digits = digits
    }

    public var description: String { (reactsWithWater ? "X" : "") + digits }

    private var values: [Int] { digits.compactMap { $0.wholeNumberValue } }

    /// Hauptgefahr = erste Ziffer.
    public var mainHazard: Hazard? { values.first.flatMap(Hazard.init(digit:)) }

    /// Alle genannten Gefahren in Reihenfolge, ohne Doppelte, ohne „0“.
    public var hazards: [Hazard] {
        var result: [Hazard] = []
        for (index, value) in values.enumerated() {
            // 9 an erster Stelle: Klasse 9 (verschiedene gefährliche Stoffe), sonst heftige Reaktion.
            let hazard: Hazard? = (index == 0 && value == 9) ? .miscellaneous : Hazard(digit: value)
            if let hazard, !result.contains(hazard) { result.append(hazard) }
        }
        return result
    }

    /// Verdoppelte Ziffer am Anfang (z. B. 33, 66, 88): Zunahme der Hauptgefahr.
    public var isIntensified: Bool {
        values.count >= 2 && values[0] == values[1] && values[0] != 2
    }

    /// Kurzdeutung, z. B. „leicht entzündbarer flüssiger Stoff“. Bekannte Sonderfälle aus der ADR-Liste,
    /// sonst aus den Ziffern zusammengesetzt.
    public var meaning: String {
        if let special = Self.special[digits] { return (reactsWithWater ? "reagiert gefährlich mit Wasser; " : "") + special }
        var parts: [String] = []
        if let main = mainHazard {
            parts.append(isIntensified ? "\(main.title), verstärkt" : main.title)
        }
        let further = hazards.dropFirst().map(\.title)
        if !further.isEmpty { parts.append("außerdem " + further.joined(separator: ", ")) }
        if values.count == 2 && values[1] == 0 { parts.append("keine Zusatzgefahr") }
        if reactsWithWater { parts.append("reagiert gefährlich mit Wasser") }
        return parts.joined(separator: "; ")
    }

    /// Giftiges Gas (2 mit 6).
    public var isToxicGas: Bool { values.first == 2 && values.dropFirst().contains(6) }
    /// Entzündbares Gas (2 mit 3) – Explosionsgefahr.
    public var isFlammableGas: Bool { values.first == 2 && values.dropFirst().contains(3) }
    /// 9 an zweiter oder dritter Stelle: Gefahr einer spontanen heftigen Reaktion.
    public var isViolentReaction: Bool { values.dropFirst().contains(9) }

    /// Sonderfälle mit eigener Bedeutung (Auswahl aus ADR 5.3.2.3.2).
    static let special: [String: String] = [
        "20": "erstickendes Gas oder Gas ohne Zusatzgefahr",
        "22": "tiefgekühlt verflüssigtes Gas, erstickend",
        "223": "tiefgekühlt verflüssigtes Gas, entzündbar",
        "225": "tiefgekühlt verflüssigtes Gas, oxidierend (brandfördernd)",
        "23": "entzündbares Gas",
        "239": "entzündbares Gas, das spontan zu einer heftigen Reaktion führen kann",
        "25": "oxidierendes (brandförderndes) Gas",
        "26": "giftiges Gas",
        "263": "giftiges Gas, entzündbar",
        "265": "giftiges Gas, oxidierend (brandfördernd)",
        "268": "giftiges Gas, ätzend",
        "30": "entzündbarer flüssiger Stoff (Flammpunkt 23–60 °C) oder selbsterhitzungsfähig",
        "33": "leicht entzündbarer flüssiger Stoff (Flammpunkt unter 23 °C)",
        "333": "selbstentzündlicher (pyrophorer) flüssiger Stoff",
        "336": "leicht entzündbarer flüssiger Stoff, giftig",
        "338": "leicht entzündbarer flüssiger Stoff, ätzend",
        "40": "entzündbarer fester Stoff oder selbsterhitzungsfähig",
        "423": "fester Stoff, der mit Wasser entzündbare Gase bildet",
        "44": "entzündbarer fester Stoff, bei erhöhter Temperatur geschmolzen",
        "46": "entzündbarer oder selbsterhitzungsfähiger fester Stoff, giftig",
        "50": "oxidierender (brandfördernder) Stoff",
        "539": "entzündbares organisches Peroxid",
        "558": "stark oxidierender (brandfördernder) Stoff, ätzend",
        "559": "stark oxidierender (brandfördernder) Stoff, der spontan zu einer heftigen Reaktion führen kann",
        "58": "oxidierender (brandfördernder) Stoff, ätzend",
        "59": "oxidierender (brandfördernder) Stoff, der spontan zu einer heftigen Reaktion führen kann",
        "60": "giftiger oder schwach giftiger Stoff",
        "606": "ansteckungsgefährlicher Stoff",
        "66": "sehr giftiger Stoff",
        "80": "ätzender oder schwach ätzender Stoff",
        "856": "ätzender Stoff, oxidierend (brandfördernd) und giftig",
        "86": "ätzender Stoff, giftig",
        "88": "stark ätzender Stoff",
        "886": "stark ätzender Stoff, giftig",
        "90": "umweltgefährdender Stoff; verschiedene gefährliche Stoffe",
        "99": "verschiedene gefährliche Stoffe, in erwärmtem Zustand befördert",
    ]
}

/// Gefahr, für die eine Ziffer der Gefahrnummer steht.
public enum Hazard: String, CaseIterable, Codable, Sendable {
    case gas, flammableLiquid, flammableSolid, oxidizing, toxic, radioactive, corrosive, violentReaction, miscellaneous

    init?(digit: Int) {
        switch digit {
        case 2: self = .gas
        case 3: self = .flammableLiquid
        case 4: self = .flammableSolid
        case 5: self = .oxidizing
        case 6: self = .toxic
        case 7: self = .radioactive
        case 8: self = .corrosive
        case 9: self = .violentReaction
        default: return nil
        }
    }

    public var title: String {
        switch self {
        case .gas: "Gas unter Druck bzw. Gasentwicklung"
        case .flammableLiquid: "entzündbar (Flüssigkeit, Dampf oder Gas)"
        case .flammableSolid: "entzündbarer fester Stoff"
        case .oxidizing: "brandfördernd"
        case .toxic: "giftig oder ansteckungsgefährlich"
        case .radioactive: "radioaktiv"
        case .corrosive: "ätzend"
        case .violentReaction: "Gefahr einer heftigen Reaktion"
        case .miscellaneous: "verschiedene gefährliche Stoffe"
        }
    }

    /// Erste Hinweise für den Rettungsdienst – allgemein gehalten, ersetzt keine Stoffdaten.
    public var advice: String {
        switch self {
        case .gas: "Gaswolke möglich: Aufstellung gegen den Wind und möglichst erhöht; tiefgekühlte Gase verursachen Kälteverbrennungen."
        case .flammableLiquid, .flammableSolid: "Zündquellen fernhalten: Fahrzeuge nicht im Gefahrenbereich, Motor aus, kein Funk/Handy direkt an der Austrittsstelle."
        case .oxidizing: "Fördert Brände stark: Kontakt mit brennbaren Stoffen (Kleidung, Decken) vermeiden."
        case .toxic: "Nur mit Atemschutz in den Gefahrenbereich – Patienten von der Feuerwehr an der Grenze übernehmen; kontaminierte Patienten erst nach Dekontamination transportieren."
        case .radioactive: "Abstand halten, Aufenthaltsdauer kurz, Messung und Freigabe durch die Feuerwehr abwarten."
        case .corrosive: "Haut- und Augenkontakt vermeiden, Schutzbrille und Handschuhe; betroffene Haut nach Dekontamination lange spülen."
        case .violentReaction: "Erhöhte Explosions- bzw. Reaktionsgefahr: größeren Abstand halten."
        case .miscellaneous: "Stoffspezifische Gefahr – Angaben im Beförderungspapier bzw. bei der Feuerwehr erfragen."
        }
    }
}

/// Liest die zwei Zahlen einer Warntafel aus erkanntem Text (Kamera): oben die Gefahrnummer
/// (2–3 Ziffern, ggf. mit „X“), unten die UN-Nummer (4 Ziffern).
public enum HazardPlateReading {
    public static func parse(_ texts: [String]) -> (hazard: HazardNumber?, un: Int?) {
        var hazard: HazardNumber?
        var un: Int?
        for text in texts {
            let cleaned = String(text.uppercased().map { $0.isLetter || $0.isNumber ? $0 : " " })
            var tokens = cleaned.split(separator: " ").map(String.init)
            // „X 423“ als ein Zeichen lesen.
            var index = 0
            while index < tokens.count - 1 {
                if tokens[index] == "X", tokens[index + 1].allSatisfy(\.isNumber) {
                    tokens[index] = "X" + tokens[index + 1]
                    tokens.remove(at: index + 1)
                }
                index += 1
            }
            for token in tokens {
                let unDigits = token.hasPrefix("UN") ? String(token.dropFirst(2)) : token
                if un == nil, unDigits.count == 4, unDigits.allSatisfy(\.isNumber), let value = HazmatSubstance.parseUN(unDigits) {
                    un = value
                } else if hazard == nil, token.count <= 4, let number = HazardNumber(token) {
                    hazard = number
                }
            }
        }
        return (hazard, un)
    }
}
