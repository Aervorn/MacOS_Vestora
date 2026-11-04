import AppKit
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]
    @Environment(MarketStore.self) private var market
    @AppStorage(MarketStore.intervalKey) private var refreshMinutes = MarketStore.defaultInterval
    @Environment(AppPreferences.self) private var preferences
    @Environment(AppLock.self) private var lock
    @AppStorage(NewsView.maxAgeKey) private var newsMaxAge = NewsView.defaultMaxAge

    @State private var editing: CorporateAction?
    @State private var creating = false
    @State private var twelveDataKey = ""
    @State private var keySaved = false
    @State private var stockSymbol = ""
    @State private var stockName = ""

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 440), spacing: 20, alignment: .top)],
                      alignment: .leading, spacing: 20) {
                marketCard
                appearanceCard
                menuBarCard
                newsCard
                splitsCard
                dataCard
                BackupCard()
                UpdatesCard()
                demoCard
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Réglages")
        .onAppear {
            twelveDataKey = Keychain.read(Keychain.Account.twelveData) ?? ""
            keySaved = false
            stockSymbol = market.stock?.symbol ?? ""
            stockName = market.stock?.name ?? ""
        }
        .sheet(item: $editing) { action in
            CorporateActionForm(action: action)
        }
        .sheet(isPresented: $creating) {
            CorporateActionForm(action: nil)
        }
    }

    // MARK: - Cartes

    private var marketCard: some View {
        PanelCard("Données de marché", systemImage: "chart.line.uptrend.xyaxis") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Action suivie").font(.callout.weight(.medium))
                HStack {
                    TextField("Symbole", text: $stockSymbol, prompt: Text("symbole, ex. AAPL"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                    TextField("Nom", text: $stockName, prompt: Text("nom de la société, ex. Apple"))
                        .textFieldStyle(.roundedBorder)
                    Button("Enregistrer") {
                        market.setStock(TrackedStock(symbol: stockSymbol, name: stockName))
                        stockSymbol = market.stock?.symbol ?? stockSymbol
                    }
                    .disabled(!TrackedStock.isValidSymbol(stockSymbol)
                              || TrackedStock(symbol: stockSymbol, name: stockName) == market.stock)
                }
                if market.stock == nil {
                    Label("Choisis l'action de tes RSU : son symbole sur une place américaine, cotée en dollars.",
                          systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                } else {
                    Text("Le symbole sert à lire le cours ; le nom, à chercher les actualités.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
                Text("Clé Twelve Data").font(.callout.weight(.medium))
                HStack {
                    SecureField("Clé Twelve Data", text: $twelveDataKey, prompt: Text("non renseignée"))
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: twelveDataKey) { keySaved = false }
                    Button("Enregistrer") {
                        keySaved = Keychain.save(twelveDataKey, account: Keychain.Account.twelveData)
                        Task { await market.refresh() }
                    }
                    if keySaved {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                Link("Créer une clé gratuite sur twelvedata.com", destination: URL(string: "https://twelvedata.com/register")!)
                    .font(.callout)
                Picker("Actualisation pendant la séance", selection: $refreshMinutes) {
                    // 1 minute dépasserait les 800 crédits gratuits par jour.
                    ForEach([2, 5, 10, 15, 30], id: \.self) { minutes in
                        Text("Toutes les \(minutes) minutes").tag(minutes)
                    }
                }
                HStack {
                    Text("Dernière lecture")
                    Spacer()
                    Text(market.quote.map { "\(Fmt.usd($0.price)) à \(Fmt.moment($0.fetchedAt))" } ?? "aucune")
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await market.refresh() }
                    } label: {
                        Label("Actualiser", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
                    }
                    .disabled(market.isRefreshing)
                }
                if let error = market.lastError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
                }
                Text("La clé sert à lire le cours de l'action et le taux €/$ en direct ; elle est rangée dans le trousseau macOS. Hors séance, la lecture se fait toutes les heures. Chaque lecture consomme 2 crédits sur les 800 gratuits par jour. Sans clé, l'app prend le dernier taux BCE.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var appearanceCard: some View {
        PanelCard("Apparence et sécurité", systemImage: "paintbrush") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Apparence", selection: Binding(
                    get: { preferences.appearance },
                    set: { preferences.appearance = $0 }
                )) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Picker("Navigation", selection: Binding(
                    get: { preferences.navigationStyle },
                    set: { preferences.navigationStyle = $0 }
                )) {
                    ForEach(NavigationStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                Divider()
                Toggle("Verrouiller l'app avec Touch ID", isOn: Binding(
                    get: { preferences.lockEnabled },
                    set: { enabled in
                        preferences.lockEnabled = enabled
                        if !enabled { lock.disable() }
                    }
                ))
                Text("Au lancement, puis quand l'écran se verrouille ou que le Mac se met en veille. Sans Touch ID, le mot de passe de ta session est demandé.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var menuBarCard: some View {
        PanelCard("Barre de menus", systemImage: "menubar.rectangle") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Afficher Vestora dans la barre de menus", isOn: Binding(
                    get: { preferences.showInMenuBar },
                    set: { preferences.showInMenuBar = $0 }
                ))
                Picker("Contenu", selection: Binding(
                    get: { preferences.menuBarContent },
                    set: { preferences.menuBarContent = $0 }
                )) {
                    ForEach(MenuBarContent.allCases) { content in
                        Text(content.label).tag(content)
                    }
                }
                .disabled(!preferences.showInMenuBar)
                Text("Si l'icône n'apparaît pas, vérifie Réglages Système → Barre des menus, ou l'encoche de l'écran.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var newsCard: some View {
        PanelCard("Actualités", systemImage: "newspaper") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Ancienneté maximale des articles", selection: $newsMaxAge) {
                    ForEach(NewsView.maxAgeChoices) { choice in
                        Text(choice.label).tag(choice.days)
                    }
                }
                Text("Les articles plus anciens ne sont pas affichés dans l'onglet Actualités.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var splitsCard: some View {
        PanelCard("Opérations sur titres", systemImage: "square.split.2x1") {
            VStack(alignment: .leading, spacing: 10) {
                if actions.isEmpty {
                    Text("Aucun split enregistré.").foregroundStyle(.secondary)
                }
                ForEach(actions) { action in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Split \(Fmt.number(action.ratio)) pour 1")
                            Text("Cotation ajustée à partir du \(Fmt.date(action.date))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Modifier…") { editing = action }
                        Button(role: .destructive) {
                            context.delete(action)
                            try? context.save()
                        } label: {
                            Label("Supprimer", systemImage: "trash").labelStyle(.titleAndIcon)
                        }
                    }
                }
                Button {
                    creating = true
                } label: {
                    Label("Ajouter un split…", systemImage: "plus").labelStyle(.titleAndIcon)
                }
                Text("Inutile si ton broker affiche l'historique ajusté des splits, comme la plupart. À n'utiliser que pour des valeurs saisies dans les unités d'avant un split.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var demoCard: some View {
        PanelCard("Démonstration", systemImage: "theatermasks") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Afficher un portefeuille fictif", isOn: Binding(
                    get: { preferences.demoMode },
                    set: { preferences.demoMode = $0 }
                ))
                Text("Deux attributions d'actions Apple, deux ventes et un foyer inventés, pour montrer l'app ou faire des captures d'écran. Tes données ne sont ni modifiées ni affichées ; tout ce que tu changes dans la démonstration disparaît en la quittant, et elle se désactive à chaque lancement. La sauvegarde est indisponible pendant ce temps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var dataCard: some View {
        PanelCard("Données", systemImage: "externaldrive") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Emplacement").font(.callout.weight(.medium))
                Text(Persistence.storeDirectory.path(percentEncoded: false))
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                    .font(.callout.monospaced())
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([Persistence.storeDirectory])
                } label: {
                    Label("Afficher dans le Finder", systemImage: "folder").labelStyle(.titleAndIcon)
                }
            }
        }
    }
}

/// Version installée et mises à jour Sparkle.
private struct UpdatesCard: View {
    @Environment(AppUpdater.self) private var updater

    var body: some View {
        PanelCard("Mises à jour", systemImage: "arrow.down.app") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Version installée") {
                    Text(updater.currentVersion).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if updater.isEnabled {
                    Toggle("Rechercher automatiquement chaque jour", isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.automaticallyChecksForUpdates = $0 }
                    ))
                    LabeledContent("Dernière recherche") {
                        Text(updater.lastCheck.map { Fmt.moment($0) } ?? "jamais").foregroundStyle(.secondary)
                    }
                    Button {
                        updater.checkForUpdates()
                    } label: {
                        Label("Rechercher maintenant", systemImage: "arrow.triangle.2.circlepath").labelStyle(.titleAndIcon)
                    }
                    .disabled(!updater.canCheckForUpdates)
                    Text("Une nouvelle version est proposée avec ses notes ; rien ne s'installe sans ton accord.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Désactivées dans les builds de développement lancés depuis Xcode.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct CorporateActionForm: View {
    let action: CorporateAction?

    @Environment(\.modelContext) private var context
    @State private var date = Date.now
    @State private var ratio: Decimal?
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        FormSheet(
            title: action == nil ? "Nouveau split" : "Modifier le split",
            canSave: (ratio ?? 0) > 0,
            sensitive: false,
            onSave: save
        ) {
            DatePicker("Premier jour de cotation ajustée", selection: $date, displayedComponents: .date)
            DecimalField(label: "Actions nouvelles pour une", value: $ratio, prompt: "ex. 10")
            TextField("Note", text: $note, prompt: Text("facultatif"))
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let action else { return }
            date = action.date
            ratio = action.ratio
            note = action.note
        }
    }

    private func save() {
        guard let ratio else { return }
        if let action {
            action.date = date
            action.ratio = ratio
            action.note = note
        } else {
            context.insert(CorporateAction(date: date, ratio: ratio, note: note))
        }
        try? context.save()
    }
}
