import AppKit
import Charts
import SwiftData
import SwiftUI

/// Vue d'ensemble : valeur des actions, gains latents, cours de l'action et prochaines échéances.
struct DashboardView: View {
    @Environment(MarketStore.self) private var market
    @Query(sort: \Grant.grantDate) private var grants: [Grant]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]
    @Query private var allLines: [SaleLine]
    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]
    @Query private var profiles: [TaxYearProfile]
    @Query private var parameters: [TaxYearParameters]

    @AppStorage("dashboard.chartRange") private var chartRange: ChartRange = .oneYear

    private var splits: [SplitEvent] { actions.splitEvents }
    private var lineFacts: [SaleLineFacts] { allLines.compactMap(\.facts) }

    var body: some View {
        let lots = grants.flatMap(\.lots)
        let snapshot = PortfolioSnapshot.compute(lots: lots.map(\.facts), lines: lineFacts, splits: splits, asOf: .now)
        let events = PortfolioSnapshot.upcomingEvents(
            lots: lots.map { PortfolioLot(lot: $0.facts, grantLabel: Self.label(of: $0.grant)) },
            lines: lineFacts, splits: splits, asOf: .now
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                QuoteBanner()

                if grants.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune attribution", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Importe ou saisis tes attributions dans l'écran Lots pour voir leur valeur ici.")
                    }
                } else {
                    KeyFiguresRow(
                        snapshot: snapshot,
                        priceEUR: market.sharePriceEUR,
                        soldEUR: sales.filter { !$0.isIncomplete }.reduce(Decimal(0)) { $0 + $1.grossProceedsEUR }
                    )

                    PanelCard("Cours \(market.stock.map { "de \($0.displayName)" } ?? "de l'action")", systemImage: "chart.xyaxis.line", fill: Color.gray.opacity(0.07)) {
                        RangeButtons(selection: $chartRange)
                    } content: {
                        PriceChart(
                            points: chartRange.isIntraday
                                ? (market.intraday[chartRange] ?? [])
                                : market.history.filter { $0.date >= chartRange.startDate(from: .now) },
                            vests: chartRange.isIntraday ? [] : vestMarkers(lots, from: chartRange.startDate(from: .now)),
                            error: chartRange.isIntraday ? market.intradayError : (market.history.isEmpty ? market.historyError : nil),
                            hasKey: market.hasAPIKey,
                            intraday: chartRange.isIntraday
                        )
                    }
                    .task(id: chartRange) {
                        if chartRange.isIntraday { await market.loadIntraday(chartRange) }
                    }

                    Grid(horizontalSpacing: 20, verticalSpacing: 20) {
                        GridRow {
                            PanelCard("Prochaines échéances", systemImage: "calendar") {
                                EventsList(events: events, priceEUR: market.sharePriceEUR)
                            }
                            PanelCard("Par attribution", systemImage: "square.stack.3d.up") {
                                GrantsList(grants: grants.reversed(), lines: lineFacts, splits: splits, priceEUR: market.sharePriceEUR)
                            }
                            PanelCard("Ventes réalisées", systemImage: "arrow.up.right.circle") {
                                RealizedSalesList(sales: sales, taxByYear: taxByYear())
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Tableau de bord")
    }

    /// Impôts dus au titre des ventes de chaque année, comme dans l'écran Fiscalité.
    private func taxByYear() -> [Int: TaxResult] {
        let facts = sales.map(\.saleFacts)
        var result: [Int: TaxResult] = [:]
        for year in Set(sales.map { TaxYear.year(of: $0.saleDate) }) {
            let preparation = TaxYear.prepare(sales: facts, year: year, splits: splits)
            let rules = parameters.first { $0.year == year }?.rules ?? TaxRules.defaults(for: year)
            let household = profiles.first { $0.year == year }?.household(rules: rules)
                ?? Household(netTaxableIncome: 0, parts: 1, isCouple: false)
            result[year] = TaxEngine.compute(sales: preparation.shares, household: household, rules: rules)
        }
        return result
    }

    /// Cours au vesting des lots acquis, pour les repères du graphique.
    private func vestMarkers(_ lots: [VestLot], from start: Date) -> [PricePoint] {
        lots.compactMap { lot in
            guard lot.vestDate >= start, lot.vestDate <= .now,
                  let price = PositionMath.vestPriceUSDPerCurrentShare(lot.facts, splits: splits) else { return nil }
            return PricePoint(date: lot.vestDate, close: price)
        }
    }

    static func label(of grant: Grant?) -> String {
        guard let grant else { return "Sans attribution" }
        return grant.grantNumber.isEmpty ? "Attribution du \(Fmt.date(grant.grantDate))" : "Attribution n° \(grant.grantNumber)"
    }
}

// MARK: - Cours du moment

/// Cours de l'action, taux €/$ et date du jour, sur fond teinté.
private struct QuoteBanner: View {
    @Environment(MarketStore.self) private var market

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .center, spacing: 28) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(market.symbolLabel)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(market.quote.map { Fmt.usd($0.price) } ?? "—")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        if let ratio = market.quote?.changeRatio {
                            Text(Fmt.percent(ratio))
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(ratio >= 0 ? .green : .red)
                        }
                    }
                }
                Divider().frame(height: 44)
                figure("Une action", market.sharePriceEUR.map { Fmt.eurPublic($0) } ?? "—")
                Divider().frame(height: 44)
                figure("Taux de change" + (market.rate.map { " (\($0.source.label))" } ?? ""),
                       market.rate.map { "1 € = \(Fmt.rate($0.usdPerEur)) $" } ?? "—")
                Divider().frame(height: 44)
                figure("Bourse de New York", sessionHours(on: context.date))
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Fmt.locale)))
                        .font(.title3.weight(.medium))
                    Text(context.date.formatted(.dateTime.hour().minute().locale(Fmt.locale)))
                        .font(.title3)
                    if let quote = market.quote {
                        Text("cours de \(Fmt.moment(quote.quotedAt, now: context.date))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .monospacedDigit()
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor.opacity(0.3)))
        }
    }

    private static let paris = TimeZone(identifier: "Europe/Paris")!

    /// Horaires de la séance du jour, en heure française : « 15:30 – 22:00 », ou « 14:30 – 21:00 »
    /// quand un seul des deux pays est passé à l'heure d'été ou d'hiver.
    private func sessionHours(on date: Date) -> String {
        let session = MarketHours.regularSession(on: date)
        var style = Date.FormatStyle.dateTime.hour().minute().locale(Fmt.locale)
        style.timeZone = Self.paris
        return "\(session.open.formatted(style)) – \(session.close.formatted(style))"
    }

    private func figure(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
        }
    }
}

// MARK: - Chiffres clés

private struct KeyFiguresRow: View {
    let snapshot: PortfolioSnapshot
    let priceEUR: Decimal?
    /// Produit brut des ventes réalisées, en €.
    let soldEUR: Decimal

    var body: some View {
        let owned = priceEUR.map { snapshot.ownedShares * $0 }
        let sellable = priceEUR.map { snapshot.sellableShares * $0 }
        let holding = priceEUR.map { snapshot.breakdown.holding * $0 }
        let upcoming = priceEUR.map { snapshot.breakdown.upcoming * $0 }
        let total = owned.flatMap { owned in upcoming.map { soldEUR + owned + $0 } }
        // Hausse des actions détenues depuis leur vesting (seulement celles dont le cours au vesting est connu).
        let valuedShares = snapshot.ownedShares - snapshot.ownedSharesWithoutVestValue
        let sinceVest: Decimal? = {
            guard let priceEUR, snapshot.ownedVestValueEUR > 0 else { return nil }
            return (valuedShares * priceEUR - snapshot.ownedVestValueEUR) / snapshot.ownedVestValueEUR
        }()

        WeightedRow(weights: [1, 1, 2, 1], spacing: 14) {
                ValueTile(title: "Valeur totale", value: total.map(Fmt.eur) ?? "—",
                          caption: "\(Fmt.qty(snapshot.breakdown.total)) actions : vendues, détenues et à venir",
                          emphasized: true)
                ValueTile(title: "Déjà vendues", value: Fmt.eur(soldEUR),
                          caption: "\(Fmt.qty(snapshot.breakdown.sold)) actions, produit brut des ventes",
                          tint: HoldingStatus.sold.color)
                // Détenues = en conservation + cessibles : la tuile couvre les deux autres.
                VStack(spacing: 8) {
                    ValueTile(title: "Détenues", value: owned.map(Fmt.eur) ?? "—",
                              caption: "\(Fmt.qty(snapshot.ownedShares)) actions"
                                  + (sinceVest.map { " · \(Fmt.percent($0)) depuis le vesting" } ?? ""),
                              tint: .teal, compact: true)
                    HStack(spacing: 8) {
                        ValueTile(title: "En conservation", value: holding.map(Fmt.eur) ?? "—",
                                  caption: "\(Fmt.qty(snapshot.breakdown.holding)) actions, pas encore vendables",
                                  tint: HoldingStatus.holding.color, minWidth: 120, compact: true)
                        ValueTile(title: "Cessibles", value: sellable.map(Fmt.eur) ?? "—",
                                  caption: "\(Fmt.qty(snapshot.sellableShares)) actions, vendables aujourd'hui",
                                  tint: HoldingStatus.sellable.color, minWidth: 120, compact: true)
                    }
                }
                ValueTile(title: "À venir", value: upcoming.map(Fmt.eur) ?? "—",
                          caption: "\(Fmt.qty(snapshot.breakdown.upcoming)) actions encore à acquérir",
                          tint: .gray)
        }
    }
}

/// Rangée sur toute la largeur, chaque élément recevant une part proportionnelle à son poids,
/// et tous à la hauteur du plus haut.
private struct WeightedRow: Layout {
    var weights: [CGFloat]
    var spacing: CGFloat

    private func widths(total: CGFloat, count: Int) -> [CGFloat] {
        let used = (0..<count).map { $0 < weights.count ? weights[$0] : 1 }
        let sum = used.reduce(0, +)
        let available = max(0, total - spacing * CGFloat(max(count - 1, 0)))
        return used.map { available * $0 / max(sum, 1) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 1000
        let columns = widths(total: width, count: subviews.count)
        let height = zip(subviews, columns).map { subview, column in
            subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = widths(total: bounds.width, count: subviews.count)
        var x = bounds.minX
        for (subview, column) in zip(subviews, columns) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: column, height: bounds.height))
            x += column + spacing
        }
    }
}

// MARK: - Graphique

/// Choix de la période, en boutons simples.
/// Un sélecteur à segments faisait boucler l'accessibilité de macOS au lancement (app figée).
private struct RangeButtons: View {
    @Binding var selection: ChartRange

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ChartRange.allCases) { range in
                Button {
                    selection = range
                } label: {
                    Text(range.label)
                        .font(.callout.weight(range == selection ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .foregroundStyle(range == selection ? Color.white : Color.primary)
                        .background(range == selection ? Color.accentColor : Color.secondary.opacity(0.12),
                                    in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct PriceChart: View {
    let points: [PricePoint]
    let vests: [PricePoint]
    let error: String?
    let hasKey: Bool
    var intraday = false

    @State private var selected: Date?

    /// Bas de l'axe : un peu sous le plus bas de la période (l'aire ne descend pas jusqu'à 0).
    private var floor: Double {
        let low = points.map { double($0.close) }.min() ?? 0
        let high = points.map { double($0.close) }.max() ?? 0
        return max(0, low - (high - low) * 0.08)
    }

    private func double(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }

    private var selectedPoint: PricePoint? {
        guard let selected else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    private var change: Decimal? {
        guard let first = points.first?.close, let last = points.last?.close, first > 0 else { return nil }
        return (last - first) / first
    }

    var body: some View {
        if points.isEmpty {
            Text(hasKey
                 ? (error.map { "Historique indisponible : \($0)" } ?? "Lecture de l'historique…")
                 : "Ajoute ta clé Twelve Data dans les Réglages pour afficher l'historique du cours.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    if let change {
                        Text("\(Fmt.percent(change)) sur la période")
                            .foregroundStyle(change >= 0 ? .green : .red)
                    }
                    if !vests.isEmpty {
                        HStack(spacing: 5) {
                            Circle().fill(.orange).frame(width: 8, height: 8)
                            Text("cours de tes vestings").foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let point = selectedPoint {
                        Text("\(intraday ? Fmt.moment(point.date, now: .distantPast) : Fmt.date(point.date)) : \(Fmt.usd(point.close))")
                            .monospacedDigit()
                    }
                }
                .font(.callout)

                Chart {
                    ForEach(points) { point in
                        AreaMark(x: .value("Date", point.date),
                                 yStart: .value("Bas", floor),
                                 yEnd: .value("Cours", double(point.close)))
                            .foregroundStyle(
                                LinearGradient(colors: [Color.accentColor.opacity(0.25), Color.accentColor.opacity(0.02)],
                                               startPoint: .top, endPoint: .bottom)
                            )
                        LineMark(x: .value("Date", point.date), y: .value("Cours", double(point.close)))
                            .foregroundStyle(Color.accentColor)
                            .lineStyle(StrokeStyle(lineWidth: 1.8))
                    }
                    ForEach(Array(vests.enumerated()), id: \.offset) { _, vest in
                        PointMark(x: .value("Date", vest.date), y: .value("Cours", double(vest.close)))
                            .foregroundStyle(.orange)
                            .symbolSize(40)
                    }
                    if let point = selectedPoint {
                        RuleMark(x: .value("Date", point.date))
                            .foregroundStyle(.secondary.opacity(0.5))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let price = value.as(Double.self) {
                                Text("\(Int(price)) $")
                            }
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXSelection(value: $selected)
                .frame(height: 260)
            }
        }
    }
}

// MARK: - Échéances et attributions

private struct EventsList: View {
    let events: [PortfolioEvent]
    let priceEUR: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if events.isEmpty {
                Text("Aucune échéance à venir.")
                    .foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                let tint: Color = event.kind == .vest ? .blue : .green
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: event.kind == .vest ? "gift" : "lock.open")
                        .foregroundStyle(event.kind == .vest ? Color.blue : Color.green)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.kind == .vest
                             ? "Vesting de \(Fmt.qty(event.quantity)) actions"
                             : "\(Fmt.qty(event.quantity)) actions deviennent cessibles")
                        Text("\(Fmt.longDate(event.date)) · \(event.grantLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let priceEUR {
                        Text(Fmt.eur(event.quantity * priceEUR))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .help("Valeur au cours du moment")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)))
            }
        }
    }
}

private struct GrantsList: View {
    let grants: [Grant]
    let lines: [SaleLineFacts]
    let splits: [SplitEvent]
    let priceEUR: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(grants) { grant in
                let breakdown = StatusBreakdown.compute(
                    lots: grant.lots.map(\.facts), lines: lines, splits: splits, asOf: .now
                )
                let tint = breakdown.dominantTint
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(DashboardView.label(of: grant))
                            .fontWeight(.medium)
                        Text(Fmt.date(grant.grantDate))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let priceEUR {
                            Text(Fmt.eur((breakdown.sellable + breakdown.holding) * priceEUR))
                                .monospacedDigit()
                                .help("Valeur des actions détenues de cette attribution")
                        }
                    }
                    if breakdown.total > 0 {
                        StatusBreakdownBar(breakdown: breakdown)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)))
            }
        }
    }
}

/// Ventes passées, regroupées par année, avec l'impôt estimé de l'année.
private struct RealizedSalesList: View {
    let sales: [Sale]
    let taxByYear: [Int: TaxResult]

    private var years: [Int] {
        Set(sales.map { TaxYear.year(of: $0.saleDate) }).sorted(by: >)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sales.isEmpty {
                Text("Aucune vente enregistrée.")
                    .foregroundStyle(.secondary)
            }
            ForEach(years, id: \.self) { year in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(year))
                            .font(.headline)
                        Spacer()
                        if let result = taxByYear[year], result.grossProceeds > 0 {
                            let fxGain = sales.filter { TaxYear.year(of: $0.saleDate) == year }
                                .reduce(Decimal(0)) { $0 + $1.fxGainEUR }
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("net \(Fmt.eur(result.netProceeds + fxGain))")
                                    .fontWeight(.semibold)
                                Text("impôts \(Fmt.eur(result.totalTax))")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .monospacedDigit()
                            .help("Après frais et impôts, selon l'écran Fiscalité de \(String(year))")
                        }
                    }
                    ForEach(sales.filter { TaxYear.year(of: $0.saleDate) == year }) { sale in
                        let tint: Color = sale.isIncomplete ? .orange : .accentColor
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.longDate(sale.saleDate))
                                Text(sale.isIncomplete
                                     ? "\(Fmt.qty(sale.totalRawQuantity)) actions · cours ou taux à compléter"
                                     : "\(Fmt.qty(sale.totalRawQuantity)) actions à \(Fmt.usd(sale.priceUSD))")
                                    .font(.caption)
                                    .foregroundStyle(sale.isIncomplete ? Color.orange : Color.secondary)
                            }
                            Spacer()
                            if !sale.isIncomplete {
                                Text(Fmt.eur(sale.grossProceedsEUR))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .help("Produit brut")
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.25)))
                    }
                }
                if year != years.last { Divider() }
            }
        }
    }
}
