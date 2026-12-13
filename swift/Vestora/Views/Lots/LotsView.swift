import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Feuilles ouvertes depuis l'écran Lots.
enum LotEditor: Identifiable {
    case newGrant
    case editGrant(Grant)
    case newLot(Grant)
    case editLot(VestLot)
    case schedule(Grant)
    case importPreview(CalendarImport)
    case priceImport(VestPriceImporter.Result)
    case vestEntry
    case verify

    var id: String {
        switch self {
        case .newGrant: "newGrant"
        case let .editGrant(grant): "editGrant-\(grant.uuid)"
        case let .newLot(grant): "newLot-\(grant.uuid)"
        case let .editLot(lot): "editLot-\(lot.uuid)"
        case let .schedule(grant): "schedule-\(grant.uuid)"
        case let .importPreview(plan): "import-\(plan.id)"
        case .priceImport: "priceImport"
        case .vestEntry: "vestEntry"
        case .verify: "verify"
        }
    }
}

struct LotsView: View {
    @Environment(\.modelContext) private var context
    @Environment(MarketStore.self) private var market
    @Query(sort: \Grant.grantDate, order: .reverse) private var grants: [Grant]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]
    @Query private var allLines: [SaleLine]

    /// Ordre d'affichage des attributions, mémorisé.
    @AppStorage("lots.newestFirst") private var newestFirst = true
    /// Attributions repliées (identifiants séparés par des virgules), mémorisées.
    @AppStorage("lots.collapsedGrants") private var collapsedRaw = ""

    @State private var editor: LotEditor?
    @State private var grantToDelete: Grant?
    @State private var lotToDelete: VestLot?
    /// Type de fichier attendu par le sélecteur de fichier en cours.
    private enum ImportKind { case calendar, prices }

    @State private var showingImporter = false
    @State private var importKind: ImportKind = .calendar
    @State private var importError: String?

    private var splits: [SplitEvent] { actions.splitEvents }
    private var lineFacts: [SaleLineFacts] { allLines.compactMap(\.facts) }

    private var orderedGrants: [Grant] { newestFirst ? grants : Array(grants.reversed()) }

    /// Valeur actuelle d'une répartition, si le cours et le taux sont connus.
    private func value(of breakdown: StatusBreakdown) -> HoldingValue? {
        guard let quote = market.quote, let rate = market.rate else { return nil }
        return HoldingValue(breakdown: breakdown, priceUSD: quote.price, eurPerUsd: rate.eurPerUsd)
    }

    private var collapsed: Set<String> {
        Set(collapsedRaw.split(separator: ",").map(String.init))
    }

    private func isCollapsed(_ grant: Grant) -> Bool {
        collapsed.contains(grant.uuid.uuidString)
    }

    private func toggle(_ grant: Grant) {
        var set = collapsed
        let key = grant.uuid.uuidString
        if set.contains(key) { set.remove(key) } else { set.insert(key) }
        collapsedRaw = set.sorted().joined(separator: ",")
    }

    private func setAll(collapsed value: Bool) {
        collapsedRaw = value ? grants.map(\.uuid.uuidString).sorted().joined(separator: ",") : ""
    }

    var body: some View {
        Group {
            if grants.isEmpty {
                ContentUnavailableView {
                    Label("Aucune attribution", systemImage: "square.stack.3d.up")
                } description: {
                    Text("Importe ton calendrier depuis ton fichier Excel exporté en CSV, ou ajoute une attribution à la main.")
                } actions: {
                    Button("Importer un CSV…") { startImport(.calendar) }
                    Button("Nouvelle attribution") { editor = .newGrant }
                }
            } else {
                List {
                    let total = StatusBreakdown.compute(
                        lots: grants.flatMap(\.lots).map(\.facts), lines: lineFacts, splits: splits, asOf: .now
                    )
                    // Ligne simple, hors section : dans une section sans en-tête, la liste réservait en haut
                    // la place d'un en-tête vide, qui ne disparaissait qu'après un défilement.
                    PortfolioSummary(breakdown: total, value: value(of: total))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    ForEach(orderedGrants) { grant in
                        Section {
                            if !isCollapsed(grant) {
                                if grant.lots.isEmpty {
                                    Text("Aucun vesting pour cette attribution.")
                                        .foregroundStyle(.secondary)
                                } else {
                                    LotHeaderRow()
                                    ForEach(grant.sortedLots) { lot in
                                        LotRow(lot: lot, splits: splits, lines: lineFacts)
                                            .contentShape(Rectangle())
                                            .onTapGesture(count: 2) { editor = .editLot(lot) }
                                            .contextMenu {
                                                Button("Modifier…") { editor = .editLot(lot) }
                                                Button("Supprimer…", role: .destructive) { lotToDelete = lot }
                                                    .disabled(lot.hasSales)
                                            }
                                    }
                                }
                            }
                        } header: {
                            let breakdown = StatusBreakdown.compute(
                                lots: grant.lots.map(\.facts), lines: lineFacts, splits: splits, asOf: .now
                            )
                            GrantHeader(
                                grant: grant,
                                isCollapsed: isCollapsed(grant),
                                breakdown: breakdown,
                                value: value(of: breakdown),
                                onToggle: { toggle(grant) },
                                onAddLot: { editor = .newLot(grant) },
                                onSchedule: { editor = .schedule(grant) },
                                onEdit: { editor = .editGrant(grant) },
                                onDelete: { grantToDelete = grant }
                            )
                        }
                    }
                }
            }
        }
        .navigationTitle("Lots")
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    Picker("Ordre", selection: $newestFirst) {
                        Text("Plus récente d'abord").tag(true)
                        Text("Plus ancienne d'abord").tag(false)
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button("Tout replier") { setAll(collapsed: true) }
                    Button("Tout déplier") { setAll(collapsed: false) }
                } label: {
                    Label("Affichage", systemImage: "arrow.up.arrow.down")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(grants.isEmpty)
                Button {
                    editor = .vestEntry
                } label: {
                    Label("Saisir un vesting", systemImage: "square.and.pencil")
                        .labelStyle(.titleAndIcon)
                }
                .help("Saisir le cours et le taux d'une date de vesting, pour tous ses lots")
                .disabled(grants.isEmpty)
                Button {
                    editor = .verify
                } label: {
                    Label("Vérifier les cours et taux", systemImage: "checkmark.seal")
                        .labelStyle(.titleAndIcon)
                }
                .help("Comparer les cours et taux saisis avec la clôture de l'action et le taux BCE")
                .disabled(grants.isEmpty)
                Menu {
                    Button("Calendrier de vesting (CSV)…") { startImport(.calendar) }
                    Button("Cours de vesting (CSV)…") { startImport(.prices) }
                        .disabled(grants.isEmpty)
                } label: {
                    Label("Importer", systemImage: "square.and.arrow.down")
                        .labelStyle(.titleAndIcon)
                }
                Button {
                    editor = .newGrant
                } label: {
                    Label("Nouvelle attribution", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText, .text]
        ) { result in
            handleImport(result)
        }
        .sheet(item: $editor) { editor in
            switch editor {
            case .newGrant:
                GrantForm(grant: nil)
            case let .editGrant(grant):
                GrantForm(grant: grant)
            case let .newLot(grant):
                LotForm(grant: grant, lot: nil)
            case let .editLot(lot):
                LotForm(grant: lot.grant, lot: lot)
            case let .schedule(grant):
                ScheduleForm(grant: grant)
            case let .importPreview(plan):
                ImportPreviewView(plan: plan)
            case let .priceImport(result):
                VestPriceImportView(result: result)
            case .vestEntry:
                VestEntryForm()
            case .verify:
                VerificationView()
            }
        }
        .alert(
            "Import impossible",
            isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .confirmationDialog(
            "Supprimer cette attribution et tous ses lots ?",
            isPresented: Binding(get: { grantToDelete != nil }, set: { if !$0 { grantToDelete = nil } }),
            presenting: grantToDelete
        ) { grant in
            Button("Supprimer", role: .destructive) {
                context.delete(grant)
                try? context.save()
            }
        }
        .confirmationDialog(
            "Supprimer ce lot ?",
            isPresented: Binding(get: { lotToDelete != nil }, set: { if !$0 { lotToDelete = nil } }),
            presenting: lotToDelete
        ) { lot in
            Button("Supprimer", role: .destructive) {
                context.delete(lot)
                try? context.save()
            }
        }
    }

    private func startImport(_ kind: ImportKind) {
        importKind = kind
        showingImporter = true
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let text = try CalendarImporter.readText(at: url)
            switch importKind {
            case .calendar:
                editor = .importPreview(try CalendarImporter.parse(text))
            case .prices:
                let prices = VestPriceImporter.parse(text)
                guard !prices.prices.isEmpty else {
                    importError = "Aucune ligne « date ; cours » lisible dans ce fichier."
                    return
                }
                editor = .priceImport(prices)
            }
        } catch {
            importError = error.localizedDescription
        }
    }
}

/// En-tête d'une attribution : titre, numéro et nombre d'actions sur trois lignes, repli et actions.
private struct GrantHeader: View {
    let grant: Grant
    let isCollapsed: Bool
    let breakdown: StatusBreakdown
    let value: HoldingValue?
    let onToggle: () -> Void
    let onAddLot: () -> Void
    let onSchedule: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var hasSales: Bool { grant.lots.contains { $0.hasSales } }

    private func valueLine(_ value: HoldingValue) -> String {
        var parts: [String] = []
        if value.sellable > 0 { parts.append("cessibles \(Fmt.eur(value.sellable))") }
        if value.holding > 0 { parts.append("en conservation \(Fmt.eur(value.holding))") }
        if value.upcoming > 0 { parts.append("à venir \(Fmt.eur(value.upcoming))") }
        return "Valeur actuelle brute : " + parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "chevron.right")
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text("Attribution du \(Fmt.longDate(grant.grantDate))")
                    .font(.headline)
                    .foregroundStyle(.primary)
                if !grant.grantNumber.isEmpty {
                    Text("Attribution n° \(grant.grantNumber)")
                }
                Text("\(Fmt.qty(grant.sharesGranted)) actions attribuées")
                if !grant.lots.isEmpty, grant.lotsTotal != grant.sharesGranted {
                    Label("Les lots totalisent \(Fmt.qty(grant.lotsTotal)) actions", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if !grant.note.isEmpty {
                    Text(grant.note)
                }
                if breakdown.total > 0 {
                    StatusBreakdownBar(breakdown: breakdown)
                        .padding(.top, 6)
                }
                if let value, value.owned + value.upcoming > 0 {
                    Text(valueLine(value))
                        .monospacedDigit()
                        .padding(.top, 2)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Spacer()
            if isCollapsed {
                Text("\(grant.lots.count) lots")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Menu {
                Button("Ajouter un vesting…", action: onAddLot)
                Button("Créer le calendrier de vesting…", action: onSchedule)
                Divider()
                Button("Modifier l'attribution…", action: onEdit)
                Button("Supprimer l'attribution…", role: .destructive, action: onDelete)
                    .disabled(hasSales)
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(breakdown.dominantTint.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(breakdown.dominantTint.opacity(0.25)))
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .animation(.default, value: isCollapsed)
    }
}

/// Largeurs des colonnes du tableau des lots.
private enum LotColumn {
    static let date: CGFloat = 110
    static let status: CGFloat = 115
    static let quantity: CGFloat = 80
    static let price: CGFloat = 100
    static let rate: CGFloat = 80
    static let value: CGFloat = 110
    static let remaining: CGFloat = 80
    static let total: CGFloat = 120
}

private struct LotHeaderRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("Vesting").frame(width: LotColumn.date, alignment: .leading)
            Text("Statut").frame(width: LotColumn.status, alignment: .leading)
            Text("Quantité").frame(width: LotColumn.quantity, alignment: .trailing)
            Text("Cours").frame(width: LotColumn.price, alignment: .trailing)
            Text("€ pour 1 $").frame(width: LotColumn.rate, alignment: .trailing)
            Text("Valeur / action").frame(width: LotColumn.value, alignment: .trailing)
            Text("Restant").frame(width: LotColumn.remaining, alignment: .trailing)
            Text("Valeur restante").frame(width: LotColumn.total, alignment: .trailing)
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Statut d'un lot à aujourd'hui.
private enum LotStatus {
    case upcoming, locked(until: Date), sellable, soldOut

    var label: String {
        switch self {
        case .upcoming: "À venir"
        case .locked: "En conservation"
        case .sellable: "Cessible"
        case .soldOut: "Vendu"
        }
    }

    /// Mêmes couleurs que la barre de répartition des attributions.
    var tint: Color {
        switch self {
        case .upcoming: .secondary
        case .locked: HoldingStatus.holding.color
        case .sellable: HoldingStatus.sellable.color
        case .soldOut: HoldingStatus.sold.color
        }
    }

    var help: String {
        switch self {
        case .upcoming: "Pas encore acquis"
        case let .locked(until): "Acquis, en période de conservation : cessible à partir du \(Fmt.date(until)) (2 ans après l'attribution)"
        case .sellable: "Acquis et cessible"
        case .soldOut: "Entièrement vendu"
        }
    }
}

/// Une ligne du tableau des lots.
private struct LotRow: View {
    let lot: VestLot
    let splits: [SplitEvent]
    let lines: [SaleLineFacts]

    var body: some View {
        let facts = lot.facts
        let factor = SplitMath.factor(for: lot.vestDate, splits: splits)
        let vested = PositionMath.isVested(facts, asOf: .now)
        let remaining = PositionMath.remainingCurrentQuantity(facts, lines: lines, splits: splits)
        let valuePerShare = PositionMath.vestValueEURPerCurrentShare(facts, splits: splits)
        let status: LotStatus = !vested
            ? .upcoming
            : remaining <= 0
                ? .soldOut
                : PositionMath.isSellable(facts, asOf: .now) ? .sellable : .locked(until: PositionMath.sellableDate(facts))

        HStack(spacing: 12) {
            Text(Fmt.date(lot.vestDate))
                .frame(width: LotColumn.date, alignment: .leading)
            Text(status.label)
                .font(.caption)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(status.tint.opacity(0.15), in: Capsule())
                .help(status.help)
                .frame(width: LotColumn.status, alignment: .leading)
            Group {
                if factor == 1 {
                    Text(Fmt.qty(lot.rawQuantity))
                } else {
                    Text("\(Fmt.qty(lot.rawQuantity)) → \(Fmt.qty(lot.rawQuantity * factor))")
                        .help("Quantité saisie, puis en actions d'aujourd'hui (split enregistré)")
                }
            }
            .frame(width: LotColumn.quantity, alignment: .trailing)
            Text(lot.fmvUSD.map(Fmt.usd) ?? "—")
                .frame(width: LotColumn.price, alignment: .trailing)
            Text(lot.eurPerUsd.map(Fmt.rate) ?? "—")
                .frame(width: LotColumn.rate, alignment: .trailing)
            Text(valuePerShare.map(Fmt.eurPublic) ?? "—")
                .frame(width: LotColumn.value, alignment: .trailing)
                .help("Valeur au vesting en €, par action")
            Text(vested ? Fmt.qty(remaining) : "—")
                .frame(width: LotColumn.remaining, alignment: .trailing)
            Text(vested && remaining > 0 ? (valuePerShare.map { Fmt.eur($0 * remaining) } ?? "—") : "—")
                .frame(width: LotColumn.total, alignment: .trailing)
                .help("Restant × valeur au vesting : base du gain d'acquisition")
            Spacer(minLength: 0)
        }
        .monospacedDigit()
        .foregroundStyle(vested && remaining > 0 ? Color.primary : Color.secondary)
    }
}

#Preview {
    LotsView()
        .modelContainer(Persistence.makePreviewContainer())
        .environment(MarketStore())
        .frame(width: 1000, height: 600)
}

/// Valeur actuelle de toutes les actions, au cours et au taux du moment.
private struct PortfolioSummary: View {
    let breakdown: StatusBreakdown
    let value: HoldingValue?

    var body: some View {
        HStack(spacing: 12) {
            tile("Actions détenues", value?.owned, shares: breakdown.sellable + breakdown.holding, color: .accentColor, emphasized: true)
            tile("Cessibles", value?.sellable, shares: breakdown.sellable, color: .green)
            tile("En conservation", value?.holding, shares: breakdown.holding, color: .orange)
            tile("À venir", value?.upcoming, shares: breakdown.upcoming, color: .gray)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 6)
    }

    private func tile(_ title: String, _ amount: Decimal?, shares: Decimal, color: Color, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(amount.map { Fmt.eur($0) } ?? "—")
                .font(.system(size: emphasized ? 24 : 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("\(Fmt.qty(shares)) actions")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(14)
        .frame(minWidth: 150, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color.opacity(emphasized ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.25)))
        .help(amount == nil ? "Cours ou taux indisponible : voir en bas de la barre latérale." : "Valeur brute, avant impôts")
    }
}
