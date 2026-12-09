import SwiftUI
import CoreLocation
import WeatherKit
import ELRDDomain

// MARK: - Apple Wetter (Schritt 165, I-177, E147)

/// Temperatur am Einsatzort über WeatherKit. Braucht die WeatherKit-Berechtigung der App
/// und Netz; ohne beides liefert der Abruf `nil` (dann gilt die Angabe von Hand).
enum MissionWeatherService {
    /// So oft wird höchstens abgefragt.
    static let interval: Duration = .seconds(30 * 60)

    nonisolated static func temperature(at coordinate: GeoCoordinate) async -> Double? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        do {
            let current = try await WeatherService.shared.weather(for: location, including: .current)
            return current.temperature.converted(to: .celsius).value
        } catch {
            return nil
        }
    }

    /// Quellenangabe, die Apple für angezeigte Wetterdaten verlangt.
    struct Attribution: Sendable, Equatable {
        let lightMark: URL
        let darkMark: URL
        let legalPage: URL
    }

    nonisolated static func attribution() async -> Attribution? {
        guard let attribution = try? await WeatherService.shared.attribution else { return nil }
        return Attribution(lightMark: attribution.combinedMarkLightURL, darkMark: attribution.combinedMarkDarkURL,
                           legalPage: attribution.legalPageURL)
    }
}

/// „ Weather“-Marke mit Link auf die rechtlichen Hinweise – überall, wo die App eine
/// Temperatur von Apple Wetter zeigt.
struct WeatherAttributionView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: MissionWeatherService.Attribution?

    var body: some View {
        HStack(spacing: Spacing.m) {
            if let attribution {
                AsyncImage(url: colorScheme == .dark ? attribution.darkMark : attribution.lightMark) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Text("Apple Wetter").font(.footnote)
                }
                .frame(height: 14)
                .accessibilityLabel("Wetterdaten von Apple Wetter")
                Link("Rechtliche Hinweise", destination: attribution.legalPage)
                    .font(.footnote)
                    .frame(minHeight: TouchTarget.minimum)
            } else {
                Text("Wetterdaten: Apple Wetter").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { attribution = await MissionWeatherService.attribution() }
    }
}
