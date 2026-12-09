import Foundation

/// Schritt 157 (I-141): Sichtschutz im App-Umschalter und bei Bildschirmfotos.
///
/// - Im App-Umschalter erscheint statt des Inhalts ein neutrales Bild, sobald die
///   Einstellung an ist (das System fotografiert die App beim Verlassen).
/// - Nach einem Bildschirmfoto im offenen Einsatz erscheint ein Hinweis, wenn dort
///   Personendaten zu sehen sein können (Name oder Geburtsdatum erfasst, Einsatz nicht
///   anonymisiert). Das Foto selbst kann die App nicht verhindern.
public enum PrivacyShieldPolicy {
    /// Inhalt im App-Umschalter verdecken.
    public static func coversAppSwitcher(enabled: Bool) -> Bool {
        enabled
    }

    /// Hinweis nach einem Bildschirmfoto im Einsatz.
    public static func warnsAfterScreenshot(enabled: Bool, missionAnonymized: Bool, patients: [Patient]) -> Bool {
        guard enabled, !missionAnonymized else { return false }
        return patients.contains(where: hasPersonalData)
    }

    /// Name oder Geburtsdatum erfasst.
    public static func hasPersonalData(_ patient: Patient) -> Bool {
        let name = patient.firstName + patient.lastName
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || patient.birthDate != nil
    }
}
