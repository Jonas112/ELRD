import Foundation
import Testing
@testable import ELRDDomain

@Suite("Verpflegung und Reaktionszeit (Schritte 165, 166)")
struct CateringAndResponseTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let settings = CateringSettings()

    private func minutes(_ value: Double) -> Date { start.addingTimeInterval(value * 60) }

    // MARK: Verpflegung

    @Test func drinksAfterTwoHoursMealAfterFour() {
        #expect(CateringPlanner.due(startedAt: start, now: minutes(119), persons: 20, requests: [], weather: nil, settings: settings).isEmpty)
        let drinks = CateringPlanner.due(startedAt: start, now: minutes(120), persons: 20, requests: [], weather: nil, settings: settings)
        #expect(drinks.map(\.stage) == [.drinks])
        #expect(drinks.first?.dueAt == minutes(120))
        #expect(drinks.first?.liters == 40, "20 Kräfte × 4 h × 0,5 l")
        let both = CateringPlanner.due(startedAt: start, now: minutes(240), persons: 20, requests: [], weather: nil, settings: settings)
        #expect(both.map(\.stage) == [.drinks, .meal])
        #expect(both.last?.liters == nil)
    }

    @Test func nobodyThereNothingDue() {
        #expect(CateringPlanner.due(startedAt: start, now: minutes(500), persons: 0, requests: [], weather: nil, settings: settings).isEmpty)
    }

    @Test func nextStageCountsFromLastRequest() {
        let request = CateringRequest(stage: .drinks, requestedAt: minutes(130), persons: 20, liters: 40)
        let at250 = CateringPlanner.due(startedAt: start, now: minutes(250), persons: 20, requests: [request], weather: nil, settings: settings)
        #expect(at250.map(\.stage) == [.meal], "Getränke erst wieder 4 h nach der Anforderung")
        let at370 = CateringPlanner.due(startedAt: start, now: minutes(370), persons: 20, requests: [request], weather: nil, settings: settings)
        #expect(at370.first { $0.stage == .drinks }?.dueAt == minutes(370))
    }

    @Test func heatBringsDrinksEarlierAndDoubles() {
        let hot = MissionWeather(temperatureCelsius: 31, observedAt: start)
        #expect(hot.stress(settings: settings) == .heat)
        let due = CateringPlanner.due(startedAt: start, now: minutes(60), persons: 10, requests: [], weather: hot, settings: settings)
        #expect(due.map(\.stage) == [.drinks])
        #expect(due.first?.liters == 40, "10 × 4 h × 1,0 l bei Hitze")
        #expect(MissionWeather(temperatureCelsius: 3, observedAt: start).stress(settings: settings) == .cold)
        #expect(MissionWeather(temperatureCelsius: 18, observedAt: start).stress(settings: settings) == .normal)
        // Von Hand hat Vorrang vor der Temperatur.
        #expect(MissionWeather(temperatureCelsius: 31, manualStress: .normal, observedAt: start).stress(settings: settings) == .normal)
    }

    @Test func switchedOffStagesAreSkipped() {
        var off = CateringSettings()
        off.drinksAfterMinutes = 0
        off.mealAfterMinutes = 0
        #expect(CateringPlanner.due(startedAt: start, now: minutes(600), persons: 10, requests: [], weather: nil, settings: off).isEmpty)
    }

    @Test func requestTextHasNoPersonalDataAndMentionsCold() throws {
        let cold = MissionWeather(temperatureCelsius: -2, observedAt: start)
        let due = CateringPlanner.due(startedAt: start, now: minutes(130), persons: 12, requests: [], weather: cold, settings: settings)
        let text = CateringPlanner.requestText(try #require(due.first), missionNumber: "2026/7", location: "Festplatz", weather: cold, now: minutes(130))
        #expect(text.contains("Einsatz 2026/7, Festplatz"))
        #expect(text.contains("warme Getränke (Tee) für ca. 12 Einsatzkräfte"))
        #expect(text.contains("Kälte am Einsatzort (-2 °C)"))
    }

    @Test func oldSettingsDecodeWithDefaults() throws {
        let decoded = try JSONDecoder().decode(ReminderSettings.self, from: Data(#"{"situationReportMinutes": 20}"#.utf8))
        #expect(decoded.situationReportMinutes == 20)
        #expect(decoded.spanOfControlLimit == 5)
        #expect(decoded.catering == CateringSettings())
        let partial = try JSONDecoder().decode(CateringSettings.self, from: Data(#"{"mealAfterMinutes": 300}"#.utf8))
        #expect(partial.mealAfterMinutes == 300)
        #expect(partial.drinksAfterMinutes == 120)
    }

    // MARK: Reaktionszeit

    @Test func logOpensClosesAndBackdates() {
        var log = OpenItemResponseLog()
        let a = OpenItemResponseLog.Current(key: "sk1-A", kindKey: "criticalWithoutTransport", since: minutes(2))
        let b = OpenItemResponseLog.Current(key: "report", kindKey: "situationReportDue", since: nil)
        let opened = log.update(current: [a, b], acknowledged: [], now: minutes(5))
        #expect(opened)
        #expect(log.observations.map(\.since) == [minutes(2), minutes(5)], "bekannte Fälligkeit zählt, sonst „jetzt“")
        let unchanged = log.update(current: [a, b], acknowledged: [], now: minutes(6))
        #expect(!unchanged, "unverändert")
        // a erledigt, b abgehakt.
        let closed = log.update(current: [], acknowledged: ["report"], now: minutes(11))
        #expect(closed)
        #expect(log.observations[0].resolvedAt == minutes(11))
        #expect(!log.observations[0].acknowledged)
        #expect(log.observations[1].acknowledged)
        // Taucht derselbe Punkt wieder auf, beginnt eine neue Beobachtung.
        _ = log.update(current: [a], acknowledged: [], now: minutes(20))
        #expect(log.observations.count == 3)
        #expect(log.observations[2].since == minutes(11), "frühestens ab der letzten Erledigung, nicht ab der alten Fälligkeit")
    }

    @Test func summaryPerKindWithMedianAndLongest() throws {
        let log = OpenItemResponseLog(observations: [
            OpenItemObservation(key: "1", kindKey: "k1", since: minutes(0), resolvedAt: minutes(3)),
            OpenItemObservation(key: "2", kindKey: "k1", since: minutes(10), resolvedAt: minutes(19)),
            OpenItemObservation(key: "3", kindKey: "k1", since: minutes(20), resolvedAt: minutes(25), acknowledged: true),
            OpenItemObservation(key: "4", kindKey: "k1", since: minutes(30)),
            OpenItemObservation(key: "5", kindKey: "k2", since: minutes(40), resolvedAt: minutes(42)),
        ])
        let stats = OpenItemResponseStat.summarize(log, order: ["k2", "k1"], titles: ["k1": "SK 1 ohne Transportmittel"])
        #expect(stats.map(\.kindKey) == ["k2", "k1"], "Reihenfolge nach Dringlichkeit")
        let first = try #require(stats.last)
        #expect(first.count == 4)
        #expect(first.resolved == 2)
        #expect(first.acknowledged == 1)
        #expect(first.stillOpen == 1)
        #expect(first.medianMinutes == 5, "3, 5, 9 → 5")
        #expect(first.longestMinutes == 9)
        #expect(first.longestSince == minutes(10))
        #expect(first.summaryLine(missionStart: start) == "SK 1 ohne Transportmittel: 4×, Median 5 min, längste 9 min (ab +10 min), 1 nur abgehakt, 1 noch offen")
        #expect(stats.first?.title == "k2", "ohne Bezeichnung der Schlüssel")
        #expect(OpenItemResponseStat.median([4, 1]) == 3)
    }

    @Test func debriefWithOnlyResponseTimesIsNotEmptyAndOldDebriefDecodes() throws {
        var debrief = MissionDebrief()
        #expect(debrief.isEmpty)
        debrief.responseTimes = [OpenItemResponseStat(kindKey: "k", title: "T", count: 1, resolved: 1, acknowledged: 0, stillOpen: 0,
                                                      medianMinutes: 2, longestMinutes: 2, longestSince: start)]
        #expect(!debrief.isEmpty)
        let old = try JSONDecoder().decode(MissionDebrief.self, from: Data(#"{"participants": "A"}"#.utf8))
        #expect(old.responseTimes == nil)
        #expect(old.participants == "A")
    }
}
