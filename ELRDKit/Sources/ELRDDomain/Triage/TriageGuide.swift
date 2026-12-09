import Foundation

/// Sichtungsalgorithmus für die geführte Sichtung (Schritt 87, Einstellung).
///
/// Die Fragen sind als Daten hinterlegt und fachlich von Jonas zu prüfen (E104,
/// E107). Quellen: mSTaRT Erwachsene, Vorsichtung Trauma (BF München, V 4.1, 2018);
/// PRIOR® (Primäres Ranking zur Initialen Orientierung im Rettungsdienst).
public enum TriageAlgorithm: String, Codable, Sendable, CaseIterable, Identifiable, DisplayNamed {
    case mstart
    case prior

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mstart: "mSTaRT"
        case .prior: "PRIOR"
        }
    }

    public var detail: String {
        switch self {
        case .mstart: "Vorsichtung nach Vitalfunktionen (Atmung, Atemfrequenz, Radialispuls, Befolgen von Aufforderungen)"
        case .prior: "Priorisierung nach ABCDE, für Rettungsfachpersonal"
        }
    }
}

/// Was nach einer Antwort folgt.
public enum TriageStep: Equatable, Sendable {
    case next
    /// Weiter mit der Frage dieser Kennung (überspringt die dazwischen).
    case goTo(String)
    /// Ergebnis mit Begründung (steht im Protokoll und im Vorschlag).
    case result(Sichtungskategorie, reason: String)
}

/// Eine Ja/Nein-Frage des Algorithmus.
public struct TriageQuestion: Identifiable, Equatable, Sendable {
    public let id: String
    /// Kurzform fürs Protokoll, z. B. „Atmung“.
    public let short: String
    public let text: String
    public let hint: String?
    public let onYes: TriageStep
    public let onNo: TriageStep
    /// Sofortmaßnahme, wenn mit Ja beantwortet (z. B. „Blutung stoppen“).
    public let measureOnYes: String?
    public let measureOnNo: String?

    init(_ id: String, _ short: String, _ text: String, hint: String? = nil,
         yes: TriageStep = .next, no: TriageStep = .next,
         measureOnYes: String? = nil, measureOnNo: String? = nil) {
        self.id = id
        self.short = short
        self.text = text
        self.hint = hint
        onYes = yes
        onNo = no
        self.measureOnYes = measureOnYes
        self.measureOnNo = measureOnNo
    }
}

/// Vorschlag am Ende der geführten Sichtung – übernommen wird er per Tipp (E104).
public struct TriageSuggestion: Equatable, Sendable {
    public let algorithm: TriageAlgorithm
    /// Kindgerechte Variante (Schritt 155).
    public let isChild: Bool
    public let triage: Sichtungskategorie
    public let reason: String
    public let measures: [String]
    /// Antworten in Kurzform, z. B. „Atmung ja, AF 10–30 nein“ (ohne Namen).
    public let answers: String

    /// Text fürs Protokoll.
    public var protocolText: String {
        "Sichtung nach \(TriageGuide.methodName(algorithm, isChild: isChild)): \(answers) → \(triage.shortName) (\(reason))"
    }
}

/// Ablauf einer geführten Sichtung: Fragen der Reihe nach (mit Sprüngen), Zurück möglich.
public struct TriageSession: Equatable, Sendable {
    public let algorithm: TriageAlgorithm
    /// Kindgerechte Variante (Schritt 155).
    public let isChild: Bool
    public let questions: [TriageQuestion]
    public private(set) var answers: [Bool] = []
    /// Stellen der gestellten Fragen in `questions` (gleich lang wie `answers`).
    public private(set) var path: [Int] = []
    public private(set) var suggestion: TriageSuggestion?

    public init(algorithm: TriageAlgorithm, isChild: Bool = false) {
        self.algorithm = algorithm
        self.isChild = isChild
        questions = TriageGuide.questions(for: algorithm, isChild: isChild)
    }

    /// Name fürs Protokoll und den Titel, z. B. „mSTaRT Kind (JumpSTART)“.
    public var methodName: String { TriageGuide.methodName(algorithm, isChild: isChild) }

    /// Bisher gestellte Fragen mit Antwort, in Reihenfolge.
    public var answered: [(question: TriageQuestion, yes: Bool)] {
        zip(path, answers).map { (questions[$0.0], $0.1) }
    }

    /// Aktuelle Frage (`nil`, sobald ein Vorschlag feststeht).
    public var current: TriageQuestion? {
        guard suggestion == nil, let index = nextIndex else { return nil }
        return questions[index]
    }

    public var progress: Double {
        guard suggestion == nil else { return 1 }
        let position = nextIndex ?? questions.count
        return Double(position) / Double(max(questions.count, 1))
    }

    /// Stelle der nächsten Frage aus der letzten Antwort.
    private var nextIndex: Int? {
        guard let last = path.last, let yes = answers.last else { return questions.isEmpty ? nil : 0 }
        switch yes ? questions[last].onYes : questions[last].onNo {
        case .next: return last + 1 < questions.count ? last + 1 : nil
        case .goTo(let id): return questions.firstIndex { $0.id == id }
        case .result: return nil
        }
    }

    public mutating func answer(_ yes: Bool) {
        guard suggestion == nil, let index = nextIndex else { return }
        let question = questions[index]
        path.append(index)
        answers.append(yes)
        if case .result(let triage, let reason) = yes ? question.onYes : question.onNo {
            suggestion = makeSuggestion(triage, reason: reason)
        }
    }

    /// Letzte Antwort zurücknehmen.
    public mutating func back() {
        guard !answers.isEmpty else { return }
        answers.removeLast()
        path.removeLast()
        suggestion = nil
    }

    private func makeSuggestion(_ triage: Sichtungskategorie, reason: String) -> TriageSuggestion {
        var measures: [String] = []
        var parts: [String] = []
        for (question, yes) in answered {
            parts.append("\(question.short) \(yes ? "ja" : "nein")")
            if let measure = yes ? question.measureOnYes : question.measureOnNo { measures.append(measure) }
        }
        return TriageSuggestion(algorithm: algorithm, isChild: isChild, triage: triage, reason: reason, measures: measures, answers: parts.joined(separator: ", "))
    }
}

/// Fragen der Algorithmen.
public enum TriageGuide {
    public static func questions(for algorithm: TriageAlgorithm, isChild: Bool) -> [TriageQuestion] {
        switch algorithm {
        case .mstart: isChild ? mstartChild : mstart
        case .prior: prior(isChild: isChild)
        }
    }

    /// Bezeichnung des Verfahrens fürs Protokoll.
    public static func methodName(_ algorithm: TriageAlgorithm, isChild: Bool) -> String {
        guard isChild else { return algorithm.displayName }
        switch algorithm {
        case .mstart: return "mSTaRT Kind (JumpSTART)"
        case .prior: return "PRIOR (Kind)"
        }
    }

    /// Kurzbeschreibung der Kinder-Variante für die Sichtungshilfe.
    public static func childDetail(_ algorithm: TriageAlgorithm) -> String {
        switch algorithm {
        case .mstart: "Kindgerechte Grenzwerte: Atemfrequenz 15–45/min, peripherer Puls, Reaktion (AVPU); bei Atemstillstand mit Puls 5 Beatmungen."
        case .prior: "Zusätzlich Warnzeichen beim Kind (Zyanose, Nasenflügeln, Blässe, Lethargie, Hauteinblutungen)."
        }
    }

    /// Bis zu diesem Alter (ausschließlich) gilt die kindgerechte Sichtung (Schritt 155).
    /// JumpSTART ist für Kinder bis etwa zur Pubertät gedacht; Jugendliche werden wie
    /// Erwachsene gesichtet. Fachlich von Jonas zu prüfen (E135).
    public static let childTriageAgeLimit = 12

    /// Ob für diesen Patienten die kindgerechte Variante vorgeschlagen wird: bekanntes
    /// Alter unter `childTriageAgeLimit`, oder als „Kind“ markiert ohne bekanntes Alter.
    /// In der Sichtungshilfe lässt sich die Variante jederzeit umschalten.
    public static func usesChildTriage(_ patient: Patient, at date: Date) -> Bool {
        if let age = patient.age(at: date) { return age < childTriageAgeLimit }
        return patient.isChild
    }

    /// mSTaRT Erwachsene (Vorsichtung Trauma).
    static let mstart: [TriageQuestion] = [
        TriageQuestion(
            "breathing", "Atmung", "Atmung vorhanden?",
            hint: "Falls nicht: Atemwege freimachen und erneut prüfen.",
            no: .result(.verstorben, reason: "keine Atmung nach Freimachen der Atemwege – Todesfeststellung durch Arzt"),
            measureOnNo: "Kennzeichnen, in Auffindesituation belassen"
        ),
        TriageQuestion(
            "rate", "AF 10–30", "Atemfrequenz zwischen 10 und 30 pro Minute?",
            no: .result(.sk1, reason: "Atemfrequenz unter 10 oder über 30/min")
        ),
        TriageQuestion(
            "pulse", "Radialispuls", "Radialispuls tastbar?",
            no: .result(.sk1, reason: "kein Radialispuls")
        ),
        TriageQuestion(
            "commands", "Befolgt Aufforderungen", "Befolgt einfache Aufforderungen?",
            hint: "z. B. „Drücken Sie meine Hand.“",
            no: .result(.sk1, reason: "befolgt keine einfachen Aufforderungen")
        ),
        TriageQuestion(
            "stridor", "Stridor", "Inhalationstrauma mit Stridor?",
            yes: .result(.sk1, reason: "Inhalationstrauma mit Stridor")
        ),
        TriageQuestion(
            "bleeding", "Spritzende Blutung", "Spritzende Blutung?",
            yes: .result(.sk1, reason: "spritzende Blutung"),
            measureOnYes: "Blutung stoppen"
        ),
        TriageQuestion(
            "walking", "Gehfähig", "Gehfähig?",
            hint: "Gehfähige zur Sammelstelle für Leichtverletzte (Nachsichtung).",
            yes: .result(.sk3, reason: "gehfähig, Vitalfunktionen unauffällig"),
            no: .result(.sk2, reason: "nicht gehfähig, Vitalfunktionen unauffällig")
        ),
    ]

    /// mSTaRT für Kinder nach JumpSTART (Romig, 1995/2002) mit den mSTaRT-Ergänzungen
    /// Stridor und spritzende Blutung (Schritt 155, E135). Unterschiede zu Erwachsenen:
    /// Atemstillstand mit Puls → 5 Beatmungen; Atemfrequenz 15–45/min; peripherer Puls;
    /// AVPU statt „befolgt Aufforderungen“. Fachlich von Jonas zu prüfen.
    static let mstartChild: [TriageQuestion] = [
        TriageQuestion(
            "breathing", "Atmung", "Atmung vorhanden?",
            hint: "Falls nicht: Atemwege freimachen und erneut prüfen.",
            yes: .goTo("rate")
        ),
        TriageQuestion(
            "apneaPulse", "Puls bei Atemstillstand", "Peripherer Puls tastbar?",
            hint: "Kind atmet auch nach Freimachen der Atemwege nicht.",
            no: .result(.verstorben, reason: "keine Atmung, kein peripherer Puls – Todesfeststellung durch Arzt"),
            measureOnNo: "Kennzeichnen, in Auffindesituation belassen"
        ),
        TriageQuestion(
            "rescueBreaths", "Atmung nach 5 Beatmungen", "Setzt die Atmung nach 5 Beatmungen ein?",
            hint: "Jetzt 5 Beatmungen geben (ca. 15 Sekunden).",
            yes: .result(.sk1, reason: "Atmung erst nach Beatmung"),
            no: .result(.verstorben, reason: "keine Atmung nach 5 Beatmungen – Todesfeststellung durch Arzt"),
            measureOnYes: "Atemwege freihalten",
            measureOnNo: "Kennzeichnen, in Auffindesituation belassen"
        ),
        TriageQuestion(
            "rate", "AF 15–45", "Atemfrequenz zwischen 15 und 45 pro Minute?",
            no: .result(.sk1, reason: "Atemfrequenz unter 15 oder über 45/min (Kind)")
        ),
        TriageQuestion(
            "pulse", "Peripherer Puls", "Peripherer Puls tastbar?",
            hint: "Am Arm (Radialis) oder am Fuß",
            no: .result(.sk1, reason: "kein peripherer Puls (Kind)")
        ),
        TriageQuestion(
            "avpu", "Reaktion (AVPU)", "Reagiert angemessen?",
            hint: "Wach, reagiert auf Ansprache oder wehrt Schmerz gezielt ab = ja. Ungezielte Reaktion auf Schmerz oder keine Reaktion = nein.",
            no: .result(.sk1, reason: "reagiert nicht angemessen (AVPU: P ungezielt oder U)")
        ),
        TriageQuestion(
            "stridor", "Stridor", "Inhalationstrauma mit Stridor?",
            yes: .result(.sk1, reason: "Inhalationstrauma mit Stridor")
        ),
        TriageQuestion(
            "bleeding", "Spritzende Blutung", "Spritzende Blutung?",
            yes: .result(.sk1, reason: "spritzende Blutung"),
            measureOnYes: "Blutung stoppen"
        ),
        TriageQuestion(
            "walking", "Gehfähig", "Gehfähig?",
            hint: "Säuglinge und Kleinkinder, die noch nicht laufen können: nein. Gehfähige Kinder nicht allein lassen – mit Begleitperson zur Sammelstelle.",
            yes: .result(.sk3, reason: "gehfähig, Vitalfunktionen für das Alter unauffällig"),
            no: .result(.sk2, reason: "nicht gehfähig, Vitalfunktionen für das Alter unauffällig")
        ),
    ]

    /// PRIOR: lebensbedrohliche Blutung, dann A–E, dann Gehfähigkeit.
    static func prior(isChild: Bool) -> [TriageQuestion] {
        var questions = [
            TriageQuestion(
                "bleeding", "Lebensbedrohliche Blutung", "Lebensbedrohliche Blutung?",
                yes: .result(.sk1, reason: "lebensbedrohliche Blutung – schnellstmöglicher Transport"),
                measureOnYes: "Blutung stoppen"
            ),
            TriageQuestion(
                "a", "A", "Bewusstlos oder (drohende) Verlegung der Atemwege?",
                yes: .result(.sk1, reason: "A – Atemweg"),
                measureOnYes: "Atemwege freimachen, Seitenlage"
            ),
            TriageQuestion(
                "b", "B", "Atemstörung?",
                hint: "Atemstillstand, deutlich gestörte Atemfrequenz, lautes krankhaftes Atemgeräusch",
                yes: .result(.sk1, reason: "B – Atmung"),
                measureOnYes: "Atemwege freimachen"
            ),
            TriageQuestion(
                "c", "C", "Kreislaufstörung?",
                hint: "kein Radialispuls, deutlich verzögerte Nagelbettfüllung, starke Blutung",
                yes: .result(.sk1, reason: "C – Kreislauf"),
                measureOnYes: "Starke Blutung stoppen"
            ),
            TriageQuestion(
                "d", "D", "Bewusstseinsstörung?",
                hint: "desorientiert bis somnolent, befolgt einfache Aufforderungen nicht",
                yes: .result(.sk1, reason: "D – Bewusstsein")
            ),
            TriageQuestion(
                "e", "E", "Starke Schmerzen am Körperstamm?",
                hint: "Thorax, Abdomen, Becken",
                yes: .result(.sk1, reason: "E – Schmerzen Körperstamm")
            ),
        ]
        if isChild {
            questions.append(TriageQuestion(
                "child", "Kind", "Zyanose, Nasenflügeln, Blässe, Lethargie oder punktförmige Hauteinblutungen?",
                yes: .result(.sk1, reason: "Zusatzzeichen beim Kind")
            ))
        }
        questions.append(TriageQuestion(
            "walking", "Gehfähig", "Kann ohne Hilfe gehen?",
            yes: .result(.sk3, reason: "A–E unauffällig, gehfähig"),
            no: .result(.sk2, reason: "A–E unauffällig, liegend bzw. nicht gehfähig")
        ))
        return questions
    }
}
