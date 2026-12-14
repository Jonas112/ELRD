import Foundation
import Testing
@testable import ELRDDomain
@testable import ELRDStore

@Suite("Gefahrgut erfassen (Schritt 168)")
@MainActor
struct HazmatCommandTests {
    let fixture: StoreFixture

    init() throws {
        fixture = try StoreFixture()
    }

    private func assessment(_ un: Int?, _ number: String?) -> HazmatAssessment {
        HazmatAssessment(
            unNumber: un,
            hazardNumber: number.flatMap(HazardNumber.init),
            catalog: HazmatCatalog.combined(custom: [], replacesCore: false),
            settings: HazmatSettings()
        )
    }

    @Test func recordsCirclesJournalAndHazards() throws {
        let store = try fixture.newMission()
        let center = GeoCoordinate(latitude: 50.3, longitude: 10.2)!
        let entry = try store.perform(RecordHazmat(assessment(1017, "265"), center: center))

        let circles = store.state.mapObjects.active
        #expect(circles.count == 2)
        let radii = circles.compactMap { object -> Double? in
            if case let .circle(_, radius) = object.shape { return radius }
            return nil
        }
        #expect(Set(radii) == [100, 200], "giftiges Gas: erhöhte Abstände")
        #expect(circles.contains { $0.title == "Gefahrenbereich UN 1017 (Vorschlag)" })
        #expect(entry.text.hasPrefix("Gefahrgut: UN 1017 – Chlor"))
        #expect(store.state.mission.hazards == "Gefahrgut UN 1017 – Chlor (Gefahrnummer 265)")

        // Zweimal dasselbe: keine doppelte Zeile in den Gefahren.
        try store.perform(RecordHazmat(assessment(1017, "265"), center: nil))
        #expect(store.state.mission.hazards == "Gefahrgut UN 1017 – Chlor (Gefahrnummer 265)")
        #expect(store.state.mapObjects.active.count == 2, "ohne Mittelpunkt keine Kreise")
    }

    @Test func keepsExistingHazardsAndCanSkipThem() throws {
        let store = try fixture.newMission()
        try store.perform(EditMission { $0.hazards = "Stromleitung" })
        try store.perform(RecordHazmat(assessment(1203, "33"), center: nil))
        #expect(store.state.mission.hazards == "Stromleitung\nGefahrgut UN 1203 – Benzin (Ottokraftstoff) (Gefahrnummer 33)")
        try store.perform(RecordHazmat(assessment(1202, "30"), center: nil, addsToHazards: false))
        #expect(store.state.mission.hazards?.contains("1202") == false)
        #expect(store.state.journal.active.filter { $0.text.hasPrefix("Gefahrgut:") }.count == 2)
    }
}
