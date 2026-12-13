import AppKit
import SwiftData
import SwiftUI

/// Simulation d'une vente : nombre d'actions ou net visé, lots vendus, cours, impôts et net en poche.
struct SimulatorView: View {
    @Environment(MarketStore.self) private var market
    @Query(sort: \Grant.grantDate) private var grants: [Grant]
    @Query private var allLines: [SaleLine]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]
    @Query private var sales: [Sale]
    @Query private var profiles: [TaxYearProfile]
    @Query private var parameters: [TaxYearParameters]

    private enum Mode: String, CaseIterable, Identifiable {
        case quantity, net
        var id: Self { self }
        var label: String { self == .quantity ? "Nombre d'actions" : "Montant net visé" }
    }

    @State private var saleDate = Date.now
    @State private var mode: Mode = .quantity
    @State private var quantity: Decimal? = 100
    @State private var targetNet: Decimal? = 50_000
    @State private var priceUSD: Decimal?
    @State private var eurPerUsd: Decimal?
    @State private var feesUSD: Decimal?
    @State private var otherFeesEUR: Decimal?
    @State private var repatriationRate: Decimal?
    @State private var order: LotOrder = .oldestFirst
    @State private var manual: [UUID: Decimal] = [:]

    private var splits: [SplitEvent] { actions.splitEvents }
    private var year: Int { TaxYear.year(of: saleDate) }
    private var effectivePrice: Decimal? { priceUSD ?? market.quote?.price }
    private var effectiveRate: Decimal? { eurPerUsd ?? market.rate?.eurPerUsd }
    private var profile: TaxYearProfile? { profiles.first { $0.year == year } }
    private var household: Household {
        profile?.household(rules: rules) ?? Household(netTaxableIncome: 0, parts: 1, isCouple: false)
    }
    private var rules: TaxRules { parameters.first { $0.year == year }?.rules ?? TaxRules.defaults(for: year) }

    private var sellable: [SellableLot] {
        let lots = grants.flatMap(\.lots).map { PortfolioLot(lot: $0.facts, grantLabel: DashboardView.label(of: $0.grant)) }
        return SaleSimulator.sellableLots(lots, lines: allLines.compactMap(\.facts), splits: splits, asOf: saleDate)
    }

    /// Ventes déjà enregistrées dans l'année de la vente simulée.
    private var yearSales: [SoldShares] {
        TaxYear.prepare(sales: sales.map(\.saleFacts), year: year, splits: splits).shares
    }

    var body: some View {
        let lots = sellable
        let available = lots.filter { $0.vestValueEUR != nil }.reduce(Decimal(0)) { $0 + $1.available }
        let yearSales = self.yearSales
        let solvedQuantity: Decimal? = {
            guard mode == .net, order != .manual, let price = effectivePrice, let rate = effectiveRate,
                  let target = targetNet else { return nil }
            return SaleSimulator.quantity(forNet: target, lots: lots, order: order, priceUSD: price, eurPerUsd: rate,
                                          feesUSD: feesUSD ?? 0, otherFeesEUR: otherFeesEUR ?? 0,
                                          yearSales: yearSales, household: household, rules: rules)
        }()
        let allocations: [(SellableLot, Decimal)] = {
            if order == .manual {
                return lots.map { ($0, min(max(manual[$0.id] ?? 0, 0), $0.available)) }
            }
            let wanted = mode == .quantity ? (quantity ?? 0) : (solvedQuantity ?? 0)
            return SaleSimulator.allocate(wanted, among: lots, order: order)
        }()
        let result: SimulationResult? = {
            guard let price = effectivePrice, let rate = effectiveRate else { return nil }
            return SaleSimulator.simulate(allocations: allocations, priceUSD: price, eurPerUsd: rate,
                                          feesUSD: feesUSD ?? 0, otherFeesEUR: otherFeesEUR ?? 0,
                                          yearSales: yearSales, household: household, rules: rules)
        }()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                warnings(available: available, result: result, solvedQuantity: solvedQuantity)

                HStack(alignment: .top, spacing: 20) {
                    PanelCard("Vente envisagée", systemImage: "slider.horizontal.3", role: .input) {
                        inputs(available: available)
                    }
                    .frame(width: 460)
                    VStack(spacing: 20) {
                            if let result {
                                ResultTiles(result: result, fxGain: fxGain(result))
                                PanelCard("Détail des impôts de cette vente", systemImage: "building.columns", role: .result) {
                                    TaxBreakdown(result: result, rules: rules, year: year)
                                }
                            } else {
                                PanelCard("Résultat", systemImage: "building.columns", role: .result) {
                                    Text("Saisis un cours et un taux de change, ou attends la lecture du cours du moment.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity)
                }

                // Saisie en choix manuel (quantités par lot), lecture seule sinon
                PanelCard("Lots vendus", systemImage: "square.stack.3d.up", role: order == .manual ? .input : .result) {
                    LotsTable(lots: lots, result: result, order: order, manual: $manual)
                }

                if order != .manual, let price = effectivePrice, let rate = effectiveRate {
                    PanelCard("Selon l'ordre des lots", systemImage: "arrow.up.arrow.down", role: .input) {
                        OrderComparison(
                            lots: lots, quantity: allocations.reduce(Decimal(0)) { $0 + $1.1 },
                            current: order, priceUSD: price, eurPerUsd: rate,
                            feesUSD: feesUSD ?? 0, otherFeesEUR: otherFeesEUR ?? 0,
                            yearSales: yearSales, household: household, rules: rules,
                            onSelect: { order = $0 }
                        )
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Simulateur")
    }

    /// Gain de change si les dollars sont convertis plus tard à un autre taux (hors impôt).
    private func fxGain(_ result: SimulationResult) -> Decimal {
        guard let price = effectivePrice, let rate = effectiveRate, let repatriation = repatriationRate,
              repatriation > 0 else { return 0 }
        return (result.quantity * price - (feesUSD ?? 0)) * (repatriation - rate)
    }

    // MARK: - Saisie

    @ViewBuilder
    private func inputs(available: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("Date de vente", selection: $saleDate, displayedComponents: .date)

            ChoiceButtons(options: Mode.allCases, selection: $mode, label: \.label)
                .disabled(order == .manual)

            if order == .manual {
                Text("Choix manuel : saisis les quantités lot par lot plus bas.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if mode == .quantity {
                HStack {
                    DecimalField(label: "Actions à vendre", value: $quantity, unit: "actions")
                    Button("Tout (\(Fmt.qty(available)))") { quantity = available }
                }
            } else {
                DecimalField(label: "Net visé, après impôts", value: $targetNet, unit: "€")
            }

            Divider()

            HStack {
                DecimalField(label: "Cours de vente", value: $priceUSD, unit: "$",
                             prompt: market.quote.map { Fmt.number($0.price) } ?? "ex. 150")
                if priceUSD != nil {
                    Button("Cours du moment") { priceUSD = nil }
                }
            }
            HStack {
                DecimalField(label: "Taux de change", value: $eurPerUsd, unit: "€ / $",
                             prompt: market.rate.map { Fmt.rate($0.eurPerUsd) } ?? "ex. 0,92")
                if eurPerUsd != nil {
                    Button("Taux du moment") { eurPerUsd = nil }
                }
            }
            if priceUSD == nil || eurPerUsd == nil {
                Text("Champ vide : le cours ou le taux du moment est utilisé.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            DecimalField(label: "Taux de rapatriement envisagé", value: $repatriationRate, unit: "€ / $",
                         prompt: "facultatif")
            Text("L'impôt se calcule au taux du jour de la vente ; le taux de rapatriement, si tu convertis les dollars plus tard, donne le net vraiment reçu en euros.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            DecimalField(label: "Frais du broker", value: $feesUSD, unit: "$", prompt: "0", sensitive: true)
            DecimalField(label: "Frais de change et virement", value: $otherFeesEUR, unit: "€", prompt: "0")

            Divider()

            Text("Lots vendus en premier")
                .font(.callout.weight(.medium))
            ChoiceButtons(options: LotOrder.allCases, selection: $order, label: \.label)
        }
    }

    @ViewBuilder
    private func warnings(available: Decimal, result: SimulationResult?, solvedQuantity: Decimal?) -> some View {
        let messages: [String] = {
            var list: [String] = []
            if profile == nil || household.netTaxableIncome == 0 {
                list.append("Le foyer \(String(year)) n'est pas renseigné dans l'écran Revenus du foyer : l'impôt sur le revenu est sous-estimé.")
            }
            if mode == .quantity, order != .manual, (quantity ?? 0) > available {
                list.append("Seules \(Fmt.qty(available)) actions sont cessibles le \(Fmt.date(saleDate)) : la simulation s'arrête là.")
            }
            if mode == .net, order != .manual, targetNet != nil, solvedQuantity == nil, effectivePrice != nil {
                list.append("Ce net n'est pas atteignable avec les \(Fmt.qty(available)) actions cessibles.")
            }
            if let result, !result.excludedLots.isEmpty {
                list.append("\(result.excludedLots.count) lot(s) sans cours ou taux au vesting sont exclus : complète-les dans l'écran Lots.")
            }
            if rules.isProvisional {
                list.append("Paramètres fiscaux \(String(year)) provisoires, repris de l'année précédente.")
            }
            return list
        }()
        if !messages.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(messages, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                }
            }
            .foregroundStyle(.orange)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

// MARK: - Composants

/// Boutons en pastilles (pas de contrôle à segments, voir le tableau de bord).
private struct ChoiceButtons<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: KeyPath<Option, String>

    var body: some View {
        FlowRow {
            ForEach(options) { option in
                Button {
                    selection = option
                } label: {
                    Text(option[keyPath: label])
                        .font(.callout.weight(option == selection ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .foregroundStyle(option == selection ? Color.white : Color.primary)
                        .background(option == selection ? Color.accentColor : Color.secondary.opacity(0.12),
                                    in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Disposition qui passe à la ligne quand la place manque.
private struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct ResultTiles: View {
    let result: SimulationResult
    var fxGain: Decimal = 0

    var body: some View {
        Grid(horizontalSpacing: 14) {
            GridRow {
                ValueTile(title: "Produit brut", value: Fmt.eur(result.grossProceeds),
                          caption: "\(Fmt.qty(result.quantity)) actions"
                              + (result.fees > 0 ? " · \(Fmt.eur(result.fees)) de frais" : ""),
                          tint: .blue)
                ValueTile(title: "Impôts de cette vente", value: Fmt.eur(result.taxForSale),
                          caption: "soit \(Fmt.pct(result.effectiveRate)) du produit brut",
                          tint: .red, valueColor: .red)
                ValueTile(title: "Net en poche", value: Fmt.eur(result.netProceeds + fxGain),
                          caption: fxGain == 0 ? "après frais et impôts"
                              : "dont \(fxGain > 0 ? "gain" : "perte") de change de \(Fmt.eur(abs(fxGain)))",
                          tint: .green, emphasized: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TaxBreakdown: View {
    let result: SimulationResult
    let rules: TaxRules
    let year: Int

    private var acquisitionGain: Decimal { result.yearWith.acquisitionGain - result.yearWithout.acquisitionGain }
    private var capitalGain: Decimal { result.lines.reduce(0) { $0 + $1.capitalGain } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Gain d'acquisition imposable", acquisitionGain,
                note: "valeur au vesting des actions vendues, moins-values déduites")
            row("Plus-value de cession", capitalGain, note: "hausse depuis le vesting, frais déduits")
            row("Seuil de 300 000 € encore disponible", result.thresholdLeft(rules: rules),
                note: "avant cette vente, après les ventes déjà faites en \(String(year))")
            Divider()
            row("Impôt sur le revenu", result.incomeTax, note: "barème sur le gain, 12,8 % sur la plus-value")
            row("Prélèvements sociaux", result.socialCharges)
            if result.highIncome > 0 {
                row("CEHR et CDHR", result.highIncome)
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text("Total").font(.title3.weight(.bold))
                Spacer()
                Text(Fmt.eur(result.taxForSale))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.red)
            }
            Text("Impôts supplémentaires dus pour \(String(year)) du fait de cette vente : différence entre l'impôt de l'année avec et sans elle, en tenant compte des ventes déjà enregistrées et du foyer saisi dans Fiscalité.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ label: String, _ value: Decimal, note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Fmt.eur(value))
                .monospacedDigit()
                .foregroundStyle(value < 0 ? .red : .primary)
        }
    }
}

private struct LotsTable: View {
    let lots: [SellableLot]
    let result: SimulationResult?
    let order: LotOrder
    @Binding var manual: [UUID: Decimal]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if lots.isEmpty {
                Text("Aucune action cessible à cette date.")
                    .foregroundStyle(.secondary)
            } else {
                header
                ForEach(lots) { lot in
                    Divider()
                    row(lot)
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Text("Vesting").frame(width: 110, alignment: .leading)
            Text("Attribution").frame(maxWidth: .infinity, alignment: .leading)
            Text("Cessibles").frame(width: 90, alignment: .trailing)
            Text("Vendues").frame(width: 110, alignment: .trailing)
            Text("Valeur au vesting").frame(width: 130, alignment: .trailing)
            Text("Gain d'acquisition").frame(width: 140, alignment: .trailing)
            Text("Plus/moins-value").frame(width: 140, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.bottom, 6)
    }

    private func row(_ lot: SellableLot) -> some View {
        let line = result?.lines.first { $0.lot.id == lot.id }
        return HStack {
            Text(Fmt.date(lot.lot.vestDate)).frame(width: 110, alignment: .leading)
            Text(lot.grantLabel).frame(maxWidth: .infinity, alignment: .leading)
            Text(Fmt.qty(lot.available)).frame(width: 90, alignment: .trailing)
            Group {
                if order == .manual {
                    TextField("0", value: Binding(
                        get: { manual[lot.id] },
                        set: { manual[lot.id] = $0 }
                    ), format: InputFormat.decimal)
                    .multilineTextAlignment(.trailing)
                    .privacyMasked()
                } else {
                    Text(line.map { Fmt.qty($0.quantity) } ?? "—")
                        .fontWeight(line == nil ? .regular : .semibold)
                }
            }
            .frame(width: 110, alignment: .trailing)
            Text(lot.vestValueEUR.map { Fmt.eur($0) } ?? "à compléter")
                .foregroundStyle(lot.vestValueEUR == nil ? .orange : .primary)
                .frame(width: 130, alignment: .trailing)
            Text(line.map { Fmt.eur($0.acquisitionGain) } ?? "")
                .frame(width: 140, alignment: .trailing)
            Text(line.map { Fmt.eur($0.capitalGain) } ?? "")
                .foregroundStyle((line?.capitalGain ?? 0) < 0 ? .red : .primary)
                .frame(width: 140, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.vertical, 6)
        .background(line == nil ? Color.clear : Color.accentColor.opacity(0.06))
    }
}

/// Impôt et net de la même quantité selon l'ordre de vente des lots.
private struct OrderComparison: View {
    let lots: [SellableLot]
    let quantity: Decimal
    let current: LotOrder
    let priceUSD: Decimal
    let eurPerUsd: Decimal
    let feesUSD: Decimal
    let otherFeesEUR: Decimal
    let yearSales: [SoldShares]
    let household: Household
    let rules: TaxRules
    let onSelect: (LotOrder) -> Void

    var body: some View {
        var results: [LotOrder: SimulationResult] = [:]
        for order in LotOrder.automatic {
            results[order] = SaleSimulator.simulate(
                allocations: SaleSimulator.allocate(quantity, among: lots, order: order),
                priceUSD: priceUSD, eurPerUsd: eurPerUsd, feesUSD: feesUSD, otherFeesEUR: otherFeesEUR,
                yearSales: yearSales, household: household, rules: rules
            )
        }
        let best = LotOrder.automatic.max { (results[$0]?.netProceeds ?? 0) < (results[$1]?.netProceeds ?? 0) }

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(LotOrder.automatic) { order in
                let result = results[order] ?? SimulationResult()
                HStack {
                    Text(order.label)
                        .fontWeight(order == current ? .semibold : .regular)
                    if order == best {
                        Label("le plus avantageux", systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Text("impôts \(Fmt.eur(result.taxForSale))")
                        .foregroundStyle(.red)
                        .frame(width: 180, alignment: .trailing)
                    Text("net \(Fmt.eur(result.netProceeds))")
                        .fontWeight(.semibold)
                        .frame(width: 180, alignment: .trailing)
                    Button("Choisir") { onSelect(order) }
                        .disabled(order == current)
                }
                .monospacedDigit()
            }
            Text("Pour \(Fmt.qty(quantity)) actions. Vendre d'abord les lots à forte valeur au vesting fait plus de gain d'acquisition (barème après abattement) et moins de plus-value (12,8 % + prélèvements) ; l'écart dépend de ta tranche. À vérifier : l'administration peut retenir le prix moyen des actions plutôt que le lot choisi pour la plus-value.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
