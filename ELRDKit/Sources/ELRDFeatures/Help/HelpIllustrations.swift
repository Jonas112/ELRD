import SwiftUI

// MARK: - Bildtafel und Gesten-Bilder der Kurzhilfe (Schritt 171)

/// Zeichnet eine `HelpScene` mit nummerierten Markierungen. Tipp auf eine Markierung
/// hebt sie und die zugehörige Erklärung hervor.
struct HelpSceneView: View {
    let scene: HelpScene
    let parts: [HelpPart]
    let tint: Color
    @Binding var highlighted: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                ForEach(Array(scene.elements.enumerated()), id: \.offset) { _, element in
                    elementView(element, in: size)
                }
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    HelpMarker(number: index + 1, tint: tint, isHighlighted: highlighted == index, diameter: markerDiameter(size))
                        .position(x: part.marker.x * size.width, y: part.marker.y * size.height)
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .snappy) { highlighted = highlighted == index ? nil : index }
                        }
                        .accessibilityHidden(true)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .aspectRatio(scene.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
                .strokeBorder(Surface.separator, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schematische Ansicht des Bildschirms mit \(parts.count) nummerierten Markierungen; die Erklärungen stehen daneben.")
    }

    private func markerDiameter(_ size: CGSize) -> CGFloat {
        min(max(size.width * 0.04, 22), 32)
    }

    @ViewBuilder
    private func elementView(_ element: HelpSceneElement, in size: CGSize) -> some View {
        switch element {
        case let .box(rect, color, radius):
            RoundedRectangle(cornerRadius: radius * size.width, style: .continuous)
                .fill(color.color)
                .frame(width: rect.width * size.width, height: rect.height * size.height)
                .offset(x: rect.minX * size.width, y: rect.minY * size.height)
        case let .outline(rect, color, circle):
            Group {
                if circle {
                    Ellipse()
                        .fill(color.color.opacity(0.15))
                        .overlay(Ellipse().strokeBorder(color.color, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                } else {
                    RoundedRectangle(cornerRadius: 0.02 * size.width, style: .continuous)
                        .strokeBorder(color.color, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
            }
            .frame(width: rect.width * size.width, height: rect.height * size.height)
            .offset(x: rect.minX * size.width, y: rect.minY * size.height)
        case let .symbol(name, center, symbolSize, color):
            Image(systemName: name)
                .font(.system(size: max(symbolSize * size.width, 7), weight: .semibold))
                .foregroundStyle(color.color)
                .position(x: center.x * size.width, y: center.y * size.height)
        case let .lines(rect, count):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<max(count, 1), id: \.self) { index in
                    Capsule()
                        .fill(HelpSceneColor.line.color)
                        .frame(width: rect.width * size.width * (index == 0 ? 1 : 0.7), height: max(rect.height * size.height / CGFloat(max(count, 1)) * 0.45, 2))
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: rect.width * size.width, height: rect.height * size.height, alignment: .leading)
            .offset(x: rect.minX * size.width, y: rect.minY * size.height)
        case let .label(text, center, labelSize, color):
            Text(text)
                .font(.system(size: max(labelSize * size.width, 6), weight: .heavy))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(color == .card ? Color.white : color.color)
                .position(x: center.x * size.width, y: center.y * size.height)
        case let .stroke(points, color, width):
            Path { path in
                guard let first = points.first else { return }
                path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
                for point in points.dropFirst() {
                    path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
                }
            }
            .stroke(color.color, style: StrokeStyle(lineWidth: max(width * size.width, 1.5), lineCap: .round, lineJoin: .round))
        }
    }
}

/// Nummerierte Markierung auf der Bildtafel bzw. vor der Erklärung.
struct HelpMarker: View {
    let number: Int
    let tint: Color
    let isHighlighted: Bool
    var diameter: CGFloat = 28

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulses = false

    var body: some View {
        ZStack {
            if isHighlighted {
                Circle()
                    .stroke(tint.opacity(0.6), lineWidth: 3)
                    .frame(width: diameter * 1.9, height: diameter * 1.9)
                    .scaleEffect(pulses ? 1.15 : 0.85)
                    .opacity(pulses ? 0 : 1)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { pulses = true }
                    }
                    .onDisappear { pulses = false }
            }
            Circle()
                .fill(tint)
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .frame(width: diameter, height: diameter)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            Text("\(number)")
                .font(.system(size: diameter * 0.52, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .scaleEffect(isHighlighted ? 1.25 : 1)
        .frame(width: diameter * 2, height: diameter * 2)
        .contentShape(Circle())
    }
}

/// Bewegtes Bild einer Geste (bei „Bewegung reduzieren“ ruhend).
struct HelpGestureAnimation: View {
    let kind: HelpGesture.Kind
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(tint.opacity(0.12))
            if reduceMotion {
                still
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    let period = kind == .longPress ? 2.2 : 1.6
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    animated(phase: phase)
                }
            }
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }

    /// Ruhendes Bild: Hand mit Andeutung der Bewegung.
    @ViewBuilder private var still: some View {
        ZStack {
            switch kind {
            case .tap:
                Circle().stroke(tint.opacity(0.5), lineWidth: 2).frame(width: 34, height: 34).offset(x: -6, y: -14)
            case .longPress:
                Circle().trim(from: 0, to: 0.75).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 40, height: 40).offset(x: -8, y: -16)
            case .drag, .swipe:
                Image(systemName: "arrow.right").font(.title3.weight(.bold)).foregroundStyle(tint.opacity(0.6)).offset(y: -26)
            case .twoFingers:
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.title3.weight(.bold)).foregroundStyle(tint.opacity(0.6)).offset(y: -26)
            }
            hand
        }
    }

    private var hand: some View {
        Image(systemName: kind.systemImage)
            .font(.system(size: 40, weight: .regular))
            .foregroundStyle(tint)
            .offset(x: 6, y: 10)
    }

    @ViewBuilder private func animated(phase: Double) -> some View {
        switch kind {
        case .tap:
            // Drücken bei 0,2–0,35, Welle bis 0,8.
            let press = phase > 0.2 && phase < 0.35
            let ripple = max(0, min(1, (phase - 0.25) / 0.55))
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.7 * (1 - ripple)), lineWidth: 3)
                    .frame(width: 14 + 50 * ripple, height: 14 + 50 * ripple)
                    .offset(x: -6, y: -14)
                hand.scaleEffect(press ? 0.88 : 1)
            }
        case .longPress:
            // Ring füllt sich, solange gehalten wird.
            let fill = max(0, min(1, (phase - 0.1) / 0.6))
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.18), lineWidth: 4)
                    .frame(width: 42, height: 42)
                    .offset(x: -8, y: -16)
                Circle()
                    .trim(from: 0, to: fill)
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 42, height: 42)
                    .offset(x: -8, y: -16)
                if fill >= 1 {
                    Image(systemName: "list.bullet.rectangle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                        .offset(x: 26, y: -30)
                }
                hand.scaleEffect(fill > 0 && fill < 1 ? 0.92 : 1)
            }
        case .drag:
            // Halten, dann mit Karte nach rechts ziehen.
            let move = max(0, min(1, (phase - 0.25) / 0.5))
            let x = -22 + 40 * move
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(tint.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 28, height: 20)
                    .offset(x: 18, y: -24)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(tint)
                    .frame(width: 26, height: 18)
                    .offset(x: x, y: -24)
                hand.offset(x: x + 20)
            }
        case .twoFingers:
            // Zwei Punkte gehen auseinander (zoomen).
            let spread = sin(phase * .pi)
            ZStack {
                Circle().fill(tint.opacity(0.5)).frame(width: 12, height: 12).offset(x: -10 - 14 * spread, y: -24 - 8 * spread)
                Circle().fill(tint.opacity(0.5)).frame(width: 12, height: 12).offset(x: 10 + 14 * spread, y: -24 + 8 * spread)
                hand
            }
        case .swipe:
            let move = phase < 0.6 ? phase / 0.6 : 1
            ZStack {
                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint.opacity(1 - move))
                    .offset(x: -10 + 30 * move, y: -28)
                hand.offset(x: -16 + 32 * move).opacity(phase < 0.85 ? 1 : 0)
            }
        }
    }
}
