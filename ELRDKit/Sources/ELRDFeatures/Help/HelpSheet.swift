import SwiftUI
import UIKit

// MARK: - Kurzhilfe (Schritt 171, I-275)

/// Blatt „Hilfe“: Bildtafel mit Erklärungen, Abläufe, Gesten, Tastatur, Tipps und
/// passende Lernpfad-Schritte. Oben lässt sich das Thema wechseln.
struct HelpSheet: View {
    let topics: [HelpTopic]
    /// Im Lernpfad-Einsatz: zum Bereich eines Schritts wechseln.
    var onGoToSection: ((WorkspaceSection) -> Void)?
    /// In der Einsatzliste: Lernpfad starten.
    var onStartTutorial: (() -> Void)?

    @State private var topic: HelpTopic
    @State private var highlighted: Int?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(topic: HelpTopic, topics: [HelpTopic], onGoToSection: ((WorkspaceSection) -> Void)? = nil, onStartTutorial: (() -> Void)? = nil) {
        self.topics = topics
        self.onGoToSection = onGoToSection
        self.onStartTutorial = onStartTutorial
        _topic = State(initialValue: topic)
    }

    private var page: HelpPage { topic.content }
    private var isWide: Bool { sizeClass == .regular }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xxl) {
                        if topics.count > 1 { topicPicker.id("top") } else { Color.clear.frame(height: 0).id("top") }
                        hero
                        glanceSection
                        tasksSection
                        if !page.gestures.isEmpty { gesturesSection }
                        if !page.shortcuts.isEmpty, UIDevice.current.userInterfaceIdiom == .pad { shortcutsSection }
                        if !page.tips.isEmpty { tipsSection }
                        if !tutorialSteps.isEmpty || onStartTutorial != nil { tutorialSection }
                    }
                    .padding(.horizontal, isWide ? Spacing.xxl : Spacing.l)
                    .padding(.vertical, Spacing.l)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: topic) {
                    highlighted = nil
                    withAnimation(reduceMotion ? nil : .snappy) { scroller.scrollTo("top", anchor: .top) }
                }
            }
            .background(Surface.canvas)
            .navigationTitle("Hilfe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    // MARK: Themen

    private var topicPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.s) {
                ForEach(topics) { item in
                    let itemPage = item.content
                    let selected = item == topic
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { topic = item }
                    } label: {
                        Label(itemPage.title, systemImage: itemPage.systemImage)
                            .font(.subheadline.weight(selected ? .bold : .semibold))
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .padding(.horizontal, Spacing.m)
                            .frame(minHeight: TouchTarget.minimum)
                            .background(selected ? itemPage.tint : Surface.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color.clear : Surface.separator, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, Spacing.xxs)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Themen")
    }

    // MARK: Kopf

    private var hero: some View {
        HStack(alignment: .top, spacing: Spacing.l) {
            Image(systemName: page.systemImage)
                .font(.system(size: isWide ? 34 : 28, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: isWide ? 72 : 60, height: isWide ? 72 : 60)
                .background(page.tint.gradient, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(page.title)
                    .font((isWide ? Font.largeTitle : Font.title).weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Text(page.summary)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(isWide ? Spacing.xl : Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.hero, style: .continuous)
                .fill(LinearGradient(colors: [page.tint.opacity(0.2), page.tint.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    // MARK: Auf einen Blick

    private var glanceSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("Auf einen Blick", systemImage: "eye", detail: "Tippe auf eine Nummer im Bild oder in der Liste.")
            if isWide {
                HStack(alignment: .top, spacing: Spacing.xl) {
                    HelpSceneView(scene: page.scene, parts: page.parts, tint: page.tint, highlighted: $highlighted)
                        .frame(maxWidth: 560)
                    legend
                }
            } else {
                HelpSceneView(scene: page.scene, parts: page.parts, tint: page.tint, highlighted: $highlighted)
                legend
            }
        }
        .id(topic)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(Array(page.parts.enumerated()), id: \.offset) { index, part in
                let selected = highlighted == index
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { highlighted = selected ? nil : index }
                } label: {
                    HStack(alignment: .top, spacing: Spacing.m) {
                        HelpMarker(number: index + 1, tint: page.tint, isHighlighted: false, diameter: 26)
                            .frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(part.title).font(.headline).foregroundStyle(.primary)
                            Text(part.text)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? page.tint.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(index + 1). \(part.title)")
                .accessibilityValue(part.text)
                .accessibilityHint("Hebt die Stelle im Bild hervor")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: So geht's

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("So geht's", systemImage: "list.number", detail: nil)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Spacing.l, alignment: .top)], alignment: .leading, spacing: Spacing.l) {
                ForEach(page.tasks) { task in
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        Label(task.title, systemImage: task.systemImage)
                            .font(.headline)
                            .foregroundStyle(page.tint)
                        ForEach(Array(task.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                                Text("\(index + 1)")
                                    .font(.caption.weight(.heavy))
                                    .monospacedDigit()
                                    .foregroundStyle(page.tint)
                                    .frame(width: 22, height: 22)
                                    .background(page.tint.opacity(0.14), in: Circle())
                                Text(step)
                                    .font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Surface.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                }
            }
        }
    }

    // MARK: Gesten

    private var gesturesSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("Gesten", systemImage: "hand.tap", detail: nil)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Spacing.l, alignment: .top)], alignment: .leading, spacing: Spacing.l) {
                ForEach(page.gestures) { gesture in
                    HStack(spacing: Spacing.l) {
                        HelpGestureAnimation(kind: gesture.kind, tint: page.tint)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(gesture.kind.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(page.tint)
                                .textCase(.uppercase)
                            Text(gesture.target).font(.headline)
                            Text(gesture.text)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Surface.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Tastatur

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("Mit Tastatur", systemImage: "keyboard", detail: "⌘ gedrückt halten zeigt alle Kürzel.")
            FlowLayout(spacing: Spacing.m) {
                ForEach(page.shortcuts) { shortcut in
                    HStack(spacing: Spacing.s) {
                        Text(shortcut.keys)
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .padding(.horizontal, Spacing.s)
                            .frame(minHeight: 30)
                            .background(Surface.elevated, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
                                    .strokeBorder(Surface.separator, lineWidth: 1)
                            }
                        Text(shortcut.text).font(.subheadline)
                    }
                    .padding(.trailing, Spacing.s)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Gut zu wissen

    private var tipsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("Gut zu wissen", systemImage: "lightbulb", detail: nil)
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(page.tips, id: \.self) { tip in
                    HStack(alignment: .top, spacing: Spacing.m) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(.yellow)
                            .font(.headline)
                            .accessibilityHidden(true)
                        Text(tip)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
    }

    // MARK: Lernpfad

    private var tutorialSteps: [TutorialStep] {
        page.tutorialSteps.compactMap { id in TutorialStep.all.first { $0.id == id } }
    }

    private var tutorialSection: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            sectionTitle("Im Lernpfad üben", systemImage: "graduationcap", detail: nil)
            VStack(alignment: .leading, spacing: Spacing.m) {
                ForEach(tutorialSteps) { step in
                    HStack(alignment: .top, spacing: Spacing.m) {
                        Text("\(step.id)")
                            .font(.subheadline.weight(.heavy))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Color.purple, in: Circle())
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text(step.title).font(.headline)
                            Text(step.explanation)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: Spacing.s)
                        if let onGoToSection {
                            Button {
                                dismiss()
                                onGoToSection(step.section)
                            } label: {
                                Label("Hinführen", systemImage: step.section.systemImage)
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, Spacing.m)
                                    .frame(minHeight: TouchTarget.minimum)
                            }
                            .buttonStyle(SecondaryActionStyle())
                            .accessibilityLabel("Hinführen zu \(step.section.title)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
                if let onStartTutorial {
                    Button {
                        dismiss()
                        onStartTutorial()
                    } label: {
                        Label("Lernpfad starten", systemImage: "graduationcap.fill")
                            .font(.headline)
                            .padding(.horizontal, Spacing.l)
                            .frame(minHeight: TouchTarget.comfortable)
                    }
                    .buttonStyle(PrimaryActionStyle())
                    Text("Legt eine Übung an und führt dich in 10 Schritten durch die App. Sie zählt nicht in die Statistik.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if onGoToSection == nil {
                    Text("Den Lernpfad startest du in der Einsatzliste: „Lernpfad: ELRD in 10 Schritten“.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(Spacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(Color.purple.opacity(0.35), lineWidth: 1)
            }
        }
    }

    // MARK: Bausteine

    private func sectionTitle(_ title: String, systemImage: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Label(title, systemImage: systemImage)
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// „?“ in der Kopfzeile: öffnet die Hilfe zum sichtbaren Bildschirm (⌘?).
struct HelpButton: View {
    var size: CGFloat = TouchTarget.comfortable
    /// Mit Beschriftung „Hilfe“ (breite Lageleiste).
    var showsLabel = false
    var color: Color = Color.primary.opacity(0.8)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if showsLabel {
                    VStack(spacing: 4) {
                        Image(systemName: "questionmark.circle").font(.system(size: 22, weight: .semibold))
                        Text("Hilfe").font(.caption.weight(.semibold))
                    }
                    .frame(width: 64, height: 64)
                } else {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 22, weight: .semibold))
                        .frame(width: size, height: size)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .foregroundStyle(color)
        .keyboardShortcut("?", modifiers: .command)
        .accessibilityLabel("Hilfe")
        .accessibilityHint("Erklärt diesen Bildschirm mit Bild, Abläufen und Gesten")
        .accessibilityInputLabels(["Hilfe", "Fragezeichen", "Erklärung"])
    }
}
