import Foundation
import Testing
@testable import ELRDDomain

@Suite("Stichwort-Hochstufung (Schritt 158)")
struct AlarmEscalationTests {
    let standard = AlarmThreshold.standardList

    @Test func standardFollowsVehicleTable() {
        #expect(AlarmThreshold.standard(for: .rd1) == AlarmThreshold(.rd1, maxPatients: 1, maxCritical: 0))
        #expect(AlarmThreshold.standard(for: .rd3) == AlarmThreshold(.rd3, maxPatients: 2, maxCritical: 1))
        #expect(AlarmThreshold.standard(for: .rd5) == AlarmThreshold(.rd5, maxPatients: 5, maxCritical: 3))
    }

    @Test func noSuggestionWithinThresholdOrWithoutStichwort() {
        #expect(AlarmEscalation.evaluate(current: .rd3, patients: 2, critical: 1, thresholds: standard) == nil)
        #expect(AlarmEscalation.evaluate(current: nil, patients: 20, critical: 5, thresholds: standard) == nil)
    }

    @Test func suggestsSmallestSufficient() throws {
        let three = try #require(AlarmEscalation.evaluate(current: .rd3, patients: 3, critical: 1, thresholds: standard))
        #expect(three.suggested == .rd4)
        #expect(!three.exceedsHighest)
        // Eine SK 1 bei RD 1 (ohne NEF) → RD 2.
        #expect(AlarmEscalation.evaluate(current: .rd1, patients: 1, critical: 1, thresholds: standard)?.suggested == .rd2)
        // Zu viele SK 1 für RD 4 → RD 5.
        #expect(AlarmEscalation.evaluate(current: .rd3, patients: 4, critical: 3, thresholds: standard)?.suggested == .rd5)
    }

    @Test func beyondHighest() throws {
        let beyond = try #require(AlarmEscalation.evaluate(current: .rd3, patients: 9, critical: 1, thresholds: standard))
        #expect(beyond.suggested == .rd5)
        #expect(beyond.exceedsHighest)
        let top = try #require(AlarmEscalation.evaluate(current: .rd5, patients: 9, critical: 1, thresholds: standard))
        #expect(top.suggested == nil)
        #expect(top.situationText == "9 Verletzte, davon 1 SK 1")
    }

    @Test func customThresholdsWin() {
        let custom = [AlarmThreshold(.rd3, maxPatients: 5, maxCritical: 2)]
        #expect(AlarmEscalation.evaluate(current: .rd3, patients: 4, critical: 2, thresholds: custom) == nil)
        // Fehlende Stichworte behalten den Standard.
        #expect(AlarmEscalation.evaluate(current: .rd3, patients: 6, critical: 2, thresholds: custom)?.suggested == .rd5)
    }

    @Test func additionalUnitsAreTheDifference() {
        #expect(Alarmstichwort.rd4.additionalUnits(from: .rd3) == [.rtw: 2, .nef: 1])
        #expect(Alarmstichwort.rd2.additionalUnits(from: .rd1) == [.nef: 1])
        #expect(Alarmstichwort.rd3.additionalUnitsToCreate(from: nil) == Alarmstichwort.rd3.unitsToCreate)
        #expect(Alarmstichwort.rd5.additionalSummary(from: .rd4) == "1 RTW, 1 NEF")
        #expect(Alarmstichwort.rd1 < .rd5)
    }

    @Test func remindersDecodeWithoutThresholds() throws {
        let decoded = try JSONDecoder().decode(ReminderSettings.self, from: Data("{}".utf8))
        #expect(decoded.alarmThresholds == nil)
        #expect(decoded.effectiveAlarmThresholds == AlarmThreshold.standardList)
    }
}
