import Foundation

/// Lehrfall (Schritt 161, I-130, E144): ein im Einsatz markierter Patient, nach
/// Einsatzende anonymisiert in der Fallsammlung. Nur strukturierte Angaben –
/// keine Namen, Daten, Nummern, Orte, Fotos oder Freitexte.
public struct TeachingCase: Codable, Hashable, Sendable, Identifiable {
    /// Eine Verletzung ohne Freitext: Diagnose nur aus dem Katalog, sonst nur die Körperregion.
    public struct CaseInjury: Codable, Hashable, Sendable {
        /// Diagnose aus dem Stammdaten-Katalog; `nil` bei eigener (freier) Diagnose.
        public var diagnosis: String?
        public var region: BodyRegion?
        public var side: BodySide?

        public init(diagnosis: String?, region: BodyRegion?, side: BodySide?) {
            self.diagnosis = diagnosis
            self.region = region
            self.side = side
        }

        /// „Unterschenkelfraktur (Unterschenkel rechts)“ bzw. „Verletzung Unterschenkel rechts“.
        public var text: String {
            let place = [region?.displayName, side?.displayName].compactMap { $0 }.joined(separator: " ")
            switch (diagnosis, place.isEmpty) {
            case (let diagnosis?, true): return diagnosis
            case (let diagnosis?, false): return "\(diagnosis) (\(place))"
            case (nil, false): return "Verletzung \(place)"
            case (nil, true): return "Verletzung"
            }
        }
    }

    public let id: UUID
    /// Herkunft nur zum Vermeiden von Doppelten (zufällige Kennung, keine Patientendaten).
    public let sourceID: UUID
    /// Monat der Übernahme (ohne Tag, damit der Einsatz nicht wiederzuerkennen ist).
    public var month: String
    public var missionType: MissionType?
    /// Sichtungskategorien in zeitlicher Reihenfolge (ohne Uhrzeiten).
    public var triageSequence: [Sichtungskategorie]
    public var injuries: [CaseInjury]
    public var abcd: ABCDStatus?
    /// Untere Grenze der Altersgruppe in 10er-Schritten (z. B. 40 = 40–49); `nil` unbekannt.
    public var ageGroup: Int?
    public var isChild: Bool
    public var gender: Gender

    public init(
        id: UUID = UUID(),
        sourceID: UUID,
        month: String,
        missionType: MissionType?,
        triageSequence: [Sichtungskategorie],
        injuries: [CaseInjury],
        abcd: ABCDStatus?,
        ageGroup: Int?,
        isChild: Bool,
        gender: Gender
    ) {
        self.id = id
        self.sourceID = sourceID
        self.month = month
        self.missionType = missionType
        self.triageSequence = triageSequence
        self.injuries = injuries
        self.abcd = abcd
        self.ageGroup = ageGroup
        self.isChild = isChild
        self.gender = gender
    }

    /// Letzte Sichtungskategorie (Soll-Kategorie für Übungen).
    public var finalTriage: Sichtungskategorie { triageSequence.last ?? .ungesichtet }

    /// „40–49 Jahre“, „Kind“ oder „Alter unbekannt“.
    public var ageText: String {
        if let ageGroup { return isChild && ageGroup < 10 ? "Kind unter 10" : "\(ageGroup)–\(ageGroup + 9) Jahre" }
        return isChild ? "Kind" : "Alter unbekannt"
    }

    /// Kurzbeschreibung für Listen: „SK 2 → SK 1 · 40–49 Jahre · männlich“.
    public var title: String {
        let sequence = triageSequence.map(\.shortName).joined(separator: " → ")
        let gender = self.gender == .unklar ? nil : self.gender.displayName
        return [sequence.isEmpty ? nil : sequence, ageText, gender].compactMap { $0 }.joined(separator: " · ")
    }

    /// Befunde für einen Übungspatienten (ohne Lösung, Sichtung bleibt Aufgabe).
    public var findings: String {
        var parts: [String] = []
        if let type = missionType { parts.append("Lage: \(type.displayName).") }
        parts.append(gender == .unklar ? "\(ageText)." : "\(ageText), \(gender.displayName).")
        if !injuries.isEmpty { parts.append("Verletzungen: " + injuries.map(\.text).joined(separator: ", ") + ".") }
        if let abcd, !abcd.isEmpty { parts.append("ABCD: \(abcd.summary).") }
        return parts.joined(separator: " ")
    }

    /// Lehrfall aus einem markierten Patienten – nur strukturierte Angaben.
    public static func make(from patient: Patient, missionType: MissionType?, missionStart: Date, now: Date, calendar: Calendar = .current) -> TeachingCase {
        let history = (patient.triageHistory ?? []).sorted { $0.at < $1.at }.map(\.triage)
        var sequence: [Sichtungskategorie] = []
        for triage in history where sequence.last != triage { sequence.append(triage) }
        if sequence.last != patient.triage { sequence.append(patient.triage) }
        let age = patient.age(at: missionStart, calendar: calendar) ?? patient.estimatedAge
        let components = calendar.dateComponents([.year, .month], from: now)
        return TeachingCase(
            sourceID: patient.id.rawValue,
            month: String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0),
            missionType: missionType,
            triageSequence: sequence,
            injuries: patient.injuries.map { injury in
                CaseInjury(diagnosis: injury.masterInjuryID == nil ? nil : injury.diagnosis, region: injury.region, side: injury.side)
            },
            abcd: patient.abcd.flatMap { $0.isEmpty ? nil : $0 },
            ageGroup: age.map { max(0, $0) / 10 * 10 },
            isChild: patient.isChild,
            gender: patient.gender
        )
    }
}

public extension ExerciseScenario {
    /// Kennung der Übungslage aus der Fallsammlung.
    static let teachingCasesID = "fallsammlung"

    /// Übungslage aus Lehrfällen (Schritt 161): je Fall ein ungesichteter Patient mit
    /// den Befunden, Soll-Kategorie = letzte Kategorie im Einsatz.
    static func fromTeachingCases(_ cases: [TeachingCase]) -> ExerciseScenario {
        ExerciseScenario(
            id: teachingCasesID,
            name: "Fallsammlung",
            summary: cases.count == 1 ? "1 Lehrfall aus früheren Einsätzen" : "\(cases.count) Lehrfälle aus früheren Einsätzen",
            type: .sonstiges,
            alarmstichwort: nil,
            reason: "Übung: Lehrfälle aus der Fallsammlung",
            location: "Übungsgelände",
            patients: cases.map { item in
                ScenarioPatient(
                    item.findings,
                    item.finalTriage,
                    age: item.ageGroup.map { $0 + 5 },
                    child: item.isChild
                )
            }
        )
    }
}
