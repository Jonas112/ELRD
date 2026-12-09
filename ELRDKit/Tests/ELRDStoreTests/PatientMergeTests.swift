import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDPersistence
@testable import ELRDStore

/// Schritt 162 (I-144): doppelt erfasste Patienten zusammenführen.
@Suite("Patienten zusammenführen")
@MainActor
struct PatientMergeTests {
    @Test(arguments: RepositoryKindForStore.allCases)
    func mergeKeepsOlderAndCombinesData(kind: RepositoryKindForStore) throws {
        let fixture = try StoreFixture(kind: kind)
        let store = try fixture.newMission()
        let rtw = try store.perform(AddTemporaryUnit(callsign: "RK 71/83-1", type: .rtw))
        let nef = try store.perform(AddTemporaryUnit(callsign: "RK 76/82-1", type: .nef))

        // An der Schadensstelle: Merkmal, SK 2, RTW, eine Verletzung.
        let first = try store.perform(AddPatient(triage: .sk2, tagNumber: "4711"))
        try store.perform(EditPatient(patientID: first.id) {
            $0.identifyingFeatures = "Fahrer Pkw rot"
            $0.gender = .maennlich
        })
        try store.perform(AddInjury(patientID: first.id, injury: Injury(diagnosis: "Fraktur", region: .unterschenkel, side: .rechts)))
        try store.perform(AssignUnit(patientID: first.id, unitID: rtw.id))

        // Später an der Ablage noch einmal erfasst: Name, SK 1, NEF, dieselbe und eine neue Verletzung.
        fixture.clock.advance(600)
        let second = try store.perform(AddPatient(triage: .sk1))
        try store.perform(EditPatient(patientID: second.id) {
            $0.firstName = "Thomas"
            $0.lastName = "Mustermann"
            $0.identifyingFeatures = "blaue Jacke"
            $0.gender = .weiblich
            $0.isChild = false
        })
        try store.perform(AddInjury(patientID: second.id, injury: Injury(diagnosis: "fraktur", region: .unterschenkel, side: .rechts)))
        try store.perform(AddInjury(patientID: second.id, injury: Injury(diagnosis: "Platzwunde", region: .kopf)))
        try store.perform(AssignUnit(patientID: second.id, unitID: nef.id))

        let a = try #require(store.state.patients.first { $0.id == first.id })
        let b = try #require(store.state.patients.first { $0.id == second.id })
        // Reihenfolge der Übergabe egal: der früher angelegte bleibt.
        var merge = try #require(PatientMerge(b, a))
        #expect(merge.kept.id == first.id)
        #expect(Set(merge.conflicts) == [.number, .triage, .gender, .identifyingFeatures])
        #expect(merge.adoptedFromOther.contains(.name))
        #expect(merge.defaultChoice(for: .triage) == .other, "jüngere Sichtung zuerst vorgeschlagen")
        #expect(merge.defaultChoice(for: .gender) == .kept)
        #expect(merge.addedInjuries.map(\.diagnosis) == ["Platzwunde"], "gleiche Verletzung nicht doppelt")
        merge.choices[.identifyingFeatures] = .both
        merge.choices[.gender] = .other

        fixture.clock.advance(60)
        let kept = try store.perform(MergePatients(merge))

        #expect(kept.id == first.id)
        #expect(kept.number == first.number)
        #expect(kept.tagNumber == "4711")
        #expect(kept.fullName == "Mustermann, Thomas")
        #expect(kept.gender == .weiblich)
        #expect(kept.identifyingFeatures == "Fahrer Pkw rot · blaue Jacke")
        #expect(kept.triage == .sk1)
        #expect(kept.injuries.count == 2)
        #expect(kept.unitIDs == [rtw.id, nef.id])
        #expect(kept.effectiveTriageHistory.map(\.triage) == [.sk2, .sk1], "Verläufe zeitlich eingeordnet")

        let removed = try #require(store.state.patients.first { $0.id == second.id })
        #expect(removed.isDeleted)
        #expect(removed.mergedInto == first.id)
        #expect(store.state.patients.active.count == 1)
        #expect(Patient.countsByTriage(store.state.patients)[.sk1] == 1)

        let message = try #require(store.state.visibleLog.last?.message)
        #expect(message == "Patient \(second.number) mit Patient \(first.number) zusammengeführt (doppelt erfasst)")
        #expect(!message.contains("Mustermann"), "keine Namen im Protokoll")

        #expect(store.state.trash.first?.title == "Patient \(second.number) · SK 1 · zusammengeführt in \(first.number)")

        // Neu geladen identisch (auch „zusammengeführt in“ wird gespeichert).
        let inMemory = store.state
        try store.reload()
        #expect(store.state == inMemory)
    }

    @Test func chosenNumberAndTextChoices() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let first = try store.perform(AddPatient(triage: .sk3))
        try store.perform(EditPatient(patientID: first.id) { $0.notes = "Prellung Schulter" })
        let second = try store.perform(AddPatient(triage: .sk3))
        try store.perform(EditPatient(patientID: second.id) { $0.notes = "Schmerzen Knie" })

        let a = try #require(store.state.patients.first { $0.id == first.id })
        let b = try #require(store.state.patients.first { $0.id == second.id })
        var merge = try #require(PatientMerge(a, b))
        #expect(merge.conflicts == [.number, .notes], "gleiche SK ist kein Widerspruch")
        merge.choices[.number] = .other
        merge.choices[.notes] = .both
        let kept = try store.perform(MergePatients(merge))
        #expect(kept.number == second.number)
        #expect(kept.notes == "Prellung Schulter\nSchmerzen Knie")
        #expect(kept.effectiveTriageHistory.count == 2)
        #expect(store.state.visibleLog.last?.message.hasSuffix("Nummer jetzt \(second.number))") == true)
        #expect(Patient.duplicateNumbers(in: store.state.patients).isEmpty, "gelöschter Eintrag zählt nicht als doppelt")
    }

    @Test func releasedOutcomeFreesUnits() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let ktw = try store.perform(AddTemporaryUnit(callsign: "KTW 1", type: .ktw))
        let first = try store.perform(AddPatient(triage: .sk3))
        try store.perform(ReleasePatient(patientID: first.id))
        let second = try store.perform(AddPatient(triage: .sk3))
        try store.perform(AssignUnit(patientID: second.id, unitID: ktw.id))

        let a = try #require(store.state.patients.first { $0.id == first.id })
        let b = try #require(store.state.patients.first { $0.id == second.id })
        let merge = try #require(PatientMerge(a, b))
        #expect(!merge.conflicts.contains(.outcome), "nur einer hat einen Abschluss")
        let kept = try store.perform(MergePatients(merge))
        #expect(kept.status == .released)
        #expect(kept.unitIDs.isEmpty, "entlassen: keine Einheit mehr gebunden")
        #expect(ktw.isFree(in: store.state.patients))
    }

    @Test func restoreFromTrashSeparatesAgain() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let first = try store.perform(AddPatient())
        let second = try store.perform(AddPatient())
        let merge = try #require(PatientMerge(first, second))
        try store.perform(MergePatients(merge))
        let item = try #require(store.state.trash.first)
        try store.perform(RestoreDeleted(item))
        let restored = try #require(store.state.patients.first { $0.id == second.id })
        #expect(!restored.isDeleted)
        #expect(restored.mergedInto == nil)
        #expect(store.state.patients.active.count == 2)
    }

    @Test func invalidMerges() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let first = try store.perform(AddPatient())
        let second = try store.perform(AddPatient())
        #expect(PatientMerge(first, first) == nil)
        let merge = try #require(PatientMerge(first, second))
        try store.perform(DeletePatient(patientID: second.id))
        #expect(throws: CommandError.notFound(.patient)) { try store.perform(MergePatients(merge)) }
    }

    @Test func duplicateReasons() {
        let mission = MissionID()
        let metadata = EntityMetadata(createdAt: Date(), createdBy: nil)
        var a = Patient(missionID: mission, metadata: metadata, number: SerialNumber(prefix: "A", value: 1)!, firstName: "Max", lastName: "Muster")
        var b = Patient(missionID: mission, metadata: metadata, number: SerialNumber(prefix: "B", value: 1)!, firstName: " max", lastName: "MUSTER ")
        a.dispatchPatientNumber = "p-12"
        b.dispatchPatientNumber = "P-12"
        #expect(a.duplicateReasons(with: b) == ["gleiche ILS-Nummer", "gleicher Name"])
        #expect(a.duplicateReasons(with: a).isEmpty)
    }
}
