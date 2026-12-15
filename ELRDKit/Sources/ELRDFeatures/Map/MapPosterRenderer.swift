import Foundation
import MapKit
import UIKit
import ELRDDomain

/// Großausdruck der Lagekarte als PDF (Schritt 163, I-145, E145): je Seite ein
/// eigenes, scharfes Kartenbild (MKMapSnapshotter, Apple Karten) des passenden
/// Teilausschnitts, darüber Abschnitte, Zeichen und Formen als Vektoren; am Rand
/// Seitenkennung, Lageskizze der Seiten, Klebefläche, Maßstab und Nordpfeil.
enum MapPosterRenderer {
    /// Ausschnitt in Kartenpunkten (`MKMapPoint`), als eigener Typ für Hintergrundarbeit.
    struct Area: Hashable, Sendable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        init(_ rect: MKMapRect) {
            x = rect.origin.x
            y = rect.origin.y
            width = rect.size.width
            height = rect.size.height
        }

        var mapRect: MKMapRect { MKMapRect(x: x, y: y, width: width, height: height) }

        /// Breite in Metern (in der Mitte des Ausschnitts gemessen).
        var metersAcross: Double {
            let center = MKMapPoint(x: x + width / 2, y: y + height / 2)
            return width * MKMetersPerMapPointAtLatitude(center.coordinate.latitude)
        }
    }

    struct Request: Sendable {
        let layout: MapPosterLayout
        let area: Area
        let overlays: [SituationSnapshotRenderer.Overlay]
        let title: String
        let createdAt: Date
    }

    /// Millimeter → PDF-Punkte.
    static func points(_ millimeters: Double) -> CGFloat { CGFloat(millimeters * 72 / 25.4) }

    /// Ausschnitt für den Plan: der sichtbare Bereich, um die Mitte auf das
    /// Seitenverhältnis des Plans vergrößert.
    static func area(covering visible: MKMapRect, layout: MapPosterLayout) -> Area {
        let size = layout.covering(width: visible.size.width, height: visible.size.height)
        return Area(MKMapRect(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2,
            width: size.width,
            height: size.height
        ))
    }

    /// Erstellt das PDF. `nil`, wenn MapKit für eine Seite kein Bild liefert.
    @MainActor
    static func render(_ request: Request, progress: @escaping @MainActor (Int) -> Void) async -> Data? {
        let layout = request.layout
        var images: [String: Data] = [:]
        for (index, tile) in layout.tiles.enumerated() {
            progress(index)
            guard let image = await snapshot(tile: tile, request: request) else { return nil }
            images[tile.label] = image
        }
        progress(layout.pageCount)
        let pages = images
        return await Task.detached(priority: .userInitiated) {
            makePDF(request, images: pages)
        }.value
    }

    // MARK: Kartenbilder

    private static func subArea(_ tile: MapPosterLayout.Tile, request: Request) -> Area {
        let layout = request.layout
        let area = request.area
        return Area(MKMapRect(
            x: area.x + tile.x / layout.posterWidth * area.width,
            y: area.y + tile.y / layout.posterHeight * area.height,
            width: tile.width / layout.posterWidth * area.width,
            height: tile.height / layout.posterHeight * area.height
        ))
    }

    @MainActor
    private static func snapshot(tile: MapPosterLayout.Tile, request: Request) async -> Data? {
        let options = MKMapSnapshotter.Options()
        options.mapRect = subArea(tile, request: request).mapRect
        options.size = CGSize(width: points(tile.width), height: points(tile.height))
        options.traitCollection = UITraitCollection { traits in
            // Etwa 180 dpi auf dem Papier.
            traits.displayScale = 2.5
            traits.userInterfaceStyle = .light
        }
        let snapshotter = MKMapSnapshotter(options: options)
        let data: Data? = await withCheckedContinuation { continuation in
            snapshotter.start(with: .global(qos: .userInitiated)) { snapshot, _ in
                continuation.resume(returning: snapshot?.image.jpegData(compressionQuality: 0.85))
            }
        }
        withExtendedLifetime(snapshotter) {}
        return data
    }

    // MARK: PDF

    private static func makePDF(_ request: Request, images: [String: Data]) -> Data {
        let layout = request.layout
        let pageRect = CGRect(x: 0, y: 0, width: points(layout.pageWidth), height: points(layout.pageHeight))
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: request.title,
            kCGPDFContextCreator as String: "ELRD",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        let denominator = layout.scaleDenominator(metersAcross: request.area.metersAcross)
        return renderer.pdfData { context in
            for tile in layout.tiles {
                context.beginPage()
                let cg = context.cgContext
                let content = CGRect(
                    x: points(MapPosterLayout.marginSide),
                    y: points(MapPosterLayout.marginTop),
                    width: points(tile.width),
                    height: points(tile.height)
                )
                drawMap(tile: tile, in: content, request: request, image: images[tile.label], context: cg)
                drawGlue(tile: tile, layout: layout, in: content, context: cg)
                drawCutMarks(tile: tile, in: content, context: cg)
                drawHeader(tile: tile, request: request, page: pageRect, content: content)
                drawFooter(denominator: denominator, page: pageRect, content: content, context: cg)
            }
        }
    }

    private static func drawMap(tile: MapPosterLayout.Tile, in content: CGRect, request: Request, image: Data?, context cg: CGContext) {
        cg.saveGState()
        cg.clip(to: content)
        if let image, let map = UIImage(data: image) {
            map.draw(in: content)
        }
        // Orte linear in Seitenkoordinaten (Mercator wie das Kartenbild).
        let area = subArea(tile, request: request)
        SituationSnapshotRenderer.drawOverlays(request.overlays, in: cg, scale: 0.6) { coordinate in
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
            return CGPoint(
                x: content.minX + (point.x - area.x) / area.width * content.width,
                y: content.minY + (point.y - area.y) / area.height * content.height
            )
        }
        cg.restoreGState()
        cg.setStrokeColor(UIColor.black.cgColor)
        cg.setLineWidth(0.75)
        cg.stroke(content)
    }

    /// Klebefläche rechts bzw. unten: hier wird die Nachbarseite bündig aufgelegt.
    private static func drawGlue(tile: MapPosterLayout.Tile, layout: MapPosterLayout, in content: CGRect, context cg: CGContext) {
        let glue = points(MapPosterLayout.glue)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 7, weight: .bold),
            .foregroundColor: UIColor.black,
        ]
        if tile.hasGlueRight {
            let strip = CGRect(x: content.maxX - glue, y: content.minY, width: glue, height: content.height)
            shade(strip, context: cg)
            dashedLine(from: CGPoint(x: strip.minX, y: strip.minY), to: CGPoint(x: strip.minX, y: strip.maxY), context: cg)
            let neighbour = MapPosterLayout.label(row: tile.row, column: tile.column + 1)
            let text = "Klebefläche – Seite \(neighbour) bis zur Linie auflegen" as NSString
            cg.saveGState()
            cg.translateBy(x: strip.midX + 3, y: strip.midY)
            cg.rotate(by: -.pi / 2)
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
            cg.restoreGState()
        }
        if tile.hasGlueBottom {
            let strip = CGRect(x: content.minX, y: content.maxY - glue, width: content.width, height: glue)
            shade(strip, context: cg)
            dashedLine(from: CGPoint(x: strip.minX, y: strip.minY), to: CGPoint(x: strip.maxX, y: strip.minY), context: cg)
            let neighbour = MapPosterLayout.label(row: tile.row + 1, column: tile.column)
            let text = "Klebefläche – Seite \(neighbour) bis zur Linie auflegen" as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: strip.midX - size.width / 2, y: strip.midY - size.height / 2), withAttributes: attributes)
        }
    }

    /// Schnittmarken links bzw. oben: dort wird der weiße Rand abgeschnitten.
    private static func drawCutMarks(tile: MapPosterLayout.Tile, in content: CGRect, context cg: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 7, weight: .semibold),
            .foregroundColor: UIColor.darkGray,
        ]
        cg.setStrokeColor(UIColor.black.cgColor)
        cg.setLineWidth(0.5)
        let mark = points(4)
        if tile.column > 0 {
            for y in [content.minY, content.maxY] {
                cg.strokeLineSegments(between: [CGPoint(x: content.minX, y: y - mark), CGPoint(x: content.minX, y: y + mark)])
            }
            let text = "✂ hier abschneiden" as NSString
            cg.saveGState()
            cg.translateBy(x: content.minX - 4, y: content.midY)
            cg.rotate(by: -.pi / 2)
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: -size.width / 2, y: -size.height), withAttributes: attributes)
            cg.restoreGState()
        }
        if tile.row > 0 {
            for x in [content.minX, content.maxX] {
                cg.strokeLineSegments(between: [CGPoint(x: x - mark, y: content.minY), CGPoint(x: x + mark, y: content.minY)])
            }
        }
    }

    private static func drawHeader(tile: MapPosterLayout.Tile, request: Request, page: CGRect, content: CGRect) {
        let layout = request.layout
        let title: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11, weight: .heavy), .foregroundColor: UIColor.black]
        let detail: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.darkGray]
        let top = points(4)
        let pageText = "Seite \(tile.label)" as NSString
        pageText.draw(at: CGPoint(x: content.minX, y: top), withAttributes: title)
        let pageWidth = pageText.size(withAttributes: title).width
        let line = "\(request.title) · Zeile \(tile.label.prefix(1)), Spalte \(tile.column + 1) · \(layout.summary) · \(request.createdAt.formatted(date: .numeric, time: .shortened))" as NSString
        line.draw(at: CGPoint(x: content.minX + pageWidth + points(3), y: top + 3), withAttributes: detail)

        // Lageskizze: welche Seite das ist.
        let columns = layout.grid.columns, rows = layout.grid.rows
        let cell = points(2.6)
        let origin = CGPoint(x: content.maxX - CGFloat(columns) * cell, y: top)
        for row in 0..<rows {
            for column in 0..<columns {
                let rect = CGRect(x: origin.x + CGFloat(column) * cell, y: origin.y + CGFloat(row) * cell, width: cell, height: cell)
                (row == tile.row && column == tile.column ? UIColor.black : UIColor.white).setFill()
                UIRectFill(rect)
                UIColor.black.setStroke()
                UIBezierPath(rect: rect).stroke()
            }
        }
    }

    private static func drawFooter(denominator: Double, page: CGRect, content: CGRect, context cg: CGContext) {
        let baseline = content.maxY + points(6)
        let detail: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.black]
        let bold: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8, weight: .bold), .foregroundColor: UIColor.black]

        // Nordpfeil.
        let arrowX = content.minX + points(3)
        let arrow = UIBezierPath()
        arrow.move(to: CGPoint(x: arrowX, y: baseline - points(1)))
        arrow.addLine(to: CGPoint(x: arrowX + points(2), y: baseline + points(6)))
        arrow.addLine(to: CGPoint(x: arrowX, y: baseline + points(4.5)))
        arrow.addLine(to: CGPoint(x: arrowX - points(2), y: baseline + points(6)))
        arrow.close()
        UIColor.black.setFill()
        arrow.fill()
        ("N" as NSString).draw(at: CGPoint(x: arrowX + points(3), y: baseline - points(1)), withAttributes: bold)

        // Maßstabsleiste: zwei Hälften schwarz/weiß.
        let bar = MapPosterLayout.scaleBar(denominator: denominator)
        let barX = content.minX + points(12)
        let barY = baseline + points(2)
        let barWidth = points(bar.millimeters)
        let barHeight = points(1.6)
        UIColor.black.setFill()
        UIRectFill(CGRect(x: barX, y: barY, width: barWidth / 2, height: barHeight))
        UIColor.white.setFill()
        UIRectFill(CGRect(x: barX + barWidth / 2, y: barY, width: barWidth / 2, height: barHeight))
        UIColor.black.setStroke()
        UIBezierPath(rect: CGRect(x: barX, y: barY, width: barWidth, height: barHeight)).stroke()
        ("0" as NSString).draw(at: CGPoint(x: barX - points(0.8), y: barY + barHeight + points(0.5)), withAttributes: detail)
        let end = MapPosterLayout.distanceText(bar.meters) as NSString
        end.draw(at: CGPoint(x: barX + barWidth - end.size(withAttributes: detail).width / 2, y: barY + barHeight + points(0.5)), withAttributes: detail)

        let scale = "Maßstab ca. \(MapPosterLayout.scaleText(denominator)) – nur bei Druck in Originalgröße („Tatsächliche Größe“, nicht „An Seite anpassen“) · Kartendaten: Apple Karten" as NSString
        scale.draw(at: CGPoint(x: barX + barWidth + points(8), y: barY - points(0.5)), withAttributes: detail)
    }

    private static func shade(_ rect: CGRect, context cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(UIColor.white.withAlphaComponent(0.45).cgColor)
        cg.fill(rect)
        cg.restoreGState()
    }

    private static func dashedLine(from start: CGPoint, to end: CGPoint, context cg: CGContext) {
        cg.saveGState()
        cg.setStrokeColor(UIColor.black.cgColor)
        cg.setLineWidth(1)
        cg.setLineDash(phase: 0, lengths: [4, 3])
        cg.strokeLineSegments(between: [start, end])
        cg.restoreGState()
    }
}
