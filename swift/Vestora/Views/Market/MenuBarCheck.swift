import AppKit
import SwiftUI

/// Vérifie au lancement que l'icône de Vestora est bien visible dans la barre de menus.
///
/// macOS n'offre pas d'API pour savoir si une app est autorisée dans la barre de menus
/// (Réglages Système → Barre des menus). On regarde donc si la fenêtre de l'icône est réellement
/// affichée : c'est une vérification approchée, qui signale aussi une icône cachée par l'encoche.
enum MenuBarCheck {
    static let disabledKey = "menubar.checkDisabled"

    @MainActor
    static func isStatusItemVisible() -> Bool {
        let statusWindows = NSApp.windows.filter { String(describing: type(of: $0)).contains("StatusBar") }
        return statusWindows.contains { window in
            window.isVisible && window.occlusionState.contains(.visible) && window.screen != nil
        }
    }

    /// Ouvre les Réglages Système (réglages de la barre des menus si macOS accepte l'adresse).
    @MainActor
    static func openSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension",
            "x-apple.systempreferences:",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }
}

/// Alerte affichée si l'icône n'apparaît pas quelques secondes après le lancement.
struct MenuBarCheckModifier: ViewModifier {
    @Environment(AppPreferences.self) private var preferences
    @State private var showAlert = false

    func body(content: Content) -> some View {
        content
            .task {
                guard preferences.showInMenuBar,
                      !UserDefaults.standard.bool(forKey: MenuBarCheck.disabledKey) else { return }
                // Laisse à macOS le temps de placer l'icône.
                try? await Task.sleep(for: .seconds(3))
                if !MenuBarCheck.isStatusItemVisible() {
                    showAlert = true
                }
            }
            .alert("Vestora n'apparaît pas dans la barre de menus", isPresented: $showAlert) {
                Button("Ouvrir les Réglages Système") { MenuBarCheck.openSettings() }
                Button("Ne plus vérifier") {
                    UserDefaults.standard.set(true, forKey: MenuBarCheck.disabledKey)
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Vérifie que Vestora est autorisée dans Réglages Système → Barre des menus. L'icône peut aussi être cachée par l'encoche si la barre de menus est pleine. Tu peux masquer l'icône dans les Réglages de Vestora.")
            }
    }
}
