import Foundation
import Testing
@testable import ELRDDomain

/// Schritt 163 (I-145): Großausdruck der Lagekarte über mehrere Seiten.
@Suite("Großausdruck Lagekarte")
struct MapPosterLayoutTests {
    @Test func a4LandscapeTwoByTwo() {
        let layout = MapPosterLayout(paper: .a4, orientation: .landscape, grid: .two)
        #expect(layout.pageWidth == 297)
        #expect(layout.pageHeight == 210)
        #expect(layout.contentWidth == 277)
        #expect(layout.contentHeight == 174)
        // Zwei Seiten nebeneinander, 12 mm überlappen.
        #expect(layout.posterWidth == 277 + 265)
        #expect(layout.posterHeight == 174 + 162)
        #expect(layout.pageCount == 4)
        #expect(layout.summary == "2 × 2 Seiten A4 quer · ca. 54 × 34 cm")
    }

    @Test func tilesOverlapByGlueAndCoverThePoster() {
        let layout = MapPosterLayout(paper: .a3, orientation: .portrait, grid: .three)
        let tiles = layout.tiles
        #expect(tiles.map(\.label) == ["A1", "A2", "A3", "B1", "B2", "B3", "C1", "C2", "C3"])
        let a1 = tiles[0], a2 = tiles[1], b1 = tiles[3], c3 = tiles[8]
        #expect(a1.x == 0 && a1.y == 0)
        #expect(a1.x + a1.width - a2.x == MapPosterLayout.glue, "rechte Klebefläche = Anfang der Nachbarseite")
        #expect(a1.y + a1.height - b1.y == MapPosterLayout.glue)
        #expect(abs(c3.x + c3.width - layout.posterWidth) < 0.0001, "letzte Spalte endet am Planrand")
        #expect(abs(c3.y + c3.height - layout.posterHeight) < 0.0001)
        #expect(a1.hasGlueRight && a1.hasGlueBottom)
        #expect(!c3.hasGlueRight && !c3.hasGlueBottom)
        #expect(tiles[2].hasGlueBottom && !tiles[2].hasGlueRight)
    }

    /// Schritt 169: Spalten und Zeilen frei, je 1 bis 5.
    @Test func freeGridWithColumnsAndRows() {
        let layout = MapPosterLayout(paper: .a4, orientation: .landscape, grid: .init(columns: 4, rows: 2))
        #expect(layout.pageCount == 8)
        #expect(layout.posterWidth == 3 * 265 + 277)
        #expect(layout.posterHeight == 174 + 162)
        #expect(layout.tiles.map(\.label) == ["A1", "A2", "A3", "A4", "B1", "B2", "B3", "B4"])
        #expect(layout.tiles[3].hasGlueBottom && !layout.tiles[3].hasGlueRight)
        #expect(layout.summary.hasPrefix("4 × 2 Seiten A4 quer"))
        #expect(MapPosterLayout(grid: .init(columns: 1, rows: 1)).summary.hasPrefix("1 Seite A4"))
        #expect(MapPosterLayout.Grid(columns: 9, rows: 0) == MapPosterLayout.Grid(columns: 5, rows: 1), "auf 1–5 begrenzt")
        #expect(MapPosterLayout(grid: .init(columns: 5, rows: 5)).tiles.last?.label == "E5")
    }

    @Test func coveringKeepsVisibleAreaAndMatchesAspect() {
        let layout = MapPosterLayout(paper: .a4, orientation: .landscape, grid: .two)
        let wide = layout.covering(width: 1000, height: 100)
        #expect(wide.width == 1000)
        #expect(abs(wide.width / wide.height - layout.aspectRatio) < 0.0001)
        let tall = layout.covering(width: 100, height: 1000)
        #expect(tall.height == 1000)
        #expect(tall.width >= 100)
        #expect(abs(tall.width / tall.height - layout.aspectRatio) < 0.0001)
    }

    @Test func scale() {
        let layout = MapPosterLayout(paper: .a4, orientation: .landscape, grid: .two)
        // 1355 m über 542 mm → 1 : 2500.
        let denominator = layout.scaleDenominator(metersAcross: 1355)
        #expect(abs(denominator - 2500) < 0.001)
        #expect(MapPosterLayout.scaleText(denominator) == "1 : 2.500")
        #expect(MapPosterLayout.scaleText(2437) == "1 : 2.400")
        #expect(MapPosterLayout.scaleText(18_640) == "1 : 19.000")

        let bar = MapPosterLayout.scaleBar(denominator: 2500)
        #expect(bar.meters == 100)
        #expect(abs(bar.millimeters - 40) < 0.0001)
        let longer = MapPosterLayout.scaleBar(denominator: 30_000)
        #expect(longer.meters == 1000, "40 mm wären 1,2 km – gerundet 1 km")
        #expect(MapPosterLayout.distanceText(longer.meters) == "1 km")
        #expect(MapPosterLayout.distanceText(200) == "200 m")
    }
}
