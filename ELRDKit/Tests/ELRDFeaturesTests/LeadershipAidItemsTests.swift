import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDFeatures
@testable import ELRDStore

@Suite("Offene Punkte: Führungsspanne, Verpflegung, Reaktionszeit (Schritte 164–166)")
@MainActor
struct LeadershipAidItemsTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func store(units: Int) throws -> MissionStore {
        let store = try PreviewData.makeStore(now: start)
        let ablage = try #require(store.state.activeSections.first { $0.name == "Patientenablage" })
        for index in 0..<units {
            try store.perform(AddTemporaryUnit(callsign: "Rotkreuz Test \(index + 1)", type: index.isMultiple(of: 2) ? .rtw : .ktw, sectionID: ablage.id))
        }
        return store
    }

    @Test func spanOfControlItemLeadsToSheetTarget() throws {
        let store = try store(units: 6)
        let item = try #require(OpenItem.items(for: store.state, now: start).first { $0.kind == .spanOfControl })
        #expect(item.title == "Einsatzleitung führt 6 direkt")
        #expect(item.detail.hasPrefix("mehr als 5 (6 Einheiten in Abschnitten ohne Leitung)"))
        #expect(item.actionTitle == "Leitung einsetzen")
        #expect(item.target == .spanOfControl(.missionLead))
        #expect(item.responseKey == "span-lead", "Zähleränderung ist derselbe Punkt")

        var reminders = ReminderSettings()
        reminders.spanOfControlLimit = 0
        #expect(!OpenItem.items(for: store.state, now: start, reminders: reminders).contains { $0.kind == .spanOfControl })
    }

    @Test func cateringItemAfterTwoHours() throws {
        let store = try store(units: 3)
        #expect(!OpenItem.items(for: store.state, now: start).contains { $0.kind == .cateringDue })
        let later = start.addingTimeInterval(2 * 3600 + 600)
        let item = try #require(OpenItem.items(for: store.state, now: later).first { $0.kind == .cateringDue })
        #expect(item.title == "Getränke für 6 Kräfte anfordern")
        #expect(item.detail == "Einsatz läuft seit 2 h 10 min · ca. 12 l für 4 h")
        #expect(item.target == .catering)
        #expect(item.since == start.addingTimeInterval(2 * 3600))
    }

    @Test func newTargetsSurviveNotificationPayload() {
        let section = SectionID()
        for target in [OpenItem.Target.spanOfControl(.missionLead), .spanOfControl(.section(section)), .catering] {
            #expect(NotificationPayload.decode(NotificationPayload.encode(target)) == target)
        }
    }

    @Test func recorderMeasuresTimeUntilResolved() throws {
        let store = try PreviewData.makeStore(now: start)
        let recorder = OpenItemResponseRecorder(repository: nil)
        let settings = AppSettings()
        recorder.record(store.state, now: start.addingTimeInterval(60), settings: settings)
        let open = recorder.log(for: store.missionID).observations
        #expect(open.contains { $0.kindKey == OpenItem.Kind.criticalWithoutTransport.key && $0.since == start }, "SK 1 seit Anlage")
        #expect(!open.contains { $0.kindKey == OpenItem.Kind.placeholderUnits.key }, "reine Zustände nicht")

        // SK 1 bekommt nach 7 min ein Transportmittel.
        let sk1 = try #require(store.state.activePatients.first { $0.triage == .sk1 })
        let rtw = try store.perform(AddTemporaryUnit(callsign: "Rotkreuz RTW 1", type: .rtw))
        try store.perform(AssignUnit(patientID: sk1.id, unitID: rtw.id))
        recorder.record(store.state, now: start.addingTimeInterval(7 * 60), settings: settings)

        let stat = try #require(recorder.stats(for: store.missionID).first { $0.kindKey == OpenItem.Kind.criticalWithoutTransport.key })
        #expect(stat.count == 1)
        #expect(stat.resolved == 1)
        #expect(stat.medianMinutes == 7)
        #expect(stat.title == "SK 1 ohne Transportmittel")
    }
}
