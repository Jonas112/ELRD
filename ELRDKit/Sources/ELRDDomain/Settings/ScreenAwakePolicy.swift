import Foundation

/// Schritt 156: Ob der Bildschirm im Einsatz an bleiben soll (automatische Sperre aus).
///
/// Nur bei eingeschalteter Einstellung und laufendem Einsatz. Ist der Akku knapp und
/// das Gerät hängt nicht am Strom, gilt wieder die normale Sperre, damit das Gerät
/// den Einsatz übersteht.
public enum ScreenAwakePolicy {
    /// Unter diesem Ladestand (0…1) ohne Ladekabel bleibt der Bildschirm nicht mehr an.
    public static let lowBatteryLevel: Double = 0.2

    /// - Parameters:
    ///   - batteryLevel: Ladestand 0…1, `nil` = unbekannt (z. B. Simulator).
    ///   - isCharging: Gerät lädt oder ist voll und am Strom.
    public static func keepsAwake(enabled: Bool, missionClosed: Bool, batteryLevel: Double?, isCharging: Bool) -> Bool {
        guard enabled, !missionClosed else { return false }
        if isCharging { return true }
        guard let batteryLevel else { return true }
        return batteryLevel >= lowBatteryLevel
    }
}
