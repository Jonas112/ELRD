import SwiftUI
import ELRDDomain

// MARK: - Kurzhilfe je Bildschirm (Schritt 171, I-275)
//
// Inhalte als Daten: je Bildschirm eine Bildtafel mit nummerierten Markierungen,
// Abläufe Schritt für Schritt, Gesten, Tastaturkürzel, Tipps und die passenden
// Lernpfad-Schritte. Alles offline, ohne Bilddateien – die Bildtafeln werden aus
// einfachen Formen gezeichnet (hell/dunkel, jede Größe, keine Lizenzfrage).

/// Bildschirm, zu dem die Hilfe passt.
public enum HelpTopic: String, CaseIterable, Identifiable, Hashable, Sendable {
    case missions
    case overview
    case patients
    case patientDetail
    case organisation
    case map
    case journal

    public var id: String { rawValue }

    /// Hilfe zum gerade sichtbaren Teil des Einsatzes.
    public static func current(section: WorkspaceSection, patientOpen: Bool) -> HelpTopic {
        if patientOpen { return .patientDetail }
        switch section {
        case .overview: return .overview
        case .patients: return .patients
        case .organisation: return .organisation
        case .map: return .map
        case .journal: return .journal
        }
    }

    /// Themen, die im Einsatz zur Auswahl stehen (die Einsatzliste nur von dort).
    static let workspaceTopics: [HelpTopic] = [.overview, .patients, .patientDetail, .organisation, .map, .journal]

    var content: HelpPage { HelpLibrary.page(for: self) }

    /// Bereich, in den „Hinführen“ wechselt (Einsatzliste: keiner).
    var section: WorkspaceSection? {
        switch self {
        case .missions: nil
        case .overview: .overview
        case .patients, .patientDetail: .patients
        case .organisation: .organisation
        case .map: .map
        case .journal: .journal
        }
    }
}

/// Inhalt einer Hilfeseite.
struct HelpPage: Sendable {
    let topic: HelpTopic
    /// Kurzer Name im Themenwechsler („Lage“).
    let title: String
    let systemImage: String
    let tint: Color
    /// Ein, zwei Sätze: wozu der Bildschirm da ist.
    let summary: String
    /// Bildtafel mit Markierungen; die Nummern gehören zu `parts`.
    let scene: HelpScene
    /// „Auf einen Blick“: was die Markierungen zeigen (Nummer = Position + 1).
    let parts: [HelpPart]
    /// „So geht's“: häufige Abläufe.
    let tasks: [HelpTask]
    let gestures: [HelpGesture]
    let shortcuts: [HelpShortcut]
    /// „Gut zu wissen“.
    let tips: [String]
    /// Passende Schritte des Lernpfads (`TutorialStep.id`).
    let tutorialSteps: [Int]
}

/// Ein Teil der Bildtafel mit Erklärung.
struct HelpPart: Identifiable, Sendable {
    var id: String { title }
    let title: String
    let text: String
    /// Lage der Markierung auf der Bildtafel (0…1, links oben = 0,0).
    let marker: CGPoint
}

/// Ein Ablauf in wenigen Schritten.
struct HelpTask: Identifiable, Sendable {
    var id: String { title }
    let title: String
    let systemImage: String
    let steps: [String]
}

/// Geste mit bewegtem Bild.
struct HelpGesture: Identifiable, Sendable {
    enum Kind: CaseIterable, Sendable {
        case tap, longPress, drag, twoFingers, swipe

        var title: String {
            switch self {
            case .tap: "Tippen"
            case .longPress: "Gedrückt halten"
            case .drag: "Halten und ziehen"
            case .twoFingers: "Zwei Finger"
            case .swipe: "Wischen"
            }
        }

        var systemImage: String {
            switch self {
            case .tap: "hand.tap.fill"
            case .longPress: "hand.point.up.left.fill"
            case .drag: "hand.draw.fill"
            case .twoFingers: "hand.raised.fingers.spread.fill"
            case .swipe: "hand.point.up.left.fill"
            }
        }
    }

    var id: String { text }
    let kind: Kind
    /// Wo („Patientenzeile“).
    let target: String
    /// Was passiert.
    let text: String
}

/// Tastaturkürzel (Magic Keyboard).
struct HelpShortcut: Identifiable, Sendable {
    var id: String { keys }
    let keys: String
    let text: String
}

// MARK: - Bildtafel

/// Schematische Ansicht eines Bildschirms aus einfachen Formen.
struct HelpScene: Sendable {
    /// Breite : Höhe.
    var aspectRatio: CGFloat = 1.42
    let elements: [HelpSceneElement]
}

/// Farben der Bildtafel (folgen hell/dunkel).
enum HelpSceneColor: Equatable, Sendable {
    case rail, card, elevated, canvas, line, accent, accentSoft, map, water, road, warning, critical, success
    case triage(Sichtungskategorie)
    /// Schrift auf SK-Farbe (lesbar auch auf Gelb).
    case onTriage(Sichtungskategorie)

    var color: Color {
        switch self {
        case .rail: Color(uiColor: .secondarySystemBackground)
        case .card: Surface.card
        case .elevated: Surface.elevated
        case .canvas: Surface.canvas
        case .line: Color.secondary.opacity(0.35)
        case .accent: ActionFill.primary
        case .accentSoft: ActionFill.selected
        case .map: Color(red: 0.62, green: 0.78, blue: 0.55).opacity(0.55)
        case .water: Color(red: 0.45, green: 0.66, blue: 0.9).opacity(0.6)
        case .road: Color(uiColor: .systemBackground).opacity(0.9)
        case .warning: ActionFill.warning
        case .critical: ActionFill.critical
        case .success: StatusText.success
        case .triage(let category): Color.triage(category)
        case .onTriage(let category): Color.onTriage(category)
        }
    }
}

/// Baustein der Bildtafel; Maße in Anteilen der Tafel (0…1).
enum HelpSceneElement: Sendable {
    /// Fläche.
    case box(CGRect, HelpSceneColor, radius: CGFloat = 0.012)
    /// Umriss (z. B. Kreis auf der Karte).
    case outline(CGRect, HelpSceneColor, circle: Bool = false)
    /// Symbol; `size` = Anteil der Tafelbreite.
    case symbol(String, center: CGPoint, size: CGFloat, HelpSceneColor)
    /// Platzhalter für Text (graue Zeilen).
    case lines(CGRect, count: Int)
    /// Kurzer Text (z. B. „SK 1“); `size` = Anteil der Tafelbreite.
    case label(String, center: CGPoint, size: CGFloat, HelpSceneColor)
    /// Linie zwischen zwei Punkten (Straßen, Pfeile).
    case stroke([CGPoint], HelpSceneColor, width: CGFloat)
}

private extension CGRect {
    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        self.init(x: x, y: y, width: w, height: h)
    }
}

// MARK: - Inhalte

enum HelpLibrary {
    static func page(for topic: HelpTopic) -> HelpPage {
        switch topic {
        case .missions: missions
        case .overview: overview
        case .patients: patients
        case .patientDetail: patientDetail
        case .organisation: organisation
        case .map: map
        case .journal: journal
        }
    }

    /// Gleiche Leisten wie im Einsatz: Bereiche links, Lageleiste oben.
    static func workspaceFrame(selected: WorkspaceSection) -> [HelpSceneElement] {
        var elements: [HelpSceneElement] = [
            .box(CGRect(0, 0, 1, 1), .canvas, radius: 0),
            .box(CGRect(0, 0, 0.09, 1), .rail, radius: 0),
            .box(CGRect(0.09, 0, 0.91, 0.16), .card, radius: 0),
            // Einsatztitel
            .box(CGRect(0.115, 0.035, 0.27, 0.09), .elevated),
            .lines(CGRect(0.125, 0.05, 0.17, 0.06), count: 2),
            .box(CGRect(0.31, 0.055, 0.065, 0.05), .accent, radius: 0.02),
        ]
        let counters: [Sichtungskategorie] = [.sk1, .sk2, .sk3, .ungesichtet]
        for (index, category) in counters.enumerated() {
            let x = 0.53 + CGFloat(index) * 0.065
            elements.append(.box(CGRect(x, 0.03, 0.055, 0.1), .triage(category)))
            elements.append(.label(category.shortName, center: CGPoint(x: x + 0.0275, y: 0.06), size: 0.014, .onTriage(category)))
        }
        elements += [
            .box(CGRect(0.8, 0.03, 0.105, 0.1), .accent),
            .label("+ Patient", center: CGPoint(x: 0.8525, y: 0.08), size: 0.017, .card),
            .box(CGRect(0.92, 0.035, 0.06, 0.09), .elevated),
            .symbol("questionmark.circle.fill", center: CGPoint(x: 0.95, y: 0.08), size: 0.03, .accent),
        ]
        for (index, section) in WorkspaceSection.allCases.enumerated() {
            let y = 0.08 + CGFloat(index) * 0.115
            if section == selected {
                elements.append(.box(CGRect(0.012, y - 0.045, 0.066, 0.09), .accentSoft))
            }
            elements.append(.symbol(section.systemImage, center: CGPoint(x: 0.045, y: y), size: 0.026, section == selected ? .accent : .line))
        }
        for (index, symbol) in ["magnifyingglass", "doc.richtext", "bell"].enumerated() {
            elements.append(.symbol(symbol, center: CGPoint(x: 0.045, y: 0.74 + CGFloat(index) * 0.08), size: 0.022, .line))
        }
        elements.append(.symbol("rectangle.portrait.and.arrow.right", center: CGPoint(x: 0.045, y: 0.95), size: 0.02, .line))
        return elements
    }

    // MARK: Einsatzliste

    static let missions = HelpPage(
        topic: .missions,
        title: "Einsatzliste",
        systemImage: "list.bullet.rectangle",
        tint: .blue,
        summary: "Hier beginnt jeder Einsatz: neu anlegen, laufende fortsetzen, frühere ansehen. Alles bleibt auf diesem Gerät, bis du es teilst oder löschst.",
        scene: HelpScene(elements: [
            .box(CGRect(0, 0, 1, 1), .canvas, radius: 0),
            .box(CGRect(0, 0, 1, 0.13), .card, radius: 0),
            .lines(CGRect(0.04, 0.04, 0.2, 0.05), count: 1),
            .symbol("square.and.arrow.down", center: CGPoint(x: 0.79, y: 0.065), size: 0.024, .accent),
            .symbol("chart.bar.doc.horizontal", center: CGPoint(x: 0.84, y: 0.065), size: 0.024, .accent),
            .symbol("gearshape", center: CGPoint(x: 0.89, y: 0.065), size: 0.024, .accent),
            .symbol("person.crop.circle.fill", center: CGPoint(x: 0.94, y: 0.065), size: 0.026, .line),
            // Neuer Einsatz
            .box(CGRect(0.04, 0.17, 0.44, 0.2), .accent, radius: 0.02),
            .symbol("plus.circle.fill", center: CGPoint(x: 0.1, y: 0.27), size: 0.045, .card),
            .label("Neuer Einsatz", center: CGPoint(x: 0.27, y: 0.25), size: 0.026, .card),
            // Laufender Einsatz
            .box(CGRect(0.52, 0.17, 0.44, 0.2), .card, radius: 0.02),
            .box(CGRect(0.54, 0.2, 0.03, 0.14), .critical, radius: 0.008),
            .lines(CGRect(0.59, 0.2, 0.22, 0.1), count: 2),
            .box(CGRect(0.83, 0.24, 0.11, 0.07), .accent, radius: 0.02),
            .label("Fortsetzen", center: CGPoint(x: 0.885, y: 0.275), size: 0.015, .card),
            // Lernpfad
            .box(CGRect(0.04, 0.41, 0.92, 0.1), .card, radius: 0.02),
            .symbol("graduationcap.fill", center: CGPoint(x: 0.08, y: 0.46), size: 0.03, .accent),
            .lines(CGRect(0.12, 0.435, 0.4, 0.05), count: 1),
            // Frühere Einsätze
            .box(CGRect(0.04, 0.55, 0.92, 0.07), .elevated, radius: 0.02),
            .symbol("magnifyingglass", center: CGPoint(x: 0.07, y: 0.585), size: 0.02, .line),
            .box(CGRect(0.04, 0.65, 0.92, 0.32), .card, radius: 0.02),
            .lines(CGRect(0.07, 0.68, 0.5, 0.06), count: 1),
            .lines(CGRect(0.07, 0.78, 0.45, 0.06), count: 1),
            .lines(CGRect(0.07, 0.88, 0.55, 0.06), count: 1),
            .symbol("chevron.right", center: CGPoint(x: 0.93, y: 0.71), size: 0.014, .line),
            .symbol("chevron.right", center: CGPoint(x: 0.93, y: 0.81), size: 0.014, .line),
            .symbol("chevron.right", center: CGPoint(x: 0.93, y: 0.91), size: 0.014, .line),
        ]),
        parts: [
            HelpPart(title: "Neuer Einsatz",
                     text: "Startet sofort. Stichwort, Einsatzart und Ort reichen – alles andere ergänzt du später unter „Einsatzdaten“. Die Einsatzart bringt Alarmstichwort, Abschnitte und Checkliste mit.",
                     marker: CGPoint(x: 0.08, y: 0.2)),
            HelpPart(title: "Laufender Einsatz",
                     text: "Steht immer oben, auch bei Suche oder Jahresfilter. „Fortsetzen“ öffnet ihn genau dort, wo du warst.",
                     marker: CGPoint(x: 0.56, y: 0.2)),
            HelpPart(title: "Lernpfad",
                     text: "Geführte Übung in 10 Schritten: Patienten, Einheiten, Karte, Lagemeldung und Bericht. Sie zählt nicht in die Statistik.",
                     marker: CGPoint(x: 0.08, y: 0.42)),
            HelpPart(title: "Suche und frühere Einsätze",
                     text: "Sucht in Titel, Einsatzart, Ort und Nummer. Ohne Suche zeigt die Liste das aktuelle Jahr; frühere Jahre lassen sich einblenden.",
                     marker: CGPoint(x: 0.07, y: 0.585)),
            HelpPart(title: "Knöpfe oben rechts",
                     text: "Einsatz übernehmen (aus einer Datei, von einem Gerät in der Nähe oder per iCloud-Link), Statistik und Personensuche über alle Einsätze, Einstellungen und dein Konto.",
                     marker: CGPoint(x: 0.79, y: 0.065)),
        ],
        tasks: [
            HelpTask(title: "Einsatz anlegen", systemImage: "plus.circle", steps: [
                "„Neuer Einsatz“ antippen.",
                "Meldebild und Alarmstichwort eingeben, Einsatzart wählen.",
                "Einsatzort eintippen – auf der Karte lässt er sich später genau setzen.",
                "„Einsatz starten“ – der Einsatz läuft, die Laufzeit zählt.",
            ]),
            HelpTask(title: "Einsatz an ein anderes Gerät geben", systemImage: "square.and.arrow.up", steps: [
                "Einsatz in der Liste gedrückt halten.",
                "„Als Datei teilen …“ wählen und z. B. per AirDrop senden.",
                "Auf dem anderen Gerät: oben rechts „Einsatz übernehmen“ › „Einsatz aus Datei öffnen …“.",
            ]),
            HelpTask(title: "Gelöschten Einsatz zurückholen", systemImage: "arrow.uturn.backward", steps: [
                "Ganz unten „Gelöscht“ öffnen.",
                "Einsatz wählen und „Wiederherstellen“ antippen.",
                "„Endgültig löschen“ entfernt ihn mit allen Dateien – das lässt sich nicht rückgängig machen.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "Einsatzzeile", text: "Öffnet den Einsatz."),
            HelpGesture(kind: .longPress, target: "Einsatzzeile", text: "Menü: als Datei teilen, Personendaten entfernen, löschen."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘N", text: "Neuer Einsatz"),
        ],
        tips: [
            "Ein beendeter Einsatz ist nur noch zum Ansehen da. „Wieder öffnen“ im Einsatz hebt das auf.",
            "„Personendaten entfernen“ ersetzt Namen, Geburtsdaten und Freitext dauerhaft – die Zahlen für die Statistik bleiben.",
            "Übungen sind violett gekennzeichnet und zählen nicht in die Statistik.",
        ],
        tutorialSteps: []
    )

    // MARK: Lage

    static let overview = HelpPage(
        topic: .overview,
        title: "Lage",
        systemImage: WorkspaceSection.overview.systemImage,
        tint: .indigo,
        summary: "Das Lage-Cockpit zeigt auf einen Blick, wo der Einsatz steht und was jetzt zu tun ist. Von hier erreichst du alle Führungshilfen.",
        scene: HelpScene(elements: workspaceFrame(selected: .overview) + [
            // Kennzahlen
            .box(CGRect(0.115, 0.2, 0.19, 0.1), .card),
            .box(CGRect(0.315, 0.2, 0.19, 0.1), .card),
            .box(CGRect(0.515, 0.2, 0.19, 0.1), .card),
            .box(CGRect(0.715, 0.2, 0.26, 0.1), .card),
            .lines(CGRect(0.13, 0.22, 0.12, 0.06), count: 2),
            .lines(CGRect(0.33, 0.22, 0.12, 0.06), count: 2),
            .lines(CGRect(0.53, 0.22, 0.12, 0.06), count: 2),
            .lines(CGRect(0.73, 0.22, 0.15, 0.06), count: 2),
            // Offene Punkte
            .box(CGRect(0.115, 0.33, 0.42, 0.63), .card, radius: 0.02),
            .lines(CGRect(0.135, 0.355, 0.18, 0.04), count: 1),
            .box(CGRect(0.135, 0.42, 0.38, 0.11), .critical, radius: 0.015),
            .symbol("exclamationmark.triangle.fill", center: CGPoint(x: 0.16, y: 0.475), size: 0.022, .card),
            .box(CGRect(0.135, 0.55, 0.38, 0.09), .elevated, radius: 0.015),
            .box(CGRect(0.135, 0.66, 0.38, 0.09), .elevated, radius: 0.015),
            .box(CGRect(0.135, 0.77, 0.38, 0.09), .elevated, radius: 0.015),
            .lines(CGRect(0.17, 0.57, 0.25, 0.05), count: 1),
            .lines(CGRect(0.17, 0.68, 0.22, 0.05), count: 1),
            .lines(CGRect(0.17, 0.79, 0.27, 0.05), count: 1),
            .symbol("checkmark.circle", center: CGPoint(x: 0.49, y: 0.595), size: 0.02, .accent),
            .symbol("checkmark.circle", center: CGPoint(x: 0.49, y: 0.705), size: 0.02, .accent),
            .symbol("checkmark.circle", center: CGPoint(x: 0.49, y: 0.815), size: 0.02, .accent),
            // Werkzeuge
            .box(CGRect(0.56, 0.33, 0.415, 0.3), .card, radius: 0.02),
        ] + toolGrid + [
            // Kliniken
            .box(CGRect(0.56, 0.66, 0.415, 0.3), .card, radius: 0.02),
            .lines(CGRect(0.58, 0.68, 0.15, 0.04), count: 1),
            .box(CGRect(0.58, 0.75, 0.3, 0.035), .triage(.sk1)),
            .box(CGRect(0.58, 0.81, 0.22, 0.035), .triage(.sk2)),
            .box(CGRect(0.58, 0.87, 0.34, 0.035), .triage(.sk3)),
        ]),
        parts: [
            HelpPart(title: "Lageleiste",
                     text: "Immer sichtbar: Einsatztitel mit Laufzeit (Tipp öffnet die Einsatzdaten), Zähler je Sichtungskategorie und „+ Patient“. Ein Tipp auf einen Zähler zeigt genau diese Patienten. Welche Zähler hier stehen, stellst du in den Einstellungen ein.",
                     marker: CGPoint(x: 0.6, y: 0.17)),
            HelpPart(title: "Kennzahlen",
                     text: "Patienten gesamt, wartend und im Transport, freie Einheiten und Platzhalter. Sie rechnen sich mit jeder Eingabe neu.",
                     marker: CGPoint(x: 0.13, y: 0.2)),
            HelpPart(title: "Offene Punkte",
                     text: "Was Aufmerksamkeit braucht, dringendste zuerst: SK‑1-Patienten ohne Transport, fällige Nachsichtung oder Lagemeldung, überfällige Platzhalter, volle Kliniken. Ein Tipp führt direkt hin, der Haken nimmt den Punkt zur Kenntnis.",
                     marker: CGPoint(x: 0.135, y: 0.4)),
            HelpPart(title: "Führungshilfen",
                     text: "Lagemeldung, Checkliste, Führung und Kräfte, Kliniken, Kommunikationsplan, Telefonbuch, Übergabe an die Ablösung, Verpflegung und Gefahrgut – jeweils als eigenes Blatt.",
                     marker: CGPoint(x: 0.58, y: 0.35)),
            HelpPart(title: "Kliniken und Transportmittel",
                     text: "Wie viele Patienten welcher SK schon wohin gehen, im Vergleich zum gemeldeten Kontingent. Rot heißt: über Kontingent. Darunter der Bedarf an Fahrzeugen gegen das, was vor Ort ist.",
                     marker: CGPoint(x: 0.58, y: 0.69)),
            HelpPart(title: "Hilfe, Suche, Bericht, Meldungen",
                     text: "„?“ öffnet diese Hilfe. Links unten: Suche über alles (⌘K), Einsatzbericht als PDF und die Glocke mit Nachrichten und Hinweisen.",
                     marker: CGPoint(x: 0.95, y: 0.15)),
        ],
        tasks: [
            HelpTask(title: "Lagemeldung abgeben", systemImage: "antenna.radiowaves.left.and.right", steps: [
                "„Lagemeldung“ antippen – der Text entsteht aus den Daten (Lage, Patienten je SK, Gefahren, Abschnitte, Nachforderung).",
                "Ergänzen oder per Diktat ändern.",
                "Am Funk vorlesen und „Ins Tagebuch“ – damit startet der Takt für die nächste Meldung neu.",
            ]),
            HelpTask(title: "Offenen Punkt abarbeiten", systemImage: "exclamationmark.circle", steps: [
                "Punkt antippen: die App springt zum Patienten, zur Einheit oder zum passenden Blatt.",
                "Dort handeln, z. B. Transport einteilen. Der Punkt verschwindet von selbst.",
                "Ist nichts zu tun, mit dem Haken „zur Kenntnis nehmen“.",
            ]),
            HelpTask(title: "Patienten auf Kliniken verteilen", systemImage: "cross.case", steps: [
                "„Kliniken“ öffnen und je Klinik das Kontingent je SK eintragen.",
                "„Verteilung vorschlagen“: je Patient die nächste Klinik mit freiem Platz, SK 1 und Schockraum zuerst.",
                "Vorschläge abhaken oder ändern und übernehmen.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "SK-Zähler", text: "Zeigt die Patienten dieser Kategorie."),
            HelpGesture(kind: .tap, target: "Offener Punkt", text: "Führt zum Patienten, zur Einheit oder zum Blatt."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘1 … ⌘5", text: "Bereiche Lage bis Tagebuch"),
            HelpShortcut(keys: "⌘K", text: "Suche"),
            HelpShortcut(keys: "⌘E", text: "Einsatzdaten"),
            HelpShortcut(keys: "⌘R", text: "Bericht"),
            HelpShortcut(keys: "⇧⌘M", text: "Nachrichten"),
            HelpShortcut(keys: "⇧⌘P", text: "Neuer Patient"),
        ],
        tips: [
            "Gleichartige Punkte werden ab drei zusammengefasst – SK‑1-Patienten nie.",
            "Welche Punkte erscheinen und wann Erinnerungen kommen, stellst du unter Einstellungen › Einsatzhilfen ein.",
            "Neue offene Punkte erscheinen auch als Hinweis oben und – bei gesperrtem Gerät – als Mitteilung ohne Namen.",
        ],
        tutorialSteps: [9, 10]
    )

    private static let toolGrid: [HelpSceneElement] = {
        let symbols = ["antenna.radiowaves.left.and.right", "checklist", "person.3.sequence", "cross.case", "phone", "cup.and.saucer"]
        var elements: [HelpSceneElement] = []
        for (index, symbol) in symbols.enumerated() {
            let column = CGFloat(index % 3), row = CGFloat(index / 3)
            let rect = CGRect(0.575 + column * 0.13, 0.35 + row * 0.135, 0.12, 0.12)
            elements.append(.box(rect, .elevated, radius: 0.015))
            elements.append(.symbol(symbol, center: CGPoint(x: rect.midX, y: rect.midY), size: 0.026, .accent))
        }
        return elements
    }()

    // MARK: Patientenliste

    static let patients = HelpPage(
        topic: .patients,
        title: "Patienten",
        systemImage: WorkspaceSection.patients.systemImage,
        tint: .red,
        summary: "Alle Patienten des Einsatzes: in Sekunden anlegen, sichten, filtern und dem Transport zuführen. Die Nummer vergibt die App selbst.",
        scene: HelpScene(elements: workspaceFrame(selected: .patients) + [
            // Schnellanlage
            .box(CGRect(0.115, 0.19, 0.86, 0.14), .card, radius: 0.02),
        ] + quickAddButtons + [
            .box(CGRect(0.86, 0.21, 0.095, 0.1), .elevated, radius: 0.015),
            .symbol("barcode.viewfinder", center: CGPoint(x: 0.9075, y: 0.26), size: 0.028, .accent),
            // Filter
            .box(CGRect(0.115, 0.36, 0.09, 0.055), .accentSoft, radius: 0.03),
            .box(CGRect(0.215, 0.36, 0.09, 0.055), .elevated, radius: 0.03),
            .box(CGRect(0.315, 0.36, 0.11, 0.055), .elevated, radius: 0.03),
            .box(CGRect(0.435, 0.36, 0.1, 0.055), .elevated, radius: 0.03),
            .box(CGRect(0.69, 0.36, 0.17, 0.055), .elevated, radius: 0.03),
            .symbol("magnifyingglass", center: CGPoint(x: 0.71, y: 0.3875), size: 0.016, .line),
            .symbol("arrow.up.arrow.down", center: CGPoint(x: 0.89, y: 0.3875), size: 0.02, .accent),
            .symbol("list.bullet", center: CGPoint(x: 0.94, y: 0.3875), size: 0.02, .accent),
        ] + patientRows),
        parts: [
            HelpPart(title: "Schnellanlage",
                     text: "Ein Tipp auf eine Sichtungskategorie legt einen Patienten mit der nächsten freien Nummer an. „Rückgängig“ unten nimmt es 6 Sekunden lang zurück.",
                     marker: CGPoint(x: 0.13, y: 0.2)),
            HelpPart(title: "Anhängekarte scannen",
                     text: "Barcode der Patientenanhängekarte mit der Kamera lesen: bekannter Patient öffnet sich, sonst wird er angelegt. Am iPhone auch per NFC.",
                     marker: CGPoint(x: 0.94, y: 0.2)),
            HelpPart(title: "Filter nach Stand",
                     text: "Alle, Warten, Zugeordnet, Transport, Entlassen – mit Zählern. Ein SK-Filter aus der Lageleiste erscheint als eigene Kapsel mit ✕.",
                     marker: CGPoint(x: 0.13, y: 0.36)),
            HelpPart(title: "Suche, Sortierung, Darstellung",
                     text: "Suche nach Nummer, Name, Karte oder Merkmal. Sortierung nach SK oder Nummer. Darstellung als Liste, Kacheln oder Transport-Board.",
                     marker: CGPoint(x: 0.9, y: 0.36)),
            HelpPart(title: "Patientenzeile",
                     text: "Nummer in SK-Farbe, Name oder Merkmale, Einheit und Zielklinik. Tipp öffnet den Patienten; gedrückt halten zeigt das Menü mit „Sichtung ändern“.",
                     marker: CGPoint(x: 0.13, y: 0.48)),
        ],
        tasks: [
            HelpTask(title: "Viele Patienten schnell erfassen", systemImage: "person.badge.plus", steps: [
                "Je Patient einmal auf seine SK tippen – die Nummern zählen hoch.",
                "Nummer auf die Anhängekarte schreiben oder Karte scannen.",
                "Name, Merkmale und Verletzungen später in Ruhe nachtragen.",
            ]),
            HelpTask(title: "Transport organisieren", systemImage: "rectangle.split.3x1", steps: [
                "Darstellung „Transport-Board“ wählen: Spalten wartet, eingeteilt, abgefahren.",
                "Patienten in die nächste Spalte ziehen oder Transportmittel einteilen.",
                "Die Reihenfolge in „wartet“ ist die Abfahrtsreihenfolge – SK 1 zuerst.",
            ]),
            HelpTask(title: "Auskunft zum Verbleib geben", systemImage: "person.text.rectangle", steps: [
                "Knopf „Verbleibsliste“ öffnen.",
                "Nach Name oder Kartennummer suchen.",
                "Zielklinik und Stand ablesen oder die Liste als PDF teilen.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "SK-Knopf oben", text: "Neuer Patient mit dieser SK."),
            HelpGesture(kind: .tap, target: "Patientenzeile", text: "Öffnet den Patienten."),
            HelpGesture(kind: .longPress, target: "Patientenzeile", text: "Menü: öffnen, Sichtung ändern."),
            HelpGesture(kind: .drag, target: "Transport-Board", text: "Patient in die nächste Spalte ziehen."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⇧⌘P", text: "Neuer Patient"),
            HelpShortcut(keys: "⌘2", text: "Patienten"),
            HelpShortcut(keys: "⌘K", text: "Patient suchen"),
        ],
        tips: [
            "„Nr. doppelt“ heißt: zwei Patienten tragen dieselbe Nummer, z. B. weil zwei Geräte gleichzeitig angelegt haben. Im Patienten über „…“ zusammenführen.",
            "Auf dem iPad quer stehen Liste und Patient nebeneinander.",
            "Gelöschte Patienten behalten ihre Nummer und lassen sich aus dem Papierkorb zurückholen.",
        ],
        tutorialSteps: [1, 2, 6]
    )

    private static let quickAddButtons: [HelpSceneElement] = {
        let categories: [Sichtungskategorie] = [.sk1, .sk2, .sk3, .ungesichtet]
        var elements: [HelpSceneElement] = []
        for (index, category) in categories.enumerated() {
            let rect = CGRect(0.13 + CGFloat(index) * 0.18, 0.21, 0.17, 0.1)
            elements.append(.box(rect, .triage(category), radius: 0.015))
            elements.append(.label(category.shortName, center: CGPoint(x: rect.midX, y: rect.midY), size: 0.022, .onTriage(category)))
        }
        return elements
    }()

    private static let patientRows: [HelpSceneElement] = {
        let categories: [Sichtungskategorie] = [.sk1, .sk1, .sk2, .sk2, .sk3]
        var elements: [HelpSceneElement] = []
        for (index, category) in categories.enumerated() {
            let y = 0.45 + CGFloat(index) * 0.105
            elements.append(.box(CGRect(0.115, y, 0.86, 0.09), .card, radius: 0.012))
            elements.append(.box(CGRect(0.13, y + 0.015, 0.06, 0.06), .triage(category), radius: 0.01))
            elements.append(.lines(CGRect(0.21, y + 0.015, 0.25, 0.06), count: 2))
            elements.append(.box(CGRect(0.62, y + 0.025, 0.1, 0.04), .elevated, radius: 0.02))
            elements.append(.box(CGRect(0.74, y + 0.025, 0.14, 0.04), .elevated, radius: 0.02))
            elements.append(.symbol("chevron.right", center: CGPoint(x: 0.95, y: y + 0.045), size: 0.012, .line))
        }
        return elements
    }()

    // MARK: Patient

    static let patientDetail = HelpPage(
        topic: .patientDetail,
        title: "Patient",
        systemImage: "person.text.rectangle",
        tint: .orange,
        summary: "Alles zu einem Patienten in drei Spalten: Person, Zustand und Transport. Jede Eingabe wird sofort gespeichert – es gibt keinen Speichern-Knopf.",
        scene: HelpScene(elements: workspaceFrame(selected: .patients) + [
            // Kopf
            .box(CGRect(0.115, 0.19, 0.09, 0.08), .triage(.sk1), radius: 0.012),
            .label("A-12", center: CGPoint(x: 0.16, y: 0.23), size: 0.02, .onTriage(.sk1)),
            .lines(CGRect(0.22, 0.195, 0.3, 0.07), count: 2),
            .symbol("chevron.up", center: CGPoint(x: 0.84, y: 0.23), size: 0.018, .accent),
            .symbol("chevron.down", center: CGPoint(x: 0.885, y: 0.23), size: 0.018, .accent),
            .symbol("ellipsis.circle", center: CGPoint(x: 0.94, y: 0.23), size: 0.022, .accent),
            // Person
            .box(CGRect(0.115, 0.3, 0.27, 0.66), .card, radius: 0.02),
            .lines(CGRect(0.135, 0.32, 0.1, 0.04), count: 1),
            .box(CGRect(0.135, 0.38, 0.23, 0.06), .elevated, radius: 0.01),
            .box(CGRect(0.135, 0.46, 0.23, 0.06), .elevated, radius: 0.01),
            .box(CGRect(0.135, 0.54, 0.11, 0.06), .elevated, radius: 0.01),
            .box(CGRect(0.255, 0.54, 0.11, 0.06), .elevated, radius: 0.01),
            .box(CGRect(0.135, 0.62, 0.23, 0.12), .elevated, radius: 0.01),
            // Zustand
            .box(CGRect(0.4, 0.3, 0.28, 0.66), .card, radius: 0.02),
            .lines(CGRect(0.42, 0.32, 0.1, 0.04), count: 1),
        ] + detailTriageButtons + [
            .box(CGRect(0.42, 0.47, 0.24, 0.06), .accentSoft, radius: 0.01),
            .symbol("list.bullet.clipboard", center: CGPoint(x: 0.44, y: 0.5), size: 0.018, .accent),
            .lines(CGRect(0.46, 0.485, 0.15, 0.03), count: 1),
            .symbol("figure.stand", center: CGPoint(x: 0.47, y: 0.69), size: 0.06, .line),
            .lines(CGRect(0.52, 0.6, 0.14, 0.18), count: 3),
            .box(CGRect(0.42, 0.84, 0.24, 0.08), .elevated, radius: 0.01),
            // Transport
            .box(CGRect(0.695, 0.3, 0.28, 0.66), .card, radius: 0.02),
            .lines(CGRect(0.715, 0.32, 0.1, 0.04), count: 1),
            .box(CGRect(0.715, 0.38, 0.07, 0.05), .accentSoft, radius: 0.02),
            .box(CGRect(0.795, 0.38, 0.07, 0.05), .elevated, radius: 0.02),
            .box(CGRect(0.875, 0.38, 0.07, 0.05), .elevated, radius: 0.02),
            .box(CGRect(0.715, 0.47, 0.11, 0.05), .accentSoft, radius: 0.02),
            .box(CGRect(0.835, 0.47, 0.11, 0.05), .elevated, radius: 0.02),
            .box(CGRect(0.715, 0.54, 0.11, 0.05), .elevated, radius: 0.02),
            .box(CGRect(0.715, 0.82, 0.24, 0.09), .accent, radius: 0.015),
            .label("Transport starten", center: CGPoint(x: 0.835, y: 0.865), size: 0.016, .card),
        ]),
        parts: [
            HelpPart(title: "Kopf",
                     text: "Nummer in SK-Farbe, Name oder „Name unbekannt“, dazu Karte, ILS-Nummer, Merkmale, Erfassungszeit und Stand. Mit ▲ ▼ blätterst du zum vorigen und nächsten Patienten der Liste.",
                     marker: CGPoint(x: 0.13, y: 0.19)),
            HelpPart(title: "Weitere Aktionen „…“",
                     text: "Übergabe nach ATMIST zum Vorlesen, Anhängekarte zuordnen, mit einem doppelt erfassten Patienten zusammenführen, als Lehrfall markieren, löschen.",
                     marker: CGPoint(x: 0.94, y: 0.19)),
            HelpPart(title: "Person",
                     text: "Name, Geburtsdatum (TT.MM.JJJJ, auch verkürzt) oder geschätztes Alter, Geschlecht, Kind, Erkennungsmerkmale und Fundort. Alles freiwillig – unbekannte Patienten bleiben über Nummer und Merkmale auffindbar.",
                     marker: CGPoint(x: 0.135, y: 0.38)),
            HelpPart(title: "Sichtung",
                     text: "SK per Tipp setzen. Die Sichtungshilfe (mSTaRT oder PRIOR, bei Kindern die Kindervariante) fragt Schritt für Schritt und schlägt die SK mit Begründung vor. „Nachsichtung: bleibt SK“ bestätigt die bisherige Kategorie.",
                     marker: CGPoint(x: 0.42, y: 0.38)),
            HelpPart(title: "Verletzungen und Zustand",
                     text: "Verletzungen nach Körperregion und Seite aus dem Katalog, Kreislauf, intubiert, Schockraum. IVENA (RMI, Priorität, PZC) lässt sich einklappen.",
                     marker: CGPoint(x: 0.42, y: 0.6)),
            HelpPart(title: "Einheit und Zielklinik",
                     text: "Fahrzeuge als Chips: zugeordnete zuerst, dann freie. Kliniken nach Entfernung, mit Anmeldestatus (angefragt, angemeldet …). Die Klinik-Voranmeldung entsteht daraus.",
                     marker: CGPoint(x: 0.715, y: 0.38)),
            HelpPart(title: "Transport starten",
                     text: "Mit Einheit und Klinik: Zeitstempel setzen, Patient wechselt in „Transport“. Ohne Transport: „Vor Ort entlassen“.",
                     marker: CGPoint(x: 0.715, y: 0.82)),
        ],
        tasks: [
            HelpTask(title: "Patient sichten", systemImage: "list.bullet.clipboard", steps: [
                "„Sichtungshilfe“ öffnen.",
                "Fragen beantworten (Gehfähigkeit, Atmung, Puls, Bewusstsein …).",
                "Vorschlag per Tipp übernehmen – die Antworten stehen im Protokoll.",
            ]),
            HelpTask(title: "Patient abtransportieren", systemImage: "car.side", steps: [
                "Unter Transport ein Fahrzeug wählen.",
                "Zielklinik wählen und Anmeldestatus setzen.",
                "„Transport starten“. Für die Klinik: „…“ › „Übergabe (ATMIST)“.",
            ]),
            HelpTask(title: "Doppelt erfassten Patienten bereinigen", systemImage: "arrow.triangle.merge", steps: [
                "„…“ › „Mit anderem Patienten zusammenführen …“.",
                "Den zweiten Eintrag wählen – mögliche Doppelte stehen oben.",
                "Bei Widersprüchen je Feld den richtigen Wert wählen.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "SK-Knopf", text: "Setzt die Sichtungskategorie mit Uhrzeit."),
            HelpGesture(kind: .tap, target: "Chip Einheit / Klinik", text: "Wählt aus; erneuter Tipp löst wieder."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘J", text: "Tagebucheintrag zum Einsatz"),
            HelpShortcut(keys: "⌘K", text: "Anderen Patienten suchen"),
        ],
        tips: [
            "Oben rechts zeigt „gespeichert“, dass alles sicher ist – auch wenn du den Patienten mitten in der Eingabe verlässt.",
            "Jede SK-Änderung bleibt mit Uhrzeit im Sichtungsverlauf; im Bericht erscheint sie als Diagramm.",
            "Ist der Patient ein Kind (unter 12 oder „Kind“ gesetzt), nutzt die Sichtungshilfe automatisch die Kindervariante.",
        ],
        tutorialSteps: [4, 5, 6]
    )

    private static let detailTriageButtons: [HelpSceneElement] = {
        let categories: [Sichtungskategorie] = [.sk1, .sk2, .sk3, .unverletzt]
        var elements: [HelpSceneElement] = []
        for (index, category) in categories.enumerated() {
            let rect = CGRect(0.42 + CGFloat(index) * 0.0625, 0.38, 0.055, 0.07)
            elements.append(.box(rect, .triage(category), radius: 0.01))
        }
        return elements
    }()

    // MARK: Einheiten

    static let organisation = HelpPage(
        topic: .organisation,
        title: "Einheiten",
        systemImage: WorkspaceSection.organisation.systemImage,
        tint: .teal,
        summary: "Abschnitte und Fahrzeuge des Einsatzes. Hier baust du die Ordnung auf: wer ist wo, wer transportiert wen, was ist noch alarmiert, aber nicht da.",
        scene: HelpScene(elements: workspaceFrame(selected: .organisation) + [
            .box(CGRect(0.115, 0.19, 0.16, 0.07), .accent, radius: 0.015),
            .label("+ Abschnitt", center: CGPoint(x: 0.195, y: 0.225), size: 0.016, .card),
            .box(CGRect(0.285, 0.19, 0.14, 0.07), .accentSoft, radius: 0.015),
            .label("+ Einheit", center: CGPoint(x: 0.355, y: 0.225), size: 0.016, .accent),
            .box(CGRect(0.55, 0.19, 0.06, 0.06), .accentSoft, radius: 0.03),
            .box(CGRect(0.62, 0.19, 0.06, 0.06), .elevated, radius: 0.03),
            .box(CGRect(0.69, 0.19, 0.06, 0.06), .elevated, radius: 0.03),
            .box(CGRect(0.76, 0.19, 0.21, 0.06), .elevated, radius: 0.03),
            // Abschnitt 1
            .box(CGRect(0.115, 0.3, 0.42, 0.66), .card, radius: 0.02),
            .lines(CGRect(0.135, 0.32, 0.2, 0.05), count: 1),
            .box(CGRect(0.44, 0.325, 0.07, 0.035), .accentSoft, radius: 0.01),
        ] + unitRows(x: 0.135, y: 0.39, count: 3) + [
            .box(CGRect(0.135, 0.73, 0.38, 0.2), .elevated, radius: 0.015),
            .lines(CGRect(0.15, 0.745, 0.18, 0.03), count: 1),
            .box(CGRect(0.15, 0.8, 0.05, 0.06), .triage(.sk2), radius: 0.008),
            .box(CGRect(0.21, 0.8, 0.05, 0.06), .triage(.sk3), radius: 0.008),
            // Abschnitt 2
            .box(CGRect(0.555, 0.3, 0.42, 0.42), .card, radius: 0.02),
            .lines(CGRect(0.575, 0.32, 0.2, 0.05), count: 1),
        ] + unitRows(x: 0.575, y: 0.39, count: 2) + [
            .outline(CGRect(0.555, 0.3, 0.42, 0.42), .accent),
            // Platzhalter
            .box(CGRect(0.555, 0.75, 0.42, 0.21), .card, radius: 0.02),
            .box(CGRect(0.575, 0.79, 0.38, 0.08), .elevated, radius: 0.012),
            .symbol("clock.badge.exclamationmark", center: CGPoint(x: 0.6, y: 0.83), size: 0.022, .warning),
            .lines(CGRect(0.63, 0.805, 0.2, 0.05), count: 1),
            .stroke([CGPoint(x: 0.33, y: 0.47), CGPoint(x: 0.45, y: 0.43), CGPoint(x: 0.6, y: 0.5)], .accent, width: 0.004),
            .symbol("hand.point.up.left.fill", center: CGPoint(x: 0.61, y: 0.54), size: 0.03, .accent),
        ]),
        parts: [
            HelpPart(title: "Abschnitt und Einheit anlegen",
                     text: "„+ Abschnitt“ aus den Stammdaten oder frei. „+ Einheit“: aus den Stammdaten, mit freiem Funkrufnamen oder als Platzhalter für ein alarmiertes, noch unbekanntes Fahrzeug.",
                     marker: CGPoint(x: 0.13, y: 0.19)),
            HelpPart(title: "Typfilter und Suche",
                     text: "Nur RTW, KTW, NEF, RTH … zeigen, mit Zählern. Die Suche findet Funkrufnamen und Typbezeichnungen.",
                     marker: CGPoint(x: 0.57, y: 0.19)),
            HelpPart(title: "Abschnittskarte",
                     text: "Name, Leitung und Kennzeichen „Initial“ – neue Einheiten landen im Initialabschnitt. Darunter die Fahrzeuge mit ihren Patienten als SK-Abzeichen.",
                     marker: CGPoint(x: 0.135, y: 0.32)),
            HelpPart(title: "Patienten ohne Einheit",
                     text: "Patienten des Abschnitts, die noch kein Fahrzeug haben. Auf ein Fahrzeug ziehen ordnet sie zu.",
                     marker: CGPoint(x: 0.15, y: 0.75)),
            HelpPart(title: "Ziehen und Ablegen",
                     text: "Einheit gedrückt halten und auf einen anderen Abschnitt ziehen – das Ziel bekommt einen blauen Rahmen. Patient auf Fahrzeug ziehen ordnet zu.",
                     marker: CGPoint(x: 0.6, y: 0.5)),
            HelpPart(title: "Eintreffen erwartet",
                     text: "Platzhalter mit erwarteter Ankunft. Überfällig wird er zum offenen Punkt. Trifft das Fahrzeug ein: „Fahrzeug eintragen“ ersetzt den Platzhalter.",
                     marker: CGPoint(x: 0.575, y: 0.78)),
        ],
        tasks: [
            HelpTask(title: "Alarmstichwort umsetzen", systemImage: "bell.badge", steps: [
                "„+ Einheit“ › Reiter „Platzhalter“.",
                "Stichwort (RD 1–5) antippen: die App legt die passenden Platzhalter an.",
                "Eintreffende Fahrzeuge über „Fahrzeug eintragen“ zuordnen.",
            ]),
            HelpTask(title: "Einheit verschieben", systemImage: "arrow.left.arrow.right", steps: [
                "Einheitenzeile gedrückt halten.",
                "Auf den Zielabschnitt ziehen und loslassen.",
                "Oder: Zeile antippen und im Menü „Nach … verschieben“ wählen.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "Einheitenzeile", text: "Auswahl: verschieben, Patient öffnen, entfernen. Platzhalter: Fahrzeug eintragen."),
            HelpGesture(kind: .drag, target: "Einheit oder Patient", text: "Auf Abschnitt bzw. Fahrzeug ziehen."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘3", text: "Einheiten"),
        ],
        tips: [
            "Führungsstruktur, Funkrufnamen und Kanäle stehen unter Lage › „Führung“.",
            "Neue freie Fahrzeuge lassen sich auf Wunsch dauerhaft in die Stammdaten übernehmen.",
            "„Aus dem Einsatz entfernen“ nimmt eine Einheit heraus; das Protokoll behält den Eintrag.",
        ],
        tutorialSteps: [3, 4]
    )

    private static func unitRows(x: CGFloat, y: CGFloat, count: Int) -> [HelpSceneElement] {
        var elements: [HelpSceneElement] = []
        for index in 0..<count {
            let rowY = y + CGFloat(index) * 0.1
            elements.append(.box(CGRect(x, rowY, 0.38, 0.085), .elevated, radius: 0.012))
            elements.append(.symbol("box.truck.fill", center: CGPoint(x: x + 0.03, y: rowY + 0.0425), size: 0.022, .accent))
            elements.append(.lines(CGRect(x + 0.06, rowY + 0.02, 0.14, 0.045), count: 1))
            elements.append(.box(CGRect(x + 0.28, rowY + 0.02, 0.035, 0.045), .triage(index == 0 ? .sk1 : .sk2), radius: 0.006))
        }
        return elements
    }

    // MARK: Karte

    static let map = HelpPage(
        topic: .map,
        title: "Karte",
        systemImage: WorkspaceSection.map.systemImage,
        tint: .green,
        summary: "Die Lagekarte: Einsatzort, Abschnitte, Gefahrenbereiche, taktische Zeichen und Suchgebiete. Was du hier zeichnest, sehen alle Teilnehmer eines geteilten Einsatzes.",
        scene: HelpScene(elements: workspaceFrame(selected: .map) + [
            .box(CGRect(0.09, 0.16, 0.91, 0.84), .map, radius: 0),
            .stroke([CGPoint(x: 0.09, y: 0.7), CGPoint(x: 0.4, y: 0.55), CGPoint(x: 0.7, y: 0.6), CGPoint(x: 1, y: 0.45)], .road, width: 0.018),
            .stroke([CGPoint(x: 0.55, y: 0.16), CGPoint(x: 0.6, y: 0.6), CGPoint(x: 0.62, y: 1)], .road, width: 0.012),
            .box(CGRect(0.78, 0.7, 0.22, 0.3), .water, radius: 0.05),
            // Abschnittsliste
            .box(CGRect(0.105, 0.19, 0.2, 0.5), .card, radius: 0.02),
            .lines(CGRect(0.12, 0.21, 0.1, 0.04), count: 1),
            .lines(CGRect(0.12, 0.28, 0.16, 0.2), count: 4),
            // Gefahrenbereich, Abschnitt, Zeichen
            .outline(CGRect(0.41, 0.33, 0.17, 0.24), .critical, circle: true),
            .symbol("flag.fill", center: CGPoint(x: 0.495, y: 0.45), size: 0.03, .critical),
            .box(CGRect(0.66, 0.27, 0.1, 0.06), .accent, radius: 0.015),
            .label("PA", center: CGPoint(x: 0.71, y: 0.3), size: 0.018, .card),
            .stroke([CGPoint(x: 0.36, y: 0.82), CGPoint(x: 0.5, y: 0.75), CGPoint(x: 0.64, y: 0.79)], .accent, width: 0.006),
            .symbol("arrowtriangle.right.fill", center: CGPoint(x: 0.645, y: 0.79), size: 0.02, .accent),
            // Werkzeuge rechts
            .box(CGRect(0.92, 0.19, 0.06, 0.4), .card, radius: 0.02),
            .symbol("square.3.layers.3d", center: CGPoint(x: 0.95, y: 0.24), size: 0.022, .accent),
            .symbol("pencil.tip.crop.circle", center: CGPoint(x: 0.95, y: 0.33), size: 0.022, .accent),
            .symbol("crop", center: CGPoint(x: 0.95, y: 0.42), size: 0.022, .accent),
            .symbol("location", center: CGPoint(x: 0.95, y: 0.51), size: 0.022, .accent),
        ]),
        parts: [
            HelpPart(title: "Abschnitte und Markierungen",
                     text: "Liste links (großes iPad): Abschnitte aus dem Bereich Einheiten auf die Karte ziehen; Markierungen antippen springt hin und öffnet sie.",
                     marker: CGPoint(x: 0.12, y: 0.21)),
            HelpPart(title: "Einsatzort",
                     text: "Die rote Fahne. Antippen: hinspringen, an deinen Standort setzen oder mit dem Kreuz in der Kartenmitte neu festlegen.",
                     marker: CGPoint(x: 0.495, y: 0.42)),
            HelpPart(title: "Formen und Zeichen",
                     text: "Kreis, Rechteck, Fläche, Pfeil, Freihand und taktische Zeichen nach DV 102. Antippen bearbeitet (Farbe, Text, Größe), gedrückt halten und ziehen verschiebt.",
                     marker: CGPoint(x: 0.71, y: 0.27)),
            HelpPart(title: "Grundlage und Ebenen",
                     text: "Apple Karten, OpenStreetMap oder OpenTopoMap. Ebenen für Abschnitte, Zeichen, Flächen, Pfeile und Fotos lassen sich einzeln ausblenden.",
                     marker: CGPoint(x: 0.95, y: 0.24)),
            HelpPart(title: "Zeichnen",
                     text: "Menü mit allen Formen. Neue Formen erscheinen in der Kartenmitte; Fläche und Pfeil setzt du Punkt für Punkt.",
                     marker: CGPoint(x: 0.95, y: 0.33)),
            HelpPart(title: "Ausschnitt und Export",
                     text: "Sichtbaren Ausschnitt ins Tagebuch übernehmen, drucken oder als Großausdruck auf mehrere Seiten verteilen. Formen als GPX für Garmin und Hundeteams.",
                     marker: CGPoint(x: 0.95, y: 0.42)),
            HelpPart(title: "Mein Standort",
                     text: "Zeigt deine Position. Geladene Kartenteile bleiben gespeichert – auch im Funkloch sichtbar, solange du dort schon einmal warst.",
                     marker: CGPoint(x: 0.95, y: 0.51)),
        ],
        tasks: [
            HelpTask(title: "Gefahrenbereich einzeichnen", systemImage: "circle.dashed", steps: [
                "„Zeichnen“ › „Kreis“.",
                "Kreis in der Mitte gedrückt halten und an die Stelle ziehen.",
                "Antippen: Radius, Farbe und Bezeichnung einstellen.",
            ]),
            HelpTask(title: "Suchgebiet für ein Hundeteam", systemImage: "dog", steps: [
                "„Zeichnen“ › „Fläche (Polygon)“ und die Ecken antippen.",
                "„Fertig“ – die Fläche heißt automatisch „Suchgebiet 1“.",
                "Export › als GPX-Datei oder per QR-Code an das Team.",
            ]),
            HelpTask(title: "Freihand skizzieren", systemImage: "scribble", steps: [
                "„Zeichnen“ › „Freihand“.",
                "Mit einem Finger oder dem Stift zeichnen; zwei Finger verschieben und zoomen.",
                "„Fertig“ – die Skizze bleibt an ihrem Ort auf der Karte.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "Zeichen oder Form", text: "Bearbeiten: Text, Farbe, Größe, löschen."),
            HelpGesture(kind: .drag, target: "Zeichen oder Form", text: "Kurz halten, dann verschieben."),
            HelpGesture(kind: .twoFingers, target: "Beim Freihandzeichnen", text: "Karte verschieben und zoomen."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘4", text: "Karte"),
        ],
        tips: [
            "Fotos mit Aufnahmeort erscheinen als eigene Markierung; ein Tipp öffnet das Bild.",
            "Der Gefahrgut-Abstand aus Lage › „Gefahrgut“ landet als Kreise direkt auf der Karte.",
            "GPX-Freigaben für Hundeteams werden bei Einsatzende automatisch gelöscht (Einstellung).",
        ],
        tutorialSteps: [8]
    )

    // MARK: Tagebuch

    static let journal = HelpPage(
        topic: .journal,
        title: "Tagebuch",
        systemImage: WorkspaceSection.journal.systemImage,
        tint: .brown,
        summary: "Das Einsatztagebuch hält fest, was wann passiert ist – als Text, Foto oder Sprachnotiz. Daneben das automatische Protokoll und der Verlauf mit Kennzahlen.",
        scene: HelpScene(elements: workspaceFrame(selected: .journal) + [
            // Umschalter
            .box(CGRect(0.115, 0.19, 0.42, 0.065), .elevated, radius: 0.02),
            .box(CGRect(0.12, 0.195, 0.135, 0.055), .card, radius: 0.018),
            .label("Tagebuch", center: CGPoint(x: 0.1875, y: 0.2225), size: 0.014, .accent),
            .label("Protokoll", center: CGPoint(x: 0.325, y: 0.2225), size: 0.014, .line),
            .label("Verlauf", center: CGPoint(x: 0.465, y: 0.2225), size: 0.014, .line),
            .box(CGRect(0.85, 0.19, 0.125, 0.065), .accent, radius: 0.02),
            .label("+ Eintrag", center: CGPoint(x: 0.9125, y: 0.2225), size: 0.016, .card),
        ] + journalEntries + [
            // Dialog
            .box(CGRect(0.58, 0.3, 0.395, 0.66), .card, radius: 0.025),
            .lines(CGRect(0.6, 0.33, 0.15, 0.04), count: 1),
            .box(CGRect(0.6, 0.39, 0.355, 0.2), .elevated, radius: 0.015),
            .lines(CGRect(0.615, 0.41, 0.3, 0.1), count: 3),
            .box(CGRect(0.6, 0.62, 0.105, 0.05), .elevated, radius: 0.03),
            .box(CGRect(0.715, 0.62, 0.12, 0.05), .elevated, radius: 0.03),
            .box(CGRect(0.845, 0.62, 0.11, 0.05), .elevated, radius: 0.03),
            .symbol("clock", center: CGPoint(x: 0.62, y: 0.73), size: 0.02, .accent),
            .symbol("photo.on.rectangle", center: CGPoint(x: 0.68, y: 0.73), size: 0.02, .accent),
            .symbol("camera.fill", center: CGPoint(x: 0.74, y: 0.73), size: 0.02, .accent),
            .symbol("mic.fill", center: CGPoint(x: 0.8, y: 0.73), size: 0.02, .accent),
            .box(CGRect(0.6, 0.85, 0.355, 0.08), .accent, radius: 0.015),
            .label("Eintragen", center: CGPoint(x: 0.7775, y: 0.89), size: 0.017, .card),
        ]),
        parts: [
            HelpPart(title: "Tagebuch, Protokoll, Verlauf",
                     text: "Tagebuch = deine Einträge. Protokoll = jede Aktion in der App mit Uhrzeit, nur lesen. Verlauf = Zeitstrahl mit Kennzahlen, Meilensteinen und der Nachbesprechung.",
                     marker: CGPoint(x: 0.13, y: 0.19)),
            HelpPart(title: "Einträge",
                     text: "Neueste oben, mit laufender Nummer und Uhrzeit. Automatische Einträge (Lagemeldung, Checkliste, Lagebild) sind gekennzeichnet. Antippen bearbeitet.",
                     marker: CGPoint(x: 0.13, y: 0.31)),
            HelpPart(title: "Neuer Eintrag",
                     text: "Öffnet den Dialog. Text tippen oder diktieren (Spracherkennung auf dem Gerät).",
                     marker: CGPoint(x: 0.9, y: 0.19)),
            HelpPart(title: "Textbausteine",
                     text: "Häufige Sätze mit einem Tipp. Neue Bausteine legst du in den Stammdaten an; die meistgenutzten stehen vorn.",
                     marker: CGPoint(x: 0.6, y: 0.62)),
            HelpPart(title: "Zeitpunkt und Medien",
                     text: "„Jetzt“ antippen, um eine frühere Uhrzeit zu wählen. Fotos aus der Mediathek, Kamera oder Sprachnotiz anhängen.",
                     marker: CGPoint(x: 0.62, y: 0.73)),
        ],
        tasks: [
            HelpTask(title: "Etwas nachtragen", systemImage: "clock.arrow.circlepath", steps: [
                "„+ Eintrag“ antippen.",
                "Auf „Jetzt“ tippen und die tatsächliche Uhrzeit wählen.",
                "Text eingeben und „Eintragen“ – der Eintrag steht an der richtigen Stelle.",
            ]),
            HelpTask(title: "Nachbesprechung vorbereiten", systemImage: "person.3.sequence", steps: [
                "Umschalter auf „Verlauf“.",
                "Kennzahlen und Meilensteine prüfen.",
                "„Nachbesprechung“: was lief gut, was verbessern, Maßnahmen – erscheint im Bericht.",
            ]),
        ],
        gestures: [
            HelpGesture(kind: .tap, target: "Eintrag", text: "Bearbeiten oder Bild öffnen."),
            HelpGesture(kind: .longPress, target: "Textbaustein", text: "Baustein löschen."),
        ],
        shortcuts: [
            HelpShortcut(keys: "⌘J", text: "Neuer Tagebucheintrag"),
            HelpShortcut(keys: "⌘5", text: "Tagebuch"),
        ],
        tips: [
            "Gelöschte Einträge behalten ihre Nummer; das Protokoll vermerkt den Vorgang.",
            "Ein Foto kannst du als Vorschaubild des Einsatzes wählen – es erscheint in der Einsatzliste und auf dem Bericht.",
            "Automatische Lagebilder (Karte und Zahlen) kommen im eingestellten Takt von selbst ins Tagebuch.",
        ],
        tutorialSteps: [7]
    )

    private static let journalEntries: [HelpSceneElement] = {
        var elements: [HelpSceneElement] = []
        for index in 0..<5 {
            let y = 0.3 + CGFloat(index) * 0.135
            elements.append(.box(CGRect(0.115, y, 0.445, 0.12), .card, radius: 0.015))
            elements.append(.label("\(5 - index)", center: CGPoint(x: 0.14, y: y + 0.035), size: 0.014, .line))
            elements.append(.lines(CGRect(0.16, y + 0.02, 0.3, 0.08), count: 2))
            if index == 1 {
                elements.append(.box(CGRect(0.48, y + 0.02, 0.06, 0.08), .water, radius: 0.008))
            }
        }
        return elements
    }()
}
