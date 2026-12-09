import SwiftUI
import UIKit
import ELRDDomain

/// Schritt 157 (I-141): Deckblatt statt Patientendaten im App-Umschalter.
///
/// Das System fotografiert die App, wenn sie den Vordergrund verlässt, und zeigt das
/// Bild im App-Umschalter (auch in Vorschauen beim Wechseln). Verliert die Szene den
/// Fokus, legt `PrivacyShieldController` deshalb ein eigenes Fenster über alles –
/// auch über offene Blätter und Hinweisfenster. Zurück im Vordergrund verschwindet es.
/// Systemabfragen (z. B. Kamera-Erlaubnis, Kontrollzentrum) zeigen es kurz dahinter.
struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: Spacing.m) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 64, weight: .regular))
                    .foregroundStyle(.secondary)
                Text("ELRD")
                    .font(.largeTitle.bold())
                Text("Inhalt ausgeblendet")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ELRD, Inhalt ausgeblendet")
    }
}

/// Zeigt bzw. entfernt das Deckblatt-Fenster für eine Szene.
@MainActor
final class PrivacyShieldController {
    private weak var scene: UIWindowScene?
    private var cover: UIWindow?
    private var observers: [ObserverToken] = []

    /// Einstellung „Sichtschutz“; aus → kein Deckblatt.
    var isEnabled = true {
        didSet { if !isEnabled { hide() } }
    }

    func attach(to scene: UIWindowScene) {
        guard scene !== self.scene else { return }
        self.scene = scene
        hide()
        let center = NotificationCenter.default
        observers = [
            ObserverToken(center.addObserver(forName: UIScene.willDeactivateNotification, object: scene, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.show() }
            }),
            ObserverToken(center.addObserver(forName: UIScene.didActivateNotification, object: scene, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hide() }
            }),
        ]
    }

    private func show() {
        guard isEnabled, cover == nil, let scene else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: PrivacyCoverView())
        // Nicht zum Hauptfenster machen: Tastatur und Fokus bleiben, wo sie waren.
        window.isHidden = false
        cover = window
    }

    private func hide() {
        cover?.isHidden = true
        cover = nil
    }
}

/// Meldet die Beobachtung beim Freigeben ab.
private final class ObserverToken {
    let token: any NSObjectProtocol
    init(_ token: any NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}

/// Liefert die `UIWindowScene`, in der die Ansicht steht.
private struct WindowSceneReader: UIViewRepresentable {
    let onScene: @MainActor (UIWindowScene) -> Void

    func makeUIView(context: Context) -> ReaderView {
        ReaderView(onScene: onScene)
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.onScene = onScene
    }

    final class ReaderView: UIView {
        var onScene: @MainActor (UIWindowScene) -> Void

        init(onScene: @escaping @MainActor (UIWindowScene) -> Void) {
            self.onScene = onScene
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene { onScene(scene) }
        }
    }
}

private struct PrivacyShieldModifier: ViewModifier {
    let enabled: Bool
    @State private var controller = PrivacyShieldController()

    func body(content: Content) -> some View {
        content
            .background {
                WindowSceneReader { scene in controller.attach(to: scene) }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            .onChange(of: enabled, initial: true) { _, on in
                controller.isEnabled = PrivacyShieldPolicy.coversAppSwitcher(enabled: on)
            }
    }
}

extension View {
    /// Schritt 157: Deckblatt im App-Umschalter (Einstellung „Sichtschutz“).
    func privacyShield(enabled: Bool) -> some View {
        modifier(PrivacyShieldModifier(enabled: enabled))
    }
}
