import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDPersistence
@testable import ELRDStore

@Suite("Führungsspanne und Verpflegung (Schritte 164, 165)")
@MainActor
struct LeadershipAidsTests {
    private func addUnits(_ store: MissionStore, _ types: [UnitType], to section: SectionID?) throws -> [MissionUnit] {
        try types.enumerated().map { index, type in
            try store.perform(AddTemporaryUnit(callsign: "Test \(type.shortName) \(index + 1) \(UUID().uuidString.prefix(4))", type: type, sectionID: section))
        }
    }

    // MARK: Führungsspanne

    @Test func missionLeadLeadsUnitsOfSectionsWithoutLeader() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission() // Bereitstellungsraum (Initial), Patientenablage
        let ablage = try #require(store.state.activeSections.first { $0.name == "Patientenablage" })
        _ = try addUnits(store, [.rtw, .rtw, .rtw, .ktw], to: ablage.id)
        _ = try addUnits(store, [.rtw, .ktw], to: nil) // landen im Initialabschnitt
        try store.perform(AddAlarmstichwort(.rd2)) // Platzhalter zählen nicht
        #expect(SpanOfControl.findings(store.state, limit: 6).isEmpty, "6 sind nicht mehr als 6")

        let finding = try #require(SpanOfControl.findings(store.state, limit: 5).first)
        #expect(finding.leader == .missionLead)
        #expect(finding.count == 6)
        #expect(finding.breakdown == "6 Einheiten in Abschnitten ohne Leitung")
        #expect(finding.suggestion == .appointLeader(ablage.id), "größter Abschnitt ohne Leitung")

        // Mit Abschnittsleitung führt die Einsatzleitung nur noch sie (+ 2 im BR).
        try store.perform(SetSectionLeader(sectionID: ablage.id, name: "Max Muster", callsign: "Ablage", radioChannel: ""))
        #expect(SpanOfControl.findings(store.state, limit: 5).isEmpty)
        #expect(SpanOfControl.findings(store.state, limit: 0).isEmpty, "0 = aus")
    }

    @Test func overloadedSectionSuggestsSplitAndSplitMovesUnits() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let ablage = try #require(store.state.activeSections.first { $0.name == "Patientenablage" })
        try store.perform(SetSectionLeader(sectionID: ablage.id, name: "Max Muster", callsign: "", radioChannel: ""))
        let units = try addUnits(store, [.rtw, .ktw, .rtw, .ktw, .rtw, .ktw, .rtw], to: ablage.id)

        let finding = try #require(SpanOfControl.findings(store.state, limit: 5).first)
        #expect(finding.leader == .section(ablage.id))
        #expect(finding.count == 7)
        #expect(finding.breakdown == "4 RTW, 3 KTW")
        guard case .split(let source, let name, let proposed) = finding.suggestion else {
            Issue.record("Vorschlag Abschnitt teilen erwartet")
            return
        }
        #expect(source == ablage.id)
        #expect(name == "Patientenablage – RTW")
        #expect(Set(proposed) == Set(units.filter { $0.type == .rtw }.map(\.id)), "größte Gruppe gleichen Typs")

        let section = try store.perform(SplitSection(name: name, unitIDs: proposed, leaderName: "Erika Muster", leaderCallsign: "Ablage 2"))
        #expect(!section.isInitial)
        #expect(section.leaderName == "Erika Muster")
        #expect(store.state.activeUnits.filter { $0.sectionID == section.id }.count == 4)
        #expect(SpanOfControl.findings(store.state, limit: 5).isEmpty)
        #expect(throws: CommandError.self) { try store.perform(SplitSection(name: "Leer", unitIDs: [])) }
    }

    @Test func splitFallsBackToHalfWhenNoTypeGroupFits() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let ablage = try #require(store.state.activeSections.first { $0.name == "Patientenablage" })
        try store.perform(SetSectionLeader(sectionID: ablage.id, name: "", callsign: "Ablage", radioChannel: ""))
        _ = try addUnits(store, Array(repeating: .ktw, count: 8), to: ablage.id)
        let finding = try #require(SpanOfControl.findings(store.state, limit: 5).first)
        guard case .split(_, let name, let proposed) = finding.suggestion else {
            Issue.record("Vorschlag Abschnitt teilen erwartet")
            return
        }
        #expect(name == "Patientenablage 2")
        #expect(proposed.count == 4)
    }

    // MARK: Verpflegung

    @Test func cateringDueFromCrewEstimateAndRequestResets() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        _ = try addUnits(store, [.rtw, .rtw, .ktw], to: nil)
        try store.perform(AddAlarmstichwort(.rd2))
        let settings = CateringSettings()
        let persons = store.state.cateringPersons(settings: settings)
        #expect(persons.total == 6, "3 Fahrzeuge ohne Angabe à 2, Platzhalter nicht")
        #expect(persons.estimated == 6)
        #expect(store.state.cateringDue(now: fixture.clock.now, settings: settings).isEmpty)

        fixture.clock.advance(2 * 3600)
        let due = store.state.cateringDue(now: fixture.clock.now, settings: settings)
        #expect(due.map(\.stage) == [.drinks])
        #expect(due.first?.liters == 12)

        let request = try store.perform(RecordCateringRequest(stage: .drinks, persons: 8, liters: 16, text: "Getränke für 8"))
        #expect(request.persons == 8)
        #expect(store.state.mission.cateringRequests == [request])
        #expect(store.state.cateringDue(now: fixture.clock.now, settings: settings).isEmpty)
        #expect(store.state.chronologicalJournal.last?.text == "Verpflegung angefordert: Getränke für 8")
        #expect(throws: CommandError.self) { try store.perform(RecordCateringRequest(stage: .meal, persons: 0, liters: nil, text: "")) }
    }

    @Test func automaticWeatherNeverOverridesManual() throws {
        let fixture = try StoreFixture()
        let store = try fixture.newMission()
        let now = fixture.clock.now
        try store.perform(SetMissionWeather(MissionWeather(temperatureCelsius: 30, observedAt: now), isAutomatic: true))
        #expect(store.state.mission.weather?.temperatureCelsius == 30)
        #expect(store.state.visibleLog.last?.message == "Witterung: Hitze (Apple Wetter)")

        // Kleine Schwankung: nicht gespeichert.
        try store.perform(SetMissionWeather(MissionWeather(temperatureCelsius: 30.4, observedAt: now.addingTimeInterval(1800)), isAutomatic: true))
        #expect(store.state.mission.weather?.temperatureCelsius == 30)

        try store.perform(SetMissionWeather(MissionWeather(temperatureCelsius: 30, manualStress: .normal, observedAt: now), isAutomatic: false))
        try store.perform(SetMissionWeather(MissionWeather(temperatureCelsius: 12, observedAt: now.addingTimeInterval(3600)), isAutomatic: true))
        #expect(store.state.mission.weather?.manualStress == .normal, "von Hand hat Vorrang")
        #expect(store.state.mission.weather?.temperatureCelsius == 30)
    }
}
