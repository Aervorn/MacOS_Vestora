import SwiftData
import SwiftUI

/// Sections de la barre latérale.
enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard, news, lots, sales, simulator, income, tax, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: "Tableau de bord"
        case .news: "Actualités"
        case .lots: "Lots"
        case .sales: "Ventes"
        case .simulator: "Simulateur"
        case .income: "Revenus du foyer"
        case .tax: "Fiscalité"
        case .settings: "Réglages"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "chart.line.uptrend.xyaxis"
        case .news: "newspaper"
        case .lots: "square.stack.3d.up"
        case .sales: "arrow.up.right.circle"
        case .simulator: "function"
        case .income: "house"
        case .tax: "building.columns"
        case .settings: "gearshape"
        }
    }

    /// Demande d'affichage d'un écran depuis un menu (⌘, pour les Réglages).
    static let showNotification = Notification.Name("SidebarItem.show")
}

/// Entrée « Réglages… » du menu de l'application (⌘,) : ouvre la fenêtre principale sur les Réglages.
struct SettingsMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Réglages…") {
            openWindow(id: VestoraApp.mainWindowID)
            NotificationCenter.default.post(name: SidebarItem.showNotification, object: SidebarItem.settings)
            // Si la fenêtre était fermée, elle n'écoute qu'une fois rouverte : on redemande un instant après.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(name: SidebarItem.showNotification, object: SidebarItem.settings)
            }
        }
        .keyboardShortcut(",", modifiers: .command)
    }
}

struct ContentView: View {
    @Environment(MarketStore.self) private var market
    @Query private var grants: [Grant]
    @Query private var lines: [SaleLine]
    @Query private var actions: [CorporateAction]
    @State private var selection: SidebarItem? = .dashboard

    /// Actions détenues, pour la valeur affichée dans la barre de menus.
    private var ownedShares: Decimal {
        PortfolioSnapshot.compute(
            lots: grants.flatMap(\.lots).map(\.facts),
            lines: lines.compactMap(\.facts),
            splits: actions.splitEvents,
            asOf: .now
        ).ownedShares
    }

    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        Group {
            switch preferences.navigationStyle {
            case .sidebar: classicSidebar
            case .floating: FloatingSidebarLayout(selection: $selection) { detail }
            case .tabs: TabsLayout(selection: $selection) { detail }
            case .rail: RailLayout(selection: $selection) { detail }
            }
        }
        .onChange(of: ownedShares, initial: true) { _, shares in
            market.ownedShares = shares
        }
        .modifier(MenuBarCheckModifier())
        .onReceive(NotificationCenter.default.publisher(for: SidebarItem.showNotification)) { notification in
            if let item = notification.object as? SidebarItem { selection = item }
        }
    }

    private var classicSidebar: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.title, systemImage: item.icon)
            }
            .safeAreaInset(edge: .bottom) {
                MarketTicker()
                    .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            detail
        }
    }

    private var detail: some View {
        Group {
            switch selection ?? .dashboard {
            case .dashboard: DashboardView()
            case .news: NewsView()
            case .lots: LotsView()
            case .sales: SalesView()
            case .simulator: SimulatorView()
            case .income: IncomeView()
            case .tax: TaxView()
            case .settings: SettingsView()
            }
        }
        .toolbar {
            if preferences.demoMode {
                ToolbarItem(placement: .primaryAction) {
                    Label("Démonstration", systemImage: "theatermasks")
                        .labelStyle(.titleAndIcon)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.orange)
                        .help("Mode démonstration : données fictives. À désactiver dans les Réglages.")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                PrivacyToggleButton()
            }
        }
    }
}

/// Bouton œil de la barre d'outils : affiche ou masque les montants (⇧⌘H).
struct PrivacyToggleButton: View {
    var body: some View {
        let masked = PrivacyMode.shared.isMasked
        Button {
            PrivacyMode.shared.toggle()
        } label: {
            Label(masked ? "Afficher les montants" : "Masquer les montants",
                  systemImage: masked ? "eye.slash" : "eye")
        }
        .help(masked ? "Afficher les montants (⇧⌘H)" : "Masquer les montants (⇧⌘H)")
    }
}

/// Écran provisoire pour les sections des étapes suivantes.
struct ComingSoonView: View {
    let title: String
    let step: String
    let icon: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text("Cette section arrive à \(step).")
        }
        .navigationTitle(title)
    }
}

#Preview {
    let container = Persistence.makePreviewContainer()
    let preferences = AppPreferences()
    ContentView()
        .modelContainer(container)
        .environment(MarketStore())
        .environment(preferences)
        .environment(NewsStore())
        .environment(AppLock(enabled: { false }))
        .environment(BackupManager(container: container, preferences: preferences))
        .environment(AppUpdater(enabled: false))
}
