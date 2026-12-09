import Foundation
import Testing
@testable import ELRDDomain

@Suite("Lehrfälle (Schritt 161)")
struct TeachingCaseTests {
    private func patient() -> Patient {
        var patient = Patient(
            missionID: MissionID(),
            metadata: .new(by: Fixture.author, at: Fixture.start),
            number: 3,
            triage: .sk1,
            firstName: "Erika",
            lastName: "Muster",
            estimatedAge: 47,
            gender: .weiblich
        )
        patient.triageHistory = [
            TriageChange(at: Fixture.start, triage: .sk2),
            TriageChange(at: Fixture.start.addingTimeInterval(600), triage: .sk1),
        ]
        patient.addInjury(Injury(diagnosis: "Unterschenkelfraktur", region: .unterschenkel, side: .rechts, masterInjuryID: MasterInjuryID()))
        patient.addInjury(Injury(diagnosis: "Biss von Nachbars Hund Bello", region: .arm, side: .links))
        patient.abcd = ABCDStatus(airway: 0, breathing: 1)
        patient.notes = "Wohnt Hauptstraße 5"
        patient.isTeachingCase = true
        return patient
    }

    @Test func keepsOnlyStructuredData() throws {
        let item = TeachingCase.make(from: patient(), missionType: .verkehrsunfall, missionStart: Fixture.start, now: Fixture.start, calendar: Fixture.calendar)
        #expect(item.triageSequence == [.sk2, .sk1])
        #expect(item.finalTriage == .sk1)
        #expect(item.ageGroup == 40)
        #expect(item.month == "2026-10")
        #expect(item.injuries.map(\.diagnosis) == ["Unterschenkelfraktur", nil], "eigene Diagnose (Freitext) entfällt")
        #expect(item.injuries.last?.text.hasPrefix("Verletzung") == true)
        let encoded = String(decoding: try JSONEncoder().encode(item), as: UTF8.self)
        for secret in ["Erika", "Muster", "Hauptstraße", "Bello", "A-3"] {
            #expect(!encoded.contains(secret), "\(secret) darf nicht in der Fallsammlung stehen")
        }
        #expect(item.title == "SK 2 → SK 1 · 40–49 Jahre · \(Gender.weiblich.displayName)")
    }

    @Test func collectsOnlyMarkedPatientsOfClosedRealMissionsOnce() {
        var mission = Fixture.mission(type: .verkehrsunfall)
        let marked = patient()
        var unmarked = patient()
        unmarked.isTeachingCase = nil
        #expect(AppSettings.newTeachingCases(patients: [marked], mission: mission, existing: [], now: Fixture.start).isEmpty, "erst nach Einsatzende")
        mission.close(at: Fixture.start.addingTimeInterval(3600))
        let first = AppSettings.newTeachingCases(patients: [marked, unmarked], mission: mission, existing: [], now: Fixture.start)
        #expect(first.count == 1)
        #expect(AppSettings.newTeachingCases(patients: [marked], mission: mission, existing: first, now: Fixture.start).isEmpty, "keine Doppelten")
        mission.isExercise = true
        #expect(AppSettings.newTeachingCases(patients: [marked], mission: mission, existing: [], now: Fixture.start).isEmpty, "Übungen nicht")
    }

    @Test func scenarioFromCases() {
        let item = TeachingCase.make(from: patient(), missionType: .verkehrsunfall, missionStart: Fixture.start, now: Fixture.start, calendar: Fixture.calendar)
        let scenario = ExerciseScenario.fromTeachingCases([item, item])
        #expect(scenario.id == ExerciseScenario.teachingCasesID)
        #expect(scenario.patients.count == 2)
        #expect(scenario.patients.first?.expected == .sk1)
        #expect(scenario.patients.first?.estimatedAge == 45)
        #expect(scenario.patients.first?.findings.contains("Unterschenkelfraktur (Unterschenkel rechts)") == true)
        #expect(scenario.patients.first?.findings.contains("ABCD:") == true)
    }

    @Test func settingsDecodeWithoutCases() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(decoded.teachingCases.isEmpty)
    }
}
