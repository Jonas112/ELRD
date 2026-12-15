import Foundation

/// Großausdruck der Lagekarte über mehrere Seiten (Schritt 163, I-145, E145).
///
/// Reine Rechnung in Millimetern: Seitengröße, Kartenfläche je Seite, Klebefläche
/// zum Nachbarn, Gesamtgröße, Seitenkennung („A1“ oben links, Buchstabe = Zeile,
/// Zahl = Spalte) und Maßstab. Gezeichnet wird in `ELRDFeatures`.
public struct MapPosterLayout: Hashable, Sendable {
    public enum Paper: String, CaseIterable, Hashable, Sendable, Identifiable {
        case a4, a3

        public var id: String { rawValue }
        public var title: String { rawValue.uppercased() }

        /// Hochformat in mm.
        var portraitSize: (width: Double, height: Double) {
            switch self {
            case .a4: (210, 297)
            case .a3: (297, 420)
            }
        }
    }

    public enum Orientation: String, CaseIterable, Hashable, Sendable, Identifiable {
        case landscape, portrait

        public var id: String { rawValue }
        public var title: String { self == .landscape ? "quer" : "hoch" }
    }

    /// Seiten nebeneinander (Spalten) und untereinander (Zeilen), je 1 bis 5.
    public struct Grid: Hashable, Sendable, Identifiable {
        public let columns: Int
        public let rows: Int

        /// Größte Zahl je Richtung (25 Seiten, Zeilen A–E).
        public static let maximum = 5

        public init(columns: Int, rows: Int) {
            self.columns = min(max(columns, 1), Self.maximum)
            self.rows = min(max(rows, 1), Self.maximum)
        }

        public static let two = Grid(columns: 2, rows: 2)
        public static let three = Grid(columns: 3, rows: 3)

        public var id: String { "\(columns)x\(rows)" }
        /// „3 × 2“ = 3 Seiten breit, 2 hoch.
        public var title: String { "\(columns) × \(rows)" }
        public var pageCount: Int { columns * rows }
    }

    /// Ausschnitt einer Seite im Gesamtbild (mm, Ursprung oben links).
    public struct Tile: Hashable, Sendable, Identifiable {
        public let row: Int
        public let column: Int
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double
        /// Rechts bzw. unten liegt eine Klebefläche (nicht in letzter Spalte/Zeile).
        public let hasGlueRight: Bool
        public let hasGlueBottom: Bool

        public var id: String { label }
        /// „A1“ oben links, „B3“ = zweite Zeile, dritte Spalte.
        public var label: String { MapPosterLayout.label(row: row, column: column) }
    }

    public var paper: Paper
    public var orientation: Orientation
    public var grid: Grid

    public init(paper: Paper = .a4, orientation: Orientation = .landscape, grid: Grid = .two) {
        self.paper = paper
        self.orientation = orientation
        self.grid = grid
    }

    // MARK: Maße (mm)

    /// Ränder: oben Seitenkennung, unten Maßstab und Nordpfeil.
    public static let marginTop: Double = 16
    public static let marginBottom: Double = 20
    public static let marginSide: Double = 10
    /// Breite der Klebefläche: so viel Karte zeigen zwei Nachbarseiten doppelt.
    public static let glue: Double = 12

    public var pageWidth: Double {
        let size = paper.portraitSize
        return orientation == .portrait ? size.width : size.height
    }

    public var pageHeight: Double {
        let size = paper.portraitSize
        return orientation == .portrait ? size.height : size.width
    }

    /// Kartenfläche einer Seite (einschließlich Klebefläche).
    public var contentWidth: Double { pageWidth - 2 * Self.marginSide }
    public var contentHeight: Double { pageHeight - Self.marginTop - Self.marginBottom }

    /// Gesamtgröße des zusammengeklebten Plans.
    public var posterWidth: Double { Double(grid.columns - 1) * (contentWidth - Self.glue) + contentWidth }
    public var posterHeight: Double { Double(grid.rows - 1) * (contentHeight - Self.glue) + contentHeight }
    public var aspectRatio: Double { posterWidth / posterHeight }

    public var pageCount: Int { grid.pageCount }

    /// Seiten zeilenweise von oben links.
    public var tiles: [Tile] {
        let columns = grid.columns, rows = grid.rows
        return (0..<rows).flatMap { row in
            (0..<columns).map { column in
                Tile(
                    row: row,
                    column: column,
                    x: Double(column) * (contentWidth - Self.glue),
                    y: Double(row) * (contentHeight - Self.glue),
                    width: contentWidth,
                    height: contentHeight,
                    hasGlueRight: column < columns - 1,
                    hasGlueBottom: row < rows - 1
                )
            }
        }
    }

    public static func label(row: Int, column: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let letter = letters.indices.contains(row) ? String(letters[row]) : "?"
        return "\(letter)\(column + 1)"
    }

    /// Kurzbeschreibung, z. B. „2 × 2 Seiten A4 quer · ca. 52 × 35 cm“.
    public var summary: String {
        let width = Int((posterWidth / 10).rounded())
        let height = Int((posterHeight / 10).rounded())
        let pages = grid.pageCount == 1 ? "1 Seite" : "\(grid.title) Seiten"
        return "\(pages) \(paper.title) \(orientation.title) · ca. \(width) × \(height) cm"
    }

    // MARK: Ausschnitt und Maßstab

    /// Vergrößert einen Ausschnitt (Breite × Höhe in beliebiger Einheit) um die Mitte,
    /// bis er das Seitenverhältnis des Plans hat – alles Sichtbare bleibt drauf.
    public func covering(width: Double, height: Double) -> (width: Double, height: Double) {
        guard width > 0, height > 0 else { return (width, height) }
        if width / height < aspectRatio {
            return (height * aspectRatio, height)
        }
        return (width, width / aspectRatio)
    }

    /// Maßstabszahl (1 : n) bei Druck in Originalgröße, wenn die Planbreite
    /// `metersAcross` Meter abbildet.
    public func scaleDenominator(metersAcross: Double) -> Double {
        metersAcross * 1000 / posterWidth
    }

    /// Gerundet für die Anzeige auf zwei gültige Stellen, z. B. „1 : 2.500“.
    public static func scaleText(_ denominator: Double) -> String {
        guard denominator.isFinite, denominator >= 1 else { return "–" }
        let magnitude = pow(10, floor(log10(denominator)) - 1)
        let rounded = Int((denominator / magnitude).rounded() * magnitude)
        return "1 : \(rounded.formatted(.number.grouping(.automatic).locale(Locale(identifier: "de_DE"))))"
    }

    /// Länge der Maßstabsleiste: runde Meterzahl (1, 2, 5 × 10ⁿ), höchstens
    /// `maximumMillimeters` lang. Gibt Meter und Länge in mm zurück.
    public static func scaleBar(denominator: Double, maximumMillimeters: Double = 40) -> (meters: Double, millimeters: Double) {
        guard denominator.isFinite, denominator > 0 else { return (0, 0) }
        let maximumMeters = maximumMillimeters * denominator / 1000
        let exponent = floor(log10(maximumMeters))
        let base = pow(10, exponent)
        let meters = [5, 2, 1].map { Double($0) * base }.first { $0 <= maximumMeters } ?? base
        return (meters, meters * 1000 / denominator)
    }

    /// „500 m“ bzw. „2 km“.
    public static func distanceText(_ meters: Double) -> String {
        meters >= 1000 ? "\((meters / 1000).formatted(.number.locale(Locale(identifier: "de_DE")))) km" : "\(Int(meters)) m"
    }
}
