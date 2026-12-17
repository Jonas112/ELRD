import CoreGraphics
import Testing
@testable import ELRDFeatures

@Suite("Kurzhilfe (Schritt 171)")
@MainActor
struct HelpContentTests {
    @Test func topicFollowsVisibleScreen() {
        #expect(HelpTopic.current(section: .overview, patientOpen: false) == .overview)
        #expect(HelpTopic.current(section: .patients, patientOpen: false) == .patients)
        #expect(HelpTopic.current(section: .patients, patientOpen: true) == .patientDetail)
        #expect(HelpTopic.current(section: .organisation, patientOpen: false) == .organisation)
        #expect(HelpTopic.current(section: .map, patientOpen: false) == .map)
        #expect(HelpTopic.current(section: .journal, patientOpen: false) == .journal)
        // Jeder Bereich hat eine eigene Hilfe.
        let topics = Set(WorkspaceSection.allCases.map { HelpTopic.current(section: $0, patientOpen: false) })
        #expect(topics.count == WorkspaceSection.allCases.count)
    }

    @Test func workspaceTopicsLeaveOutMissionList() {
        #expect(!HelpTopic.workspaceTopics.contains(.missions))
        #expect(Set(HelpTopic.workspaceTopics + [.missions]) == Set(HelpTopic.allCases))
    }

    @Test(arguments: HelpTopic.allCases)
    func pageIsComplete(topic: HelpTopic) {
        let page = topic.content
        #expect(page.topic == topic)
        #expect(!page.title.isEmpty)
        #expect(page.summary.count > 40, "Zusammenfassung zu knapp")
        #expect((3...9).contains(page.parts.count), "3 bis 9 Markierungen, damit die Bildtafel lesbar bleibt")
        #expect(!page.tasks.isEmpty)
        for task in page.tasks {
            #expect(task.steps.count >= 2, "\(task.title): mindestens zwei Schritte")
        }
        #expect(!page.gestures.isEmpty)
        #expect(!page.tips.isEmpty)
        // Keine doppelten Titel (dienen als Kennung in Listen).
        #expect(Set(page.parts.map(\.title)).count == page.parts.count)
        #expect(Set(page.tasks.map(\.title)).count == page.tasks.count)
        #expect(Set(page.gestures.map(\.text)).count == page.gestures.count)
        #expect(Set(page.shortcuts.map(\.keys)).count == page.shortcuts.count)
    }

    @Test(arguments: HelpTopic.allCases)
    func markersAndSceneStayInside(topic: HelpTopic) {
        let page = topic.content
        let unit = 0.0...1.0
        for part in page.parts {
            #expect(unit.contains(Double(part.marker.x)) && unit.contains(Double(part.marker.y)), "\(part.title): Markierung außerhalb")
        }
        for element in page.scene.elements {
            switch element {
            case let .box(rect, _, _), let .outline(rect, _, _), let .lines(rect, _):
                #expect(rect.minX >= -0.001 && rect.minY >= -0.001 && rect.maxX <= 1.001 && rect.maxY <= 1.001, "Fläche \(rect) außerhalb")
                #expect(rect.width > 0 && rect.height > 0, "Fläche \(rect) ohne Größe")
            case let .symbol(_, center, _, _), let .label(_, center, _, _):
                #expect(unit.contains(Double(center.x)) && unit.contains(Double(center.y)))
            case let .stroke(points, _, _):
                #expect(points.count >= 2)
            }
        }
        // Markierungen nicht übereinander.
        for (index, a) in page.parts.enumerated() {
            for b in page.parts.dropFirst(index + 1) {
                let distance = hypot(a.marker.x - b.marker.x, (a.marker.y - b.marker.y) / page.scene.aspectRatio)
                #expect(distance > 0.03, "\(a.title) und \(b.title) liegen übereinander")
            }
        }
    }

    @Test func tutorialStepsExistAndAreAllCovered() {
        let known = Set(TutorialStep.all.map(\.id))
        var covered = Set<Int>()
        for topic in HelpTopic.allCases {
            for id in topic.content.tutorialSteps {
                #expect(known.contains(id), "\(topic): Lernpfad-Schritt \(id) gibt es nicht")
                covered.insert(id)
            }
        }
        #expect(covered == known, "Jeder Lernpfad-Schritt gehört zu einer Hilfeseite")
    }

    @Test func demoScreens() {
        #expect(AppLaunchOptions.DemoScreen.help.opensWorkspaceHelp)
        #expect(AppLaunchOptions.DemoScreen.helpPatient.opensPatient)
        #expect(AppLaunchOptions.DemoScreen.helpMap.initialWorkspaceSection == .map)
        #expect(!AppLaunchOptions.DemoScreen.helpMissions.opensRunningMission)
        #expect(!AppLaunchOptions.DemoScreen.helpMissions.opensWorkspaceHelp)
    }
}
