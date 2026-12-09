import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDStore

@Suite("Teilnehmer und Rechte (Schritt 89)")
@MainActor
struct ParticipantTests {
    let fixture: StoreFixture
    let helperID = UserID()

    init() throws {
        fixture = try StoreFixture()
    }

    /// Zweite Person auf einem anderen Gerät (gleiche Datenbank, wie nach dem Abgleich).
    private func helperStore(_ missionID: MissionID) throws -> MissionStore {
        let clock = fixture.clock
        return try MissionStore(
            missionID: missionID,
            repository: fixture.repository,
            session: SessionIdentity(userID: helperID, displayName: "Max Helfer", device: fixture.deviceB),
            clock: try DeviceClock(deviceID: fixture.deviceB.deviceID, repository: fixture.repository),
            now: { clock.now }
        )
    }

    @Test func helperJoinsChoosesSectionAndAddsThere() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        try helper.perform(JoinAsParticipant())
        #expect(helper.state.mission.participants?.count == 1, "zweimal beitreten bleibt ein Eintrag")

        let section = try #require(helper.state.activeSections.last)
        try helper.perform(ChooseOwnSection(section.id))
        let patient = try helper.perform(AddPatient(triage: .sk2))
        #expect(patient.sectionID == section.id, "neuer Patient im eigenen Abschnitt")
        let unit = try helper.perform(AddTemporaryUnit(callsign: "RK 7", type: .rtw))
        #expect(unit.sectionID == section.id)
    }

    @Test func ownSectionPermissionLimitsEditing() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        let sections = helper.state.activeSections
        let mine = try #require(sections.last)
        let other = try #require(sections.first)
        try helper.perform(ChooseOwnSection(mine.id))

        try lead.reload()
        let foreign = try lead.perform(AddPatient(triage: .sk3, sectionID: other.id))
        #expect(throws: CommandError.self, "nur die Einsatzleitung vergibt Rechte") {
            try helper.perform(SetParticipantPermission(participantID: helperID.rawValue, permission: .full))
        }
        try lead.perform(SetParticipantPermission(participantID: helperID.rawValue, permission: .ownSection))

        try helper.reload()
        #expect(throws: CommandError.self) { try helper.perform(SetTriage(patientID: foreign.id, triage: .sk1)) }
        let own = try helper.perform(AddPatient(triage: .sk3))
        try helper.perform(SetTriage(patientID: own.id, triage: .sk2))
        try helper.perform(AddJournalText("Abschnitt eingerichtet"))
        #expect(throws: CommandError.self, "Einsatzdaten nicht") {
            try helper.perform(EditMission { $0.reason = "geändert" })
        }
    }

    @Test func readOnlyAllowsNothingButOwnEntry() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        try lead.reload()
        try lead.perform(SetParticipantPermission(participantID: helperID.rawValue, permission: .readOnly))
        try helper.reload()
        #expect(throws: CommandError.self) { try helper.perform(AddPatient(triage: .sk1)) }
        #expect(throws: CommandError.self) { try helper.perform(AddJournalText("Test")) }
        let section = try #require(helper.state.activeSections.first)
        try helper.perform(ChooseOwnSection(section.id))
        #expect(helper.state.mission.participant(helperID)?.permission == .readOnly, "eigene Rechte unverändert")
    }

    @Test func localMissionsStayUnrestricted() throws {
        let store = try fixture.newMission()
        #expect(store.state.mission.permission(of: UserID()) == .full)
        try store.perform(AddPatient(triage: .sk1))
    }

    @Test func participantDecodesUnknownPermissionAsReadOnly() throws {
        let json = #"{"id":"\#(UUID().uuidString)","displayName":"X","permission":"neu","joinedAt":0}"#
        let decoded = try JSONDecoder().decode(MissionParticipant.self, from: Data(json.utf8))
        #expect(decoded.permission == .readOnly)
    }

    // MARK: Schritt 160 – Übergabe mit Annahme

    @Test func moveToStaffedSectionWaitsForAcceptance() throws {
        let lead = try fixture.newMission() // Bereitstellungsraum, Patientenablage
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        let sections = helper.state.activeSections
        let ablage = try #require(sections.last)
        let start = try #require(sections.first)
        try helper.perform(ChooseOwnSection(ablage.id))

        try lead.reload()
        let patient = try lead.perform(AddPatient(triage: .sk2, sectionID: start.id))
        try lead.perform(MovePatient(patientID: patient.id, to: ablage.id))
        var moved = try #require(lead.state.patients.first { $0.id == patient.id })
        #expect(moved.sectionID == start.id, "bleibt bis zur Annahme im abgebenden Abschnitt")
        #expect(moved.handover?.toSectionID == ablage.id)
        #expect(lead.state.visibleLog.last?.message == "Patient \(patient.number): Übergabe an „\(ablage.name)“ – wartet auf Annahme")

        try helper.reload()
        fixture.clock.advance(120)
        try helper.perform(AcceptPatientHandover(patientID: patient.id))
        moved = try #require(helper.state.patients.first { $0.id == patient.id })
        #expect(moved.sectionID == ablage.id)
        #expect(moved.handover == nil)
        #expect(helper.state.visibleLog.last?.message == "Patient \(patient.number): Übergabe an „\(ablage.name)“ angenommen (nach 2 min)")
    }

    @Test func ownSectionAndUnstaffedSectionsMoveDirectly() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        let sections = helper.state.activeSections
        let mine = try #require(sections.last)
        let other = try #require(sections.first)
        try helper.perform(ChooseOwnSection(mine.id))

        // In den eigenen Abschnitt holt der Teilnehmer ohne Annahme.
        let patient = try helper.perform(AddPatient(triage: .sk3, sectionID: other.id))
        try helper.perform(MovePatient(patientID: patient.id, to: mine.id))
        #expect(helper.state.patients.first { $0.id == patient.id }?.sectionID == mine.id)

        // Abschnitt ohne Teilnehmer: wie bisher direkt.
        try lead.reload()
        try lead.perform(MovePatient(patientID: patient.id, to: other.id))
        let moved = try #require(lead.state.patients.first { $0.id == patient.id })
        #expect(moved.sectionID == other.id)
        #expect(moved.handover == nil)
    }

    @Test func handoverCanBeCancelledAndOnlyReceiversAccept() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        let sections = helper.state.activeSections
        let ablage = try #require(sections.last)
        let start = try #require(sections.first)
        try helper.perform(ChooseOwnSection(ablage.id))
        try lead.reload()
        let patient = try lead.perform(AddPatient(triage: .sk1, sectionID: start.id))
        try lead.perform(MovePatient(patientID: patient.id, to: ablage.id))
        // Rückgängig: zurück in den bisherigen Abschnitt nimmt die Übergabe zurück.
        try lead.perform(MovePatient(patientID: patient.id, to: start.id))
        #expect(lead.state.patients.first { $0.id == patient.id }?.handover == nil)

        try lead.perform(MovePatient(patientID: patient.id, to: ablage.id))
        // Die Einsatzleitung darf stellvertretend annehmen.
        try lead.perform(AcceptPatientHandover(patientID: patient.id))
        #expect(lead.state.patients.first { $0.id == patient.id }?.sectionID == ablage.id)
        #expect(throws: CommandError.self, "keine Übergabe mehr offen") {
            try lead.perform(AcceptPatientHandover(patientID: patient.id))
        }
    }

    @Test func deletingTargetSectionDropsHandover() throws {
        let lead = try fixture.newMission()
        let helper = try helperStore(lead.missionID)
        try helper.perform(JoinAsParticipant())
        let ablage = try #require(helper.state.activeSections.last)
        try helper.perform(ChooseOwnSection(ablage.id))
        try lead.reload()
        let patient = try lead.perform(AddPatient(triage: .sk2))
        try lead.perform(MovePatient(patientID: patient.id, to: ablage.id))
        try lead.perform(DeleteSection(sectionID: ablage.id))
        #expect(lead.state.patients.first { $0.id == patient.id }?.handover == nil)
    }
}

