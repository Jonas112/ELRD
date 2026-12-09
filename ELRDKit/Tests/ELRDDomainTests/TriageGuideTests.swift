import Foundation
import Testing
@testable import ELRDDomain

@Suite("Geführte Sichtung (Schritt 87)")
struct TriageGuideTests {
    private func run(_ algorithm: TriageAlgorithm, _ answers: [Bool], isChild: Bool = false) -> TriageSession {
        var session = TriageSession(algorithm: algorithm, isChild: isChild)
        for answer in answers { session.answer(answer) }
        return session
    }

    @Test func mstartUnremarkableWalkingIsSK3() throws {
        // Atmung ja, AF ok, Puls ja, befolgt ja, Stridor nein, Blutung nein, gehfähig ja
        let session = run(.mstart, [true, true, true, true, false, false, true])
        let suggestion = try #require(session.suggestion)
        #expect(suggestion.triage == .sk3)
        #expect(session.current == nil)
        #expect(suggestion.protocolText.hasPrefix("Sichtung nach mSTaRT: Atmung ja, AF 10–30 ja"))
    }

    @Test func mstartStopsAtFirstRedCriterion() throws {
        let session = run(.mstart, [true, false])
        #expect(session.suggestion?.triage == .sk1)
        #expect(session.suggestion?.reason.contains("Atemfrequenz") == true)
        // Weitere Antworten ändern nichts mehr.
        var after = session
        after.answer(true)
        #expect(after.answers.count == 2)
    }

    @Test func mstartBleedingAddsMeasure() throws {
        let suggestion = try #require(run(.mstart, [true, true, true, true, false, true]).suggestion)
        #expect(suggestion.triage == .sk1)
        #expect(suggestion.measures == ["Blutung stoppen"])
    }

    @Test func mstartNotWalkingIsSK2AndBackWorks() throws {
        var session = run(.mstart, [true, true, true, true, false, false, false])
        #expect(session.suggestion?.triage == .sk2)
        session.back()
        #expect(session.suggestion == nil)
        #expect(session.current?.id == "walking")
        session.answer(true)
        #expect(session.suggestion?.triage == .sk3)
    }

    @Test func priorABCDEThenWalking() throws {
        // Blutung nein, A–E nein, gehfähig nein → SK 2
        #expect(run(.prior, [false, false, false, false, false, false, false]).suggestion?.triage == .sk2)
        // C ja → SK 1
        let c = try #require(run(.prior, [false, false, false, true]).suggestion)
        #expect(c.triage == .sk1)
        #expect(c.reason.hasPrefix("C"))
        #expect(c.measures == ["Starke Blutung stoppen"])
    }

    @Test func priorAsksChildSignsOnlyForChildren() {
        #expect(TriageSession(algorithm: .prior).questions.count == 7)
        let child = TriageSession(algorithm: .prior, isChild: true)
        #expect(child.questions.count == 8)
        #expect(run(.prior, [false, false, false, false, false, false, true], isChild: true).suggestion?.triage == .sk1)
    }

    @Test func everyPathEndsWithASuggestion() {
        for algorithm in TriageAlgorithm.allCases {
            for isChild in [false, true] {
                var noSession = TriageSession(algorithm: algorithm, isChild: isChild)
                var yesSession = noSession
                for _ in noSession.questions {
                    noSession.answer(false)
                    yesSession.answer(true)
                }
                #expect(noSession.suggestion != nil)
                #expect(yesSession.suggestion != nil)
            }
        }
    }

    @Test func settingsKeepAlgorithmAndTolerateUnknownValue() throws {
        var settings = AppSettings()
        settings.triageAlgorithm = .prior
        let restored = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(restored.triageAlgorithm == .prior)
        let unknown = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"triageAlgorithm":"neu"}"#.utf8))
        #expect(unknown.triageAlgorithm == .mstart)
    }

    // MARK: Schritt 155 – kindgerechte Sichtung

    @Test func mstartChildUsesChildRates() throws {
        // Atmung ja → springt zu AF; AF 15–45 nein → SK 1 mit Kinder-Begründung
        let session = run(.mstart, [true, false], isChild: true)
        let suggestion = try #require(session.suggestion)
        #expect(suggestion.triage == .sk1)
        #expect(suggestion.reason.contains("15"))
        #expect(session.answered.map(\.question.id) == ["breathing", "rate"])
        #expect(suggestion.protocolText.hasPrefix("Sichtung nach mSTaRT Kind (JumpSTART): Atmung ja, AF 15–45 nein"))
    }

    @Test func mstartChildApneaWithPulseGetsRescueBreaths() throws {
        // Keine Atmung, Puls ja, Atmung nach 5 Beatmungen ja → SK 1
        #expect(run(.mstart, [false, true, true], isChild: true).suggestion?.triage == .sk1)
        // … nein → verstorben
        #expect(run(.mstart, [false, true, false], isChild: true).suggestion?.triage == .verstorben)
        // Keine Atmung, kein Puls → verstorben
        #expect(run(.mstart, [false, false], isChild: true).suggestion?.triage == .verstorben)
    }

    @Test func mstartChildUnremarkableWalkingIsSK3AndBackFollowsPath() throws {
        // Atmung, AF, Puls, AVPU ja; Stridor, Blutung nein; gehfähig ja
        var session = run(.mstart, [true, true, true, true, false, false, true], isChild: true)
        #expect(session.suggestion?.triage == .sk3)
        session.back()
        #expect(session.current?.id == "walking")
        session.answer(false)
        #expect(session.suggestion?.triage == .sk2)
        // Bis zur ersten Frage zurück: der Sprung wird mit zurückgenommen.
        for _ in 0..<7 { session.back() }
        #expect(session.answers.isEmpty)
        #expect(session.current?.id == "breathing")
        session.answer(false)
        #expect(session.current?.id == "apneaPulse")
    }

    @Test func adultSessionIsUnchangedForChildFlagOff() {
        #expect(TriageSession(algorithm: .mstart).questions.map(\.id)
            == ["breathing", "rate", "pulse", "commands", "stridor", "bleeding", "walking"])
        #expect(TriageSession(algorithm: .mstart).methodName == "mSTaRT")
    }

    /// Jeder mögliche Antwortpfad endet mit einem Vorschlag, ohne Schleife.
    @Test func everyAnswerPathEndsWithASuggestion() {
        for algorithm in TriageAlgorithm.allCases {
            for isChild in [false, true] {
                var open = [TriageSession(algorithm: algorithm, isChild: isChild)]
                var finished = 0
                while let session = open.popLast() {
                    if session.suggestion != nil { finished += 1; continue }
                    #expect(session.current != nil, "\(algorithm) Kind=\(isChild): Pfad ohne Ergebnis")
                    #expect(session.answers.count <= session.questions.count)
                    guard session.current != nil, session.answers.count <= session.questions.count else { continue }
                    for answer in [false, true] {
                        var next = session
                        next.answer(answer)
                        open.append(next)
                    }
                }
                #expect(finished > 1)
            }
        }
    }

    @Test func childTriageIsChosenByAgeOrFlag() {
        let now = Fixture.start
        var patient = Patient(missionID: MissionID(), metadata: .new(by: Fixture.author, at: now), number: 1)
        #expect(!TriageGuide.usesChildTriage(patient, at: now))
        patient.isChild = true
        #expect(TriageGuide.usesChildTriage(patient, at: now))
        patient.estimatedAge = 14
        #expect(!TriageGuide.usesChildTriage(patient, at: now))
        patient.estimatedAge = 6
        patient.isChild = false
        #expect(TriageGuide.usesChildTriage(patient, at: now))
    }

    // MARK: Schritt 156 – Bildschirm bleibt an

    @Test func screenAwakePolicy() throws {
        #expect(ScreenAwakePolicy.keepsAwake(enabled: true, missionClosed: false, batteryLevel: 0.8, isCharging: false))
        #expect(!ScreenAwakePolicy.keepsAwake(enabled: false, missionClosed: false, batteryLevel: 0.8, isCharging: false))
        #expect(!ScreenAwakePolicy.keepsAwake(enabled: true, missionClosed: true, batteryLevel: 0.8, isCharging: true))
        #expect(!ScreenAwakePolicy.keepsAwake(enabled: true, missionClosed: false, batteryLevel: 0.1, isCharging: false))
        #expect(ScreenAwakePolicy.keepsAwake(enabled: true, missionClosed: false, batteryLevel: 0.1, isCharging: true))
        #expect(ScreenAwakePolicy.keepsAwake(enabled: true, missionClosed: false, batteryLevel: nil, isCharging: false))

        #expect(AppSettings().keepsScreenAwake)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.keepsScreenAwake)
        var off = AppSettings()
        off.keepsScreenAwake = false
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(off)).keepsScreenAwake == false)
    }
}
