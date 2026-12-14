import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDStore

@Suite("Was ist neu? (Schritt 167)")
@MainActor
struct MissionChangesTests {
    let fixture: StoreFixture

    init() throws {
        fixture = try StoreFixture()
    }

    @Test func collectsChangesAfterReferenceOnly() throws {
        let store = try fixture.newMission()
        let old = try store.perform(AddPatient(triage: .sk2))
        let rtw = try store.perform(AddTemporaryUnit(callsign: "RK 1", type: .rtw))
        fixture.clock.advance(60)
        let since = fixture.clock.now
        fixture.clock.advance(60)

        let fresh = try store.perform(AddPatient(triage: .sk1))
        try store.perform(SetTriage(patientID: old.id, triage: .sk1))
        try store.perform(AssignUnit(patientID: old.id, unitID: rtw.id))
        try store.perform(StartTransport(patientID: old.id))
        try store.perform(SendMessage("Zufahrt Nord gesperrt", kind: .warning))
        try store.perform(AddJournalText("Polizei vor Ort"))
        try store.perform(AddPlaceholder(type: .ktw))

        let changes = MissionChanges.collect(store.state, since: since, now: fixture.clock.now)
        #expect(changes.count(.newPatient) == 1)
        #expect(changes.items.first { $0.kind == .newPatient }?.subject == .patient(fresh.id))
        #expect(changes.count(.triageChange) == 1)
        #expect(changes.items.first { $0.kind == .triageChange }?.title == "Patient \(old.number): SK 2 → SK 1")
        #expect(changes.count(.departure) == 1)
        #expect(changes.items.first { $0.kind == .departure }?.detail == "mit RK 1")
        #expect(changes.count(.message) == 1)
        #expect(changes.count(.journal) == 1)
        #expect(changes.count(.unitRequested) == 1)
        #expect(changes.count(.unitNew) == 0, "RK 1 kam vor dem Bezugspunkt")
        // Neuer SK‑1-Patient, Verschlechterung und Warnung werden hervorgehoben.
        #expect(changes.alertCount == 3)
        #expect(changes.summary.hasPrefix("1 neuer Patient (1× SK 1) · 1 SK-Änderung · 1 Abfahrt"))
    }

    @Test func confirmationWithoutChangeIsNotNew() throws {
        let store = try fixture.newMission()
        let patient = try store.perform(AddPatient(triage: .sk3))
        let since = fixture.clock.now
        fixture.clock.advance(120)
        try store.perform(ConfirmTriage(patientID: patient.id))
        let changes = MissionChanges.collect(store.state, since: since, now: fixture.clock.now)
        #expect(changes.isEmpty)
        #expect(changes.summary == "Nichts Neues")
    }

    @Test func arrivalIsRecordedWithTime() throws {
        let store = try fixture.newMission()
        let unit = try store.perform(AddTemporaryUnit(callsign: "RK 2", type: .rtw))
        try store.perform(SetExpectedArrival(unitID: unit.id, minutes: 10))
        let since = fixture.clock.now
        fixture.clock.advance(300)
        try store.perform(MarkUnitArrived(unitID: unit.id))
        #expect(store.state.units.first { $0.id == unit.id }?.arrivedAt == fixture.clock.now)
        let changes = MissionChanges.collect(store.state, since: since, now: fixture.clock.now)
        #expect(changes.items.map(\.title) == ["RK 2 eingetroffen"])
        #expect(changes.summary == "1 Einheit eingetroffen")
    }

    @Test func referencePoints() throws {
        let store = try fixture.newMission()
        let start = store.state.mission.startedAt
        let now = fixture.clock.now.addingTimeInterval(3600)
        #expect(MissionChanges.start(of: .lastSeen, lastSeen: nil, state: store.state, now: now) == start)
        #expect(MissionChanges.start(of: .lastSituationReport, lastSeen: nil, state: store.state, now: now) == start)
        #expect(MissionChanges.start(of: .minutes(15), lastSeen: nil, state: store.state, now: now) == now.addingTimeInterval(-900))
        fixture.clock.advance(600)
        try store.perform(AddSituationReport(text: "Lage stabil"))
        #expect(MissionChanges.start(of: .lastSituationReport, lastSeen: nil, state: store.state, now: now) == fixture.clock.now)
        let seen = fixture.clock.now.addingTimeInterval(-30)
        #expect(MissionChanges.start(of: .lastSeen, lastSeen: seen, state: store.state, now: now) == seen)
    }

    @Test func worseningRule() {
        #expect(MissionChanges.isWorsening(from: .sk3, to: .sk2))
        #expect(MissionChanges.isWorsening(from: .ungesichtet, to: .sk1))
        #expect(MissionChanges.isWorsening(from: .sk1, to: .verstorben))
        #expect(!MissionChanges.isWorsening(from: .sk1, to: .sk2))
        #expect(!MissionChanges.isWorsening(from: .ungesichtet, to: .sk3))
    }
}
