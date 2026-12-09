import Foundation

/// Übergabe eines Patienten an einen anderen Abschnitt, die der annehmende
/// Abschnitt bestätigen muss (Schritt 160, I-132, E140). Bis zur Annahme bleibt
/// der Patient im abgebenden Abschnitt und gilt als „unterwegs“.
public struct PatientHandover: Codable, Hashable, Sendable {
    /// Abgebender Abschnitt (`nil` = ohne Abschnitt).
    public var fromSectionID: SectionID?
    /// Annehmender Abschnitt.
    public var toSectionID: SectionID
    public var startedAt: Date
    public var startedBy: UserID?

    public init(from fromSectionID: SectionID?, to toSectionID: SectionID, startedAt: Date, startedBy: UserID?) {
        self.fromSectionID = fromSectionID
        self.toSectionID = toSectionID
        self.startedAt = startedAt
        self.startedBy = startedBy
    }

    /// Minuten seit Beginn der Übergabe.
    public func minutesWaiting(now: Date) -> Int {
        max(0, Int(now.timeIntervalSince(startedAt) / 60))
    }
}

public extension Mission {
    /// Teilnehmer, die für einen Abschnitt annehmen (eigener Abschnitt, nicht nur lesend).
    func receivers(of section: SectionID) -> [MissionParticipant] {
        (participants ?? []).filter { $0.sectionID == section && $0.permission != .readOnly }
    }

    /// Muss die Verlegung in `section` vom dortigen Abschnitt angenommen werden?
    /// Nur im geteilten Einsatz, wenn der Abschnitt einen eigenen Teilnehmer hat –
    /// und nicht, wenn die handelnde Person selbst zu diesem Abschnitt gehört.
    func requiresHandoverAcceptance(to section: SectionID?, by userID: UserID?) -> Bool {
        guard let section else { return false }
        let receivers = receivers(of: section)
        guard !receivers.isEmpty else { return false }
        return !receivers.contains { $0.userID == userID }
    }

    /// Darf die Person eine Übergabe an `section` annehmen? Teilnehmer dieses
    /// Abschnitts und die Einsatzleitung (z. B. wenn das Gerät dort ausfällt).
    func canAcceptHandover(to section: SectionID, by userID: UserID?) -> Bool {
        guard let userID else { return true }
        if commanderID == userID { return true }
        return receivers(of: section).contains { $0.userID == userID }
    }
}
