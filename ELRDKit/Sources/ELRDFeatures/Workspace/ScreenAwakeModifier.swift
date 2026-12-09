import SwiftUI
import UIKit
import ELRDDomain

/// Schritt 156: Hält den Bildschirm im laufenden Einsatz an (`isIdleTimerDisabled`),
/// solange die Einstellung an ist und der Akku reicht (`ScreenAwakePolicy`).
/// Beim Verlassen des Einsatzes gilt wieder die normale automatische Sperre.
struct ScreenAwakeModifier: ViewModifier {
    let enabled: Bool
    let missionClosed: Bool

    @State private var battery = BatterySnapshot(level: nil, isCharging: false)

    func body(content: Content) -> some View {
        content
            .onAppear {
                UIDevice.current.isBatteryMonitoringEnabled = true
                battery = .current
                apply()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .onChange(of: enabled) { apply() }
            .onChange(of: missionClosed) { apply() }
            .onChange(of: battery) { apply() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
                battery = .current
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
                battery = .current
            }
    }

    private func apply() {
        UIApplication.shared.isIdleTimerDisabled = ScreenAwakePolicy.keepsAwake(
            enabled: enabled,
            missionClosed: missionClosed,
            batteryLevel: battery.level,
            isCharging: battery.isCharging
        )
    }
}

/// Ladestand und Ladezustand des Geräts.
private struct BatterySnapshot: Equatable {
    var level: Double?
    var isCharging: Bool

    @MainActor static var current: BatterySnapshot {
        let device = UIDevice.current
        // −1 = unbekannt (Simulator oder Überwachung aus).
        let level = device.batteryLevel < 0 ? nil : Double(device.batteryLevel)
        let charging = device.batteryState == .charging || device.batteryState == .full
        return BatterySnapshot(level: level, isCharging: charging)
    }
}

extension View {
    /// Bildschirm im laufenden Einsatz anlassen (Schritt 156).
    func keepsScreenAwake(enabled: Bool, missionClosed: Bool) -> some View {
        modifier(ScreenAwakeModifier(enabled: enabled, missionClosed: missionClosed))
    }
}
