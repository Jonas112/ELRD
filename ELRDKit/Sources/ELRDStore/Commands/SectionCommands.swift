import Foundation
import ELRDDomain

// MARK: - Abschnitte

/// Liest einen aktiven Abschnitt oder meldet „nicht gefunden“.
@MainActor
private func activeSection(_ id: SectionID, in draft: MissionDraft) throws -> MissionSection {
    guard let section = draft.get(MissionSection.self, id: id), !section.metadata.isDeleted else {
        throw CommandError.notFound(.section)
    }
    return section
}

/// Legt einen Abschnitt an (frei oder aus einer Stammdaten-Vorlage).
///
/// Ohne Angabe wird der neue Abschnitt Initialabschnitt, wenn es im Einsatz
/// noch keinen gibt – sonst landen neue Einheiten nirgends (E68).
public struct AddSection: MissionCommand {
    public let name: String
    public let masterSectionID: MasterSectionID?
    /// `true`: wird Initialabschnitt (ersetzt einen vorhandenen), `false`: nie, `nil`: automatisch.
    public let makeInitial: Bool?

    public init(name: String, masterSectionID: MasterSectionID? = nil, makeInitial: Bool? = nil) {
        self.name = name
        self.masterSectionID = masterSectionID
        self.makeInitial = makeInitial
    }

    public func execute(_ draft: inout MissionDraft) throws -> MissionSection {
        let existing = draft.all(MissionSection.self)
        let becomesInitial = makeInitial ?? (MissionSection.initialSection(in: existing) == nil)
        let section = MissionSection(
            missionID: draft.missionID,
            metadata: draft.context.newMetadata(),
            name: name,
            sortIndex: MissionSection.nextSortIndex(existing: existing),
            isInitial: false,
            masterSectionID: masterSectionID
        )
        try draft.insert(section)
        draft.log(.section, "Abschnitt „\(section.name)“ angelegt", subject: .section(section.id))
        if becomesInitial { try SetInitialSection(sectionID: section.id).execute(&draft) }
        return draft.get(MissionSection.self, id: section.id) ?? section
    }
}

/// Benennt einen Abschnitt um.
public struct RenameSection: MissionCommand {
    public let sectionID: SectionID
    public let name: String

    public init(sectionID: SectionID, name: String) {
        self.sectionID = sectionID
        self.name = name
    }

    public func execute(_ draft: inout MissionDraft) throws {
        let section = try activeSection(sectionID, in: draft)
        let newName = MissionSection.normalizedName(name)
        guard newName != section.name else { return }
        try draft.update(MissionSection.self, id: sectionID) { $0.name = newName }
        draft.log(.section, "Abschnitt „\(section.name)“ umbenannt in „\(newName)“", subject: .section(sectionID))
    }
}

/// Legt den Initialabschnitt fest (`nil`: keiner). Höchstens einer je Einsatz.
public struct SetInitialSection: MissionCommand {
    public let sectionID: SectionID?

    public init(sectionID: SectionID?) {
        self.sectionID = sectionID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        if let requested = sectionID { _ = try activeSection(requested, in: draft) }
        let changed = MissionSection.applyingInitialRule(makeInitial: sectionID, in: draft.all(MissionSection.self))
        guard !changed.isEmpty else { return }
        for section in changed {
            let flag = section.isInitial
            try draft.update(MissionSection.self, id: section.id) { $0.isInitial = flag }
        }
        if let requested = sectionID, let initial = draft.get(MissionSection.self, id: requested) {
            draft.log(.section, "Initialabschnitt: „\(initial.name)“", subject: .section(requested))
        } else {
            draft.log(.section, "Kein Initialabschnitt mehr")
        }
    }
}

/// Löscht einen Abschnitt (weich). Seine Einheiten und Patienten stehen danach
/// „ohne Abschnitt“ – es geht nichts verloren (wie ELRDRG, E68).
public struct DeleteSection: MissionCommand {
    public let sectionID: SectionID

    public init(sectionID: SectionID) {
        self.sectionID = sectionID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        let section = try activeSection(sectionID, in: draft)
        let units = draft.active(MissionUnit.self).filter { $0.sectionID == sectionID }
        for unit in units {
            try draft.update(MissionUnit.self, id: unit.id) { $0.sectionID = nil }
        }
        let patients = draft.active(Patient.self).filter { $0.sectionID == sectionID }
        for patient in patients {
            try draft.update(Patient.self, id: patient.id) { $0.sectionID = nil }
        }
        // Schritt 160: Übergaben an diesen Abschnitt entfallen.
        for patient in draft.active(Patient.self) where patient.handover?.toSectionID == sectionID {
            try draft.update(Patient.self, id: patient.id) { $0.handover = nil }
        }
        if section.isInitial {
            try draft.update(MissionSection.self, id: sectionID) { $0.isInitial = false }
        }
        try draft.delete(MissionSection.self, id: sectionID)
        let moved = units.count == 1 ? "1 Einheit" : "\(units.count) Einheiten"
        draft.log(.section, "Abschnitt „\(section.name)“ gelöscht, \(moved) ohne Abschnitt", subject: .section(sectionID))
    }
}

/// Verschiebt eine Einheit in einen Abschnitt (`nil`: ohne Abschnitt).
public struct MoveUnit: MissionCommand {
    public let unitID: UnitID
    public let sectionID: SectionID?

    public init(unitID: UnitID, to sectionID: SectionID?) {
        self.unitID = unitID
        self.sectionID = sectionID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        guard let unit = draft.get(MissionUnit.self, id: unitID), !unit.metadata.isDeleted else {
            throw CommandError.notFound(.unit)
        }
        let target = try sectionID.map { try activeSection($0, in: draft) }
        guard unit.sectionID != sectionID else { return }
        let destination = sectionID
        try draft.update(MissionUnit.self, id: unitID) { $0.sectionID = destination }
        let targetText = target.map { "„\($0.name)“" } ?? "ohne Abschnitt"
        draft.log(.unit, "\(unit.displayName) → \(targetText)", subject: .unit(unitID))
    }
}

/// Legt einen Patienten ohne Einheit in einen Abschnitt (`nil`: keiner), z. B. in
/// die Patientenablage. Hat er schon eine Einheit, gilt deren Abschnitt – dann
/// wird abgelehnt (wie ELRDRG: „Fügen Sie das Fahrzeug dem Abschnitt hinzu“).
public struct MovePatient: MissionCommand {
    public let patientID: PatientID
    public let sectionID: SectionID?

    public init(patientID: PatientID, to sectionID: SectionID?) {
        self.patientID = patientID
        self.sectionID = sectionID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        guard let patient = draft.get(Patient.self, id: patientID), !patient.metadata.isDeleted else {
            throw CommandError.notFound(.patient)
        }
        let target = try sectionID.map { try activeSection($0, in: draft) }
        let assigned = patient.unitIDs.compactMap { draft.get(MissionUnit.self, id: $0) }.filter { !$0.metadata.isDeleted }
        if let first = assigned.first {
            throw CommandError.invalid("Patient \(patient.number) ist \(first.displayName) zugeordnet. Die Einheit in den Abschnitt verschieben.")
        }
        // Zurück in den eigenen Abschnitt: laufende Übergabe zurücknehmen (z. B. „Rückgängig“).
        guard patient.sectionID != sectionID else {
            if patient.handover != nil { try CancelPatientHandover(patientID: patientID).execute(&draft) }
            return
        }
        // Schritt 160 (E143): Hat der Zielabschnitt im geteilten Einsatz einen eigenen
        // Teilnehmer, muss er annehmen – bis dahin bleibt der Patient hier „unterwegs“.
        if let target, draft.mission.requiresHandoverAcceptance(to: target.id, by: draft.context.session.userID) {
            if patient.handover?.toSectionID == target.id { return }
            let handover = PatientHandover(
                from: patient.sectionID,
                to: target.id,
                startedAt: draft.context.now,
                startedBy: draft.context.session.userID
            )
            try draft.update(Patient.self, id: patientID) { $0.handover = handover }
            draft.log(.patient, "Patient \(patient.number): Übergabe an „\(target.name)“ – wartet auf Annahme", subject: .patient(patientID))
            return
        }
        let destination = sectionID
        try draft.update(Patient.self, id: patientID) {
            $0.sectionID = destination
            $0.handover = nil
        }
        let targetText = target.map { "„\($0.name)“" } ?? "ohne Abschnitt"
        draft.log(.patient, "Patient \(patient.number) → \(targetText)", subject: .patient(patientID))
    }
}

/// Nimmt eine Übergabe an (Schritt 160): Der Patient wechselt in den annehmenden
/// Abschnitt. Annehmen dürfen dessen Teilnehmer und die Einsatzleitung.
public struct AcceptPatientHandover: MissionCommand {
    public let patientID: PatientID

    public init(patientID: PatientID) {
        self.patientID = patientID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        guard let patient = draft.get(Patient.self, id: patientID), !patient.metadata.isDeleted else {
            throw CommandError.notFound(.patient)
        }
        guard let handover = patient.handover else {
            throw CommandError.invalid("Für Patient \(patient.number) läuft keine Übergabe mehr.")
        }
        let target = try activeSection(handover.toSectionID, in: draft)
        guard draft.mission.canAcceptHandover(to: target.id, by: draft.context.session.userID) else {
            throw CommandError.invalid("Annehmen kann nur „\(target.name)“ oder die Einsatzleitung.")
        }
        let minutes = handover.minutesWaiting(now: draft.context.now)
        try draft.update(Patient.self, id: patientID) {
            $0.sectionID = target.id
            $0.handover = nil
        }
        draft.log(.patient, "Patient \(patient.number): Übergabe an „\(target.name)“ angenommen (nach \(minutes) min)", subject: .patient(patientID))
    }
}

/// Nimmt eine laufende Übergabe zurück (Schritt 160): Der Patient bleibt im abgebenden Abschnitt.
public struct CancelPatientHandover: MissionCommand {
    public let patientID: PatientID

    public init(patientID: PatientID) {
        self.patientID = patientID
    }

    public func execute(_ draft: inout MissionDraft) throws {
        guard let patient = draft.get(Patient.self, id: patientID), !patient.metadata.isDeleted else {
            throw CommandError.notFound(.patient)
        }
        guard let handover = patient.handover else { return }
        try draft.update(Patient.self, id: patientID) { $0.handover = nil }
        let name = draft.get(MissionSection.self, id: handover.toSectionID)?.name ?? "Abschnitt"
        draft.log(.patient, "Patient \(patient.number): Übergabe an „\(name)“ zurückgenommen", subject: .patient(patientID))
    }
}

/// Setzt die Position eines Abschnitts auf der Lagekarte (`nil`: von der Karte nehmen).
public struct SetSectionCoordinate: MissionCommand {
    public let sectionID: SectionID
    public let coordinate: GeoCoordinate?

    public init(sectionID: SectionID, coordinate: GeoCoordinate?) {
        self.sectionID = sectionID
        self.coordinate = coordinate
    }

    public func execute(_ draft: inout MissionDraft) throws {
        let section = try activeSection(sectionID, in: draft)
        guard section.coordinate != coordinate else { return }
        let target = coordinate
        try draft.update(MissionSection.self, id: sectionID) { $0.coordinate = target }
        let text = target == nil ? "von der Karte genommen"
            : section.coordinate == nil ? "auf der Karte gesetzt" : "auf der Karte verschoben"
        draft.log(.section, "Abschnitt „\(section.name)“ \(text)", subject: .section(sectionID))
    }
}
