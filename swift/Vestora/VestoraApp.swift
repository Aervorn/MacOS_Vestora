import SwiftData
import SwiftUI

@main
struct VestoraApp: App {
    static let mainWindowID = "main"

    /// Vrai quand l'app sert d'hôte aux tests (⌘U) : ni réseau, ni trousseau, ni vraie base, ni barre de menus.
    static let isRunningTests: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
    }()

    let container: ModelContainer
    @State private var market = MarketStore()
    @State private var preferences: AppPreferences
    @State private var news = NewsStore()
    @State private var lock: AppLock
    @State private var backup: BackupManager
    @State private var updater = AppUpdater()
    /// Base en mémoire du mode démonstration, créée à l'entrée dans ce mode.
    @State private var demoContainer: ModelContainer?

    /// Base affichée : la démonstration si elle est active, sinon la vraie.
    private var activeContainer: ModelContainer {
        preferences.demoMode ? (demoContainer ?? container) : container
    }

    init() {
        // Montants masqués au lancement ; ils le redeviennent à chaque verrouillage.
        if !Self.isRunningTests {
            PrivacyMode.shared.isMasked = true
        }
        let container = VestoraApp.isRunningTests ? Persistence.makePreviewContainer() : Persistence.makeContainer()
        self.container = container
        let preferences = AppPreferences()
        _preferences = State(initialValue: preferences)
        _backup = State(initialValue: BackupManager(container: container, preferences: preferences))
        _lock = State(initialValue: AppLock(enabled: { [weak preferences] in
            !VestoraApp.isRunningTests && (preferences?.lockEnabled ?? false)
        }))
    }

    var body: some Scene {
        // Une seule fenêtre : « Ouvrir Vestora » depuis la barre de menus la ramène au premier plan.
        Window("Vestora", id: Self.mainWindowID) {
            ContentView()
                // Changer de base reconstruit toute l'interface (requêtes comprises).
                .id(preferences.demoMode && demoContainer != nil)
                .modelContainer(activeContainer)
                .frame(minWidth: 960, minHeight: 600)
                .overlay {
                    if lock.isLocked { LockView() }
                }
                .environment(market)
                .environment(preferences)
                .environment(news)
                .environment(lock)
                .environment(backup)
                .environment(updater)
                .task {
                    preferences.appearance.apply()
                    startMarket()
                    startBackups()
                }
                .onChange(of: preferences.demoMode) { _, demo in
                    // Données fictives : rien à masquer, et l'action de la démo s'affiche.
                    demoContainer = demo ? DemoPortfolio.makeContainer() : nil
                    if demo { PrivacyMode.shared.isMasked = false }
                    market.setDemo(demo ? DemoPortfolio.stock : nil)
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutMenuItem()
                Button("Rechercher les mises à jour…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(replacing: .appSettings) {
                SettingsMenuItem()
            }
            CommandGroup(before: .toolbar) {
                Button(PrivacyMode.shared.isMasked ? "Afficher les montants" : "Masquer les montants") {
                    PrivacyMode.shared.toggle()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                Divider()
            }
        }

        Window("À propos de Vestora", id: AboutView.windowID) {
            AboutView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        MenuBarExtra(isInserted: Self.isRunningTests ? .constant(false) : preferences.menuBarBinding) {
            MenuBarPanel()
                .environment(market)
                .environment(lock)
                .modelContainer(activeContainer)
        } label: {
            // Verrouillée ou montants masqués : seulement le cours, jamais la valeur des actions.
            Text(market.menuBarTitle(lock.isLocked || PrivacyMode.shared.isMasked ? .price : preferences.menuBarContent))
        }
        .menuBarExtraStyle(.window)
    }

    private func startBackups() {
        guard !Self.isRunningTests else { return }
        backup.start()
    }

    private func startMarket() {
        guard !Self.isRunningTests else { return }
        market.start()
    }
}
