import Foundation
import ELRDDomain

// MARK: - Gefahrgut (Schritt 168, I-246, E150)

/// Hält ein Gefahrgut fest: Tagebucheintrag, auf Wunsch Gefahren- und Absperrbereich als
/// Kreise auf der Lagekarte und eine Zeile in den Gefahren der Lagemeldung – ein Schritt.
public struct RecordHazmat: MissionCommand {
    public let assessment: HazmatAssessment
    /// Mittelpunkt der Kreise (Austrittsstelle); `nil` = keine Kreise.
    public let center: GeoCoordinate?
    public let addsToHazards: Bool

    /// Farben der Kreise: Gefahrenbereich rot, Absperrbereich orange.
    public static let dangerZoneColor = MapObject.defaultColor
    public static let cordonColor = RGBColor(hex: 0xEF6C00)

    public init(_ assessment: HazmatAssessment, center: GeoCoordinate?, addsToHazards: Bool = true) {
        self.assessment = assessment
        self.center = center
        self.addsToHazards = addsToHazards
    }

    @discardableResult
    public func execute(_ draft: inout MissionDraft) throws -> JournalEntry {
        let label = assessment.unNumber.map { HazmatSubstance.unText($0) } ?? assessment.hazardNumber.map { "Gefahrnummer \($0)" } ?? "Gefahrgut"
        if let center {
            // Erst der große Kreis, damit der kleine darüber liegt.
            _ = try AddMapObject(
                shape: .circle(center: center, radiusMeters: Double(assessment.cordonMeters)),
                title: "Absperrbereich \(label) (Vorschlag)",
                color: Self.cordonColor
            ).execute(&draft)
            _ = try AddMapObject(
                shape: .circle(center: center, radiusMeters: Double(assessment.dangerZoneMeters)),
                title: "Gefahrenbereich \(label) (Vorschlag)",
                color: Self.dangerZoneColor
            ).execute(&draft)
        }
        if addsToHazards {
            let line = assessment.hazardLine
            let current = draft.mission.hazards ?? ""
            if !current.contains(line) {
                _ = try draft.updateMission { mission in
                    mission.hazards = current.isEmpty ? line : current + "\n" + line
                }
            }
        }
        let entry = try draft.addJournalEntry(text: assessment.journalText, origin: .manual)
        draft.log(.journal, "Gefahrgut erfasst: \(assessment.title)", subject: .journalEntry(entry.id))
        return entry
    }
}
