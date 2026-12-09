import Foundation

/// Zusammenführen doppelt erfasster Patienten (Schritt 162, I-144, E139).
///
/// Der früher angelegte Patient bleibt bestehen: Kennung, Anlagezeit und alles,
/// was auf ihn verweist (Mitteilungen, offene Punkte), gelten weiter. Der andere
/// wird weich gelöscht und als „zusammengeführt“ markiert.
///
/// - Felder, die nur einer der beiden hat, werden ohne Rückfrage übernommen.
/// - Widersprechen sich die Werte, entscheidet die Einsatzleitung je Feld
///   (`choices`); Merkmale und Notiz lassen sich auch beide behalten.
/// - Verletzungen, Einheiten und Sichtungsverlauf werden vereinigt,
///   „Kind“ und „intubiert“ gelten, wenn einer der beiden sie hat.
public struct PatientMerge: Hashable, Sendable {
    /// Ein Feld, das bei Widerspruch gewählt werden muss.
    public enum Field: String, CaseIterable, Hashable, Sendable {
        case number, tagNumber, dispatchNumber, name, age, gender, identifyingFeatures
        case triage, expectedTriage, circulation, traumaRoom, ivena, notes
        case section, destination, outcome

        public var title: String {
            switch self {
            case .number: "Nummer"
            case .tagNumber: "Anhängekarte"
            case .dispatchNumber: "ILS-Patientennummer"
            case .name: "Name"
            case .age: "Geburtsdatum / Alter"
            case .gender: "Geschlecht"
            case .identifyingFeatures: "Erkennungsmerkmale / Fundort"
            case .triage: "Sichtungskategorie"
            case .expectedTriage: "Erwartete Kategorie (Übung)"
            case .circulation: "Kreislauf"
            case .traumaRoom: "Schockraum"
            case .ivena: "IVENA (RMI, Priorität)"
            case .notes: "Notiz"
            case .section: "Abschnitt"
            case .destination: "Zielklinik und Anmeldung"
            case .outcome: "Transport / Entlassung"
            }
        }

        /// Freitext: beide Werte lassen sich verbinden.
        public var allowsBoth: Bool { self == .identifyingFeatures || self == .notes }
    }

    /// Woher der Wert eines Feldes kommt.
    public enum Choice: Hashable, Sendable {
        case kept, other, both
    }

    /// Bleibt bestehen (früher angelegt).
    public let kept: Patient
    /// Wird übernommen und danach weich gelöscht.
    public let other: Patient
    /// Entscheidungen der Einsatzleitung; fehlende Felder nehmen `defaultChoice`.
    public var choices: [Field: Choice]

    /// Ordnet die beiden Patienten: der früher angelegte bleibt.
    /// `nil` bei gleichem Patienten, anderem Einsatz oder gelöschtem Eintrag.
    public init?(_ first: Patient, _ second: Patient) {
        guard first.id != second.id, first.missionID == second.missionID,
              !first.isDeleted, !second.isDeleted else { return nil }
        let firstIsOlder = (first.metadata.createdAt, first.number) <= (second.metadata.createdAt, second.number)
        self.init(kept: firstIsOlder ? first : second, other: firstIsOlder ? second : first, choices: [:])
    }

    /// Mit fester Reihenfolge, z. B. um gespeicherte Entscheidungen auf einen
    /// neueren Stand anzuwenden.
    public init(kept: Patient, other: Patient, choices: [Field: Choice]) {
        self.kept = kept
        self.other = other
        self.choices = choices
    }

    // MARK: Vergleich

    /// Felder, in denen beide einen Wert haben und die Werte sich unterscheiden.
    public var conflicts: [Field] {
        Field.allCases.filter { field in
            guard let a = Self.key(field, kept), let b = Self.key(field, other) else { return false }
            return a != b
        }
    }

    /// Felder, die nur der andere Patient hat und die ohne Rückfrage übernommen werden.
    public var adoptedFromOther: [Field] {
        Field.allCases.filter { Self.key($0, kept) == nil && Self.key($0, other) != nil }
    }

    /// Verletzungen des anderen, die neu hinzukommen.
    public var addedInjuries: [Injury] {
        other.injuries.filter { injury in !kept.injuries.contains { Self.sameInjury($0, injury) } }
    }

    /// Einheiten des anderen, die neu hinzukommen (nur ohne Entlassung).
    public var addedUnitIDs: [UnitID] {
        other.unitIDs.filter { !kept.unitIDs.contains($0) }
    }

    public func choice(for field: Field) -> Choice {
        if let chosen = choices[field], chosen != .both || field.allowsBoth { return chosen }
        return defaultChoice(for: field)
    }

    /// Ohne Entscheidung: der vorhandene Wert; bei Widerspruch der bleibende
    /// Patient – außer der Sichtung, dort gilt die jüngere Einschätzung.
    public func defaultChoice(for field: Field) -> Choice {
        let keptValue = Self.key(field, kept)
        let otherValue = Self.key(field, other)
        if keptValue == nil, otherValue != nil { return .other }
        if field == .triage, keptValue != nil, otherValue != nil, keptValue != otherValue,
           let otherDate = other.lastTriagedAt, otherDate > (kept.lastTriagedAt ?? .distantPast) {
            return .other
        }
        return .kept
    }

    // MARK: Ergebnis

    /// Der bleibende Patient mit allen übernommenen Angaben. `date` ist der
    /// Zeitpunkt des Zusammenführens (für einen nötigen Eintrag im Sichtungsverlauf).
    public func merged(at date: Date) -> Patient {
        var result = kept
        func source(_ field: Field) -> Patient { choice(for: field) == .other ? other : kept }

        result.number = source(.number).number
        result.tagNumber = source(.tagNumber).tagNumber
        result.dispatchPatientNumber = source(.dispatchNumber).dispatchPatientNumber
        let name = source(.name)
        result.firstName = name.firstName
        result.lastName = name.lastName
        let age = source(.age)
        result.birthDate = age.birthDate
        result.estimatedAge = age.estimatedAge
        result.gender = source(.gender).gender
        result.identifyingFeatures = text(.identifyingFeatures, kept.identifyingFeatures, other.identifyingFeatures, separator: " · ")
        result.notes = text(.notes, kept.notes, other.notes, separator: "\n") ?? ""
        result.isChild = kept.isChild || other.isChild
        result.isIntubated = kept.isIntubated || other.isIntubated
        result.expectedTriage = source(.expectedTriage).expectedTriage
        result.circulation = source(.circulation).circulation
        result.traumaRoom = source(.traumaRoom).traumaRoom
        let ivena = source(.ivena)
        result.rmiCode = ivena.rmiCode
        result.treatmentPriority = ivena.treatmentPriority
        result.abcd = ivena.abcd
        result.sectionID = source(.section).sectionID
        let destination = source(.destination)
        result.destination = destination.destination
        result.registrationState = destination.registrationState

        for injury in addedInjuries { result.addInjury(injury) }

        // Sichtungsverlauf beider Einträge zeitlich geordnet; weicht die gewählte
        // Kategorie vom letzten Eintrag ab, kommt die Wahl als neuer Eintrag dazu.
        let chosenTriage = source(.triage).triage
        var history = (kept.effectiveTriageHistory + other.effectiveTriageHistory).sorted { $0.at < $1.at }
        if history.last?.triage != chosenTriage { history.append(TriageChange(at: date, triage: chosenTriage)) }
        result.triageHistory = history
        result.triage = chosenTriage

        // Einheiten vereinigen; bei Entlassung sind keine Einheiten mehr zugeordnet.
        let outcome = source(.outcome).outcome
        result.replaceOutcomeForMerge(nil)
        for unitID in other.unitIDs { result.assign(unit: unitID) }
        if case .released = outcome {
            for unitID in result.unitIDs { result.unassign(unit: unitID) }
        }
        result.replaceOutcomeForMerge(outcome)
        return result
    }

    private func text(_ field: Field, _ keptText: String?, _ otherText: String?, separator: String) -> String? {
        let a = Self.trimmed(keptText)
        let b = Self.trimmed(otherText)
        switch choice(for: field) {
        case .kept: return a
        case .other: return b
        case .both:
            let parts = [a, b].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: separator)
        }
    }

    // MARK: Werte

    private static func trimmed(_ text: String?) -> String? {
        let value = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    private static func sameInjury(_ a: Injury, _ b: Injury) -> Bool {
        a.id == b.id || (a.diagnosis.caseInsensitiveCompare(b.diagnosis) == .orderedSame && a.region == b.region && a.side == b.side)
    }

    /// Vergleichswert eines Feldes; `nil` = nicht angegeben.
    static func key(_ field: Field, _ patient: Patient) -> String? {
        switch field {
        case .number:
            return patient.number.description
        case .tagNumber:
            return trimmed(patient.tagNumber)
        case .dispatchNumber:
            return trimmed(patient.dispatchPatientNumber)?.uppercased()
        case .name:
            return trimmed(patient.fullName)?.lowercased()
        case .age:
            if let birthDate = patient.birthDate { return "d\(Int(birthDate.timeIntervalSinceReferenceDate / 86_400))" }
            return patient.estimatedAge.map { "a\($0)" }
        case .gender:
            return patient.gender == .unklar ? nil : String(patient.gender.rawValue)
        case .identifyingFeatures:
            return trimmed(patient.identifyingFeatures)
        case .triage:
            return patient.triage.isTriaged ? String(patient.triage.rawValue) : nil
        case .expectedTriage:
            return patient.expectedTriage.map { String($0.rawValue) }
        case .circulation:
            return patient.circulation == .unbekannt ? nil : String(patient.circulation.rawValue)
        case .traumaRoom:
            return patient.traumaRoom == .none ? nil : String(patient.traumaRoom.rawValue)
        case .ivena:
            guard patient.rmiCode != nil || patient.treatmentPriority != .keineDringlichkeit || patient.abcd != nil else { return nil }
            return "\(patient.rmiCode.map(String.init) ?? "-")|\(patient.treatmentPriority.rawValue)|\(String(describing: patient.abcd))"
        case .notes:
            return trimmed(patient.notes)
        case .section:
            return patient.sectionID?.rawValue.uuidString
        case .destination:
            guard let destination = patient.destination else { return nil }
            return "\(destination.masterHospitalID?.rawValue.uuidString ?? "")|\(destination.name)|\(patient.registrationState.rawValue)"
        case .outcome:
            return patient.outcome.map { String(describing: $0) }
        }
    }

    /// Wert eines Feldes zum Anzeigen (ohne Abschnittsnamen; die kennt die Oberfläche).
    public static func displayValue(_ field: Field, of patient: Patient, now: Date) -> String {
        guard key(field, patient) != nil else { return "–" }
        switch field {
        case .number: return patient.number.description
        case .tagNumber: return patient.tagNumber ?? "–"
        case .dispatchNumber: return patient.dispatchPatientNumber ?? "–"
        case .name: return patient.fullName
        case .age:
            let age = patient.age(at: now).map { "\($0) J" } ?? "–"
            guard let birthDate = patient.birthDate else { return "ca. \(age)" }
            return "\(birthDate.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year())) (\(age))"
        case .gender: return patient.gender.displayName
        case .identifyingFeatures: return patient.identifyingFeatures ?? "–"
        case .triage: return patient.triage.displayName
        case .expectedTriage: return patient.expectedTriage?.displayName ?? "–"
        case .circulation: return patient.circulation.displayName
        case .traumaRoom: return patient.traumaRoom.displayName
        case .ivena:
            var parts: [String] = []
            if let rmi = patient.rmiCode { parts.append("RMI \(rmi)") }
            if patient.treatmentPriority != .keineDringlichkeit { parts.append("Priorität \(patient.treatmentPriority.shortName)") }
            if patient.abcd != nil { parts.append("ABCD") }
            return parts.joined(separator: " · ")
        case .notes: return patient.notes
        case .section: return "Abschnitt"
        case .destination:
            guard let destination = patient.destination else { return "–" }
            return "\(destination.name) · \(patient.registrationState.displayName)"
        case .outcome:
            switch patient.outcome {
            case .transported(let startedAt): return "Transport seit \(startedAt.formatted(date: .omitted, time: .shortened))"
            case .released(let at, _): return "Entlassen \(at.formatted(date: .omitted, time: .shortened))"
            case nil: return "–"
            }
        }
    }
}

// MARK: - Vorschläge

public extension Patient {
    /// Gründe, warum zwei Patienten derselbe Mensch sein könnten (Schritt 162):
    /// gleiche Nummer, Anhängekarte, ILS-Nummer oder gleicher Name. Leer = kein Hinweis.
    func duplicateReasons(with other: Patient) -> [String] {
        guard other.id != id, !other.isDeleted, !isDeleted else { return [] }
        var reasons: [String] = []
        if number == other.number { reasons.append("gleiche Nummer") }
        if let tag = PatientMerge.key(.tagNumber, self), tag == PatientMerge.key(.tagNumber, other) {
            reasons.append("gleiche Anhängekarte")
        }
        if let ils = PatientMerge.key(.dispatchNumber, self), ils == PatientMerge.key(.dispatchNumber, other) {
            reasons.append("gleiche ILS-Nummer")
        }
        if let name = PatientMerge.key(.name, self), name == PatientMerge.key(.name, other) {
            reasons.append("gleicher Name")
        }
        return reasons
    }
}
