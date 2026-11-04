import AppKit
import Foundation
import Observation
import SwiftUI

/// Présentation de la navigation entre les écrans.
enum NavigationStyle: String, CaseIterable, Identifiable {
    case sidebar, floating, tabs, rail

    var id: Self { self }

    var label: String {
        switch self {
        case .sidebar: "Barre latérale"
        case .floating: "Barre latérale flottante"
        case .tabs: "Onglets en haut"
        case .rail: "Barre d'icônes"
        }
    }
}

/// Apparence de l'app.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var label: String {
        switch self {
        case .system: "Suivre le système"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }

    @MainActor
    func apply() {
        switch self {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Préférences lues par la scène de l'app (barre de menus).
///
/// `MenuBarExtra(isInserted:)` réécrit sa valeur à chaque mise à jour. Branché directement sur
/// `@AppStorage`, chaque écriture notifiait toutes les vues qui utilisent des préférences,
/// qui se redessinaient, ce qui relançait l'écriture : l'app tournait en boucle et se figeait.
/// Ici, on n'écrit dans les préférences que si la valeur change vraiment.
@MainActor
@Observable
final class AppPreferences {
    var showInMenuBar: Bool {
        didSet {
            guard showInMenuBar != oldValue else { return }
            UserDefaults.standard.set(showInMenuBar, forKey: MenuBarContent.visibleKey)
        }
    }

    var menuBarContent: MenuBarContent {
        didSet {
            guard menuBarContent != oldValue else { return }
            UserDefaults.standard.set(menuBarContent.rawValue, forKey: MenuBarContent.storageKey)
        }
    }

    var appearance: AppearanceMode {
        didSet {
            guard appearance != oldValue else { return }
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            appearance.apply()
        }
    }

    /// Verrouillage par Touch ID (ou mot de passe de session) au lancement et après la mise en veille.
    var lockEnabled: Bool {
        didSet {
            guard lockEnabled != oldValue else { return }
            UserDefaults.standard.set(lockEnabled, forKey: Self.lockKey)
        }
    }

    var navigationStyle: NavigationStyle {
        didSet {
            guard navigationStyle != oldValue else { return }
            UserDefaults.standard.set(navigationStyle.rawValue, forKey: Self.navigationKey)
        }
    }

    /// Mode démonstration (portefeuille fictif). Jamais enregistré : chaque lancement repart sur les vraies données.
    var demoMode = false

    nonisolated static let navigationKey = "appearance.navigation"
    nonisolated static let appearanceKey = "appearance.mode"
    nonisolated static let lockKey = "security.lockEnabled"

    init() {
        showInMenuBar = Self.storedShowInMenuBar
        menuBarContent = Self.storedMenuBarContent
        appearance = Self.storedAppearance
        lockEnabled = Self.storedLockEnabled
        navigationStyle = Self.storedNavigationStyle
    }

    /// Relit les préférences, après une restauration de sauvegarde.
    func reload() {
        showInMenuBar = Self.storedShowInMenuBar
        menuBarContent = Self.storedMenuBarContent
        appearance = Self.storedAppearance
        lockEnabled = Self.storedLockEnabled
        navigationStyle = Self.storedNavigationStyle
    }

    private static var storedShowInMenuBar: Bool {
        UserDefaults.standard.object(forKey: MenuBarContent.visibleKey) as? Bool ?? true
    }

    private static var storedMenuBarContent: MenuBarContent {
        UserDefaults.standard.string(forKey: MenuBarContent.storageKey)
            .flatMap(MenuBarContent.init(rawValue:)) ?? .price
    }

    private static var storedAppearance: AppearanceMode {
        UserDefaults.standard.string(forKey: appearanceKey).flatMap(AppearanceMode.init(rawValue:)) ?? .system
    }

    private static var storedLockEnabled: Bool {
        UserDefaults.standard.object(forKey: lockKey) as? Bool ?? true
    }

    private static var storedNavigationStyle: NavigationStyle {
        UserDefaults.standard.string(forKey: navigationKey).flatMap(NavigationStyle.init(rawValue:)) ?? .sidebar
    }

    /// Liaison pour `MenuBarExtra` : ignore les écritures qui ne changent rien.
    var menuBarBinding: Binding<Bool> {
        Binding(
            get: { self.showInMenuBar },
            set: { newValue in
                if self.showInMenuBar != newValue { self.showInMenuBar = newValue }
            }
        )
    }
}
