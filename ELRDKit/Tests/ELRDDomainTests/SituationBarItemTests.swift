import Foundation
import Testing
@testable import ELRDDomain

@Suite("Lageleiste (Schritt 159)")
struct SituationBarItemTests {
    @Test func standardIsTheFourTriageCounters() {
        #expect(AppSettings().situationBarItems == [.sk1, .sk2, .sk3, .ungesichtet])
        #expect(AppSettings().situationBarItemsRaw == nil)
    }

    @Test func normalizedRemovesDuplicatesAndLimits() {
        #expect(SituationBarItem.normalized([.waiting, .waiting, .sk1]) == [.waiting, .sk1])
        #expect(SituationBarItem.normalized([]) == SituationBarItem.standard)
        #expect(SituationBarItem.normalized(SituationBarItem.allCases).count == SituationBarItem.maximumCount)
    }

    @Test func storedChoiceSurvivesAndUnknownValuesAreSkipped() throws {
        var settings = AppSettings()
        settings.situationBarItems = [.waiting, .freeUnits, .journal]
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.situationBarItems == [.waiting, .freeUnits, .journal])

        settings.situationBarItemsRaw = ["kuenftigeKachel", "sk1"]
        #expect(settings.situationBarItems == [.sk1])
        settings.situationBarItems = SituationBarItem.standard
        #expect(settings.situationBarItemsRaw == nil, "Standard wird nicht gespeichert")
    }

    @Test func titlesAreUnique() {
        #expect(Set(SituationBarItem.allCases.map(\.title)).count == SituationBarItem.allCases.count)
        #expect(SituationBarItem.allCases.filter(\.isAction) == [.journal, .situationReport])
    }
}
