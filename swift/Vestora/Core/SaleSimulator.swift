import Foundation

/// Lot pouvant être vendu à la date simulée.
struct SellableLot: Identifiable, Hashable, Sendable {
    var lot: LotFacts
    var grantLabel: String
    /// Actions encore détenues et cessibles, en actions d'aujourd'hui.
    var available: Decimal
    /// Valeur au vesting d'une action, en € (vide si le cours ou le taux manque).
    var vestValueEUR: Decimal?

    var id: UUID { lot.id }
}

/// Ordre dans lequel les lots sont vendus.
enum LotOrder: String, CaseIterable, Identifiable, Sendable {
    case oldestFirst
    case highestVestValueFirst
    case lowestVestValueFirst
    case manual

    var id: Self { self }

    var label: String {
        switch self {
        case .oldestFirst: "Plus anciens d'abord"
        case .highestVestValueFirst: "Valeur au vesting la plus haute"
        case .lowestVestValueFirst: "Valeur au vesting la plus basse"
        case .manual: "Choix manuel"
        }
    }

    static let automatic: [LotOrder] = [.oldestFirst, .highestVestValueFirst, .lowestVestValueFirst]
}

/// Une ligne de la vente simulée.
struct SimulatedLine: Identifiable, Hashable, Sendable {
    var lot: SellableLot
    var quantity: Decimal
    var vestValueEUR: Decimal
    var salePriceEUR: Decimal
    var feesEUR: Decimal

    var id: UUID { lot.id }
    var proceeds: Decimal { quantity * salePriceEUR }
    /// Gain d'acquisition de la ligne (valeur au vesting), avant imputation d'une moins-value.
    var acquisitionGain: Decimal { quantity * vestValueEUR }
    /// Plus-value (positive) ou moins-value (négative) de cession, frais déduits.
    var capitalGain: Decimal { proceeds - feesEUR - acquisitionGain }
}

/// Résultat d'une simulation.
struct SimulationResult: Sendable {
    var lines: [SimulatedLine] = []
    var quantity: Decimal = 0
    var grossProceeds: Decimal = 0
    var fees: Decimal = 0
    /// Impôts de l'année sans la vente simulée (ventes déjà faites seulement), et avec.
    var yearWithout = TaxResult()
    var yearWith = TaxResult()
    /// Lots sans cours ou taux au vesting, exclus.
    var excludedLots: [SellableLot] = []

    /// Impôts supplémentaires dus du fait de la vente simulée.
    var taxForSale: Decimal { yearWith.totalTax - yearWithout.totalTax }
    var netProceeds: Decimal { grossProceeds - fees - taxForSale }
    var effectiveRate: Decimal { grossProceeds > 0 ? taxForSale / grossProceeds : 0 }

    var incomeTax: Decimal { yearWith.incomeTax - yearWithout.incomeTax }
    var socialCharges: Decimal { yearWith.socialCharges - yearWithout.socialCharges }
    var highIncome: Decimal { (yearWith.cehr + yearWith.cdhr) - (yearWithout.cehr + yearWithout.cdhr) }
    /// Seuil de 300 000 € encore disponible avant la vente.
    func thresholdLeft(rules: TaxRules) -> Decimal {
        max(0, rules.acquisitionGainThreshold - yearWithout.acquisitionGain)
    }
}

enum SaleSimulator {
    /// Lots cessibles à `date`, avec les actions restantes.
    static func sellableLots(_ lots: [PortfolioLot], lines: [SaleLineFacts], splits: [SplitEvent], asOf date: Date) -> [SellableLot] {
        lots.compactMap { item in
            let lot = item.lot
            guard PositionMath.isVested(lot, asOf: date), PositionMath.isSellable(lot, asOf: date) else { return nil }
            let remaining = PositionMath.remainingCurrentQuantity(lot, lines: lines, splits: splits)
            guard remaining > 0 else { return nil }
            return SellableLot(lot: lot, grantLabel: item.grantLabel, available: remaining,
                               vestValueEUR: PositionMath.vestValueEURPerCurrentShare(lot, splits: splits))
        }
        .sorted { $0.lot.vestDate < $1.lot.vestDate }
    }

    /// Répartit `quantity` actions entre les lots, dans l'ordre demandé (lots sans valeur au vesting ignorés).
    static func allocate(_ quantity: Decimal, among lots: [SellableLot], order: LotOrder) -> [(SellableLot, Decimal)] {
        let valued = lots.filter { $0.vestValueEUR != nil }
        let ordered: [SellableLot]
        switch order {
        case .oldestFirst, .manual:
            ordered = valued.sorted { $0.lot.vestDate < $1.lot.vestDate }
        case .highestVestValueFirst:
            ordered = valued.sorted { ($0.vestValueEUR ?? 0, $1.lot.vestDate) > ($1.vestValueEUR ?? 0, $0.lot.vestDate) }
        case .lowestVestValueFirst:
            ordered = valued.sorted { ($0.vestValueEUR ?? 0, $0.lot.vestDate) < ($1.vestValueEUR ?? 0, $1.lot.vestDate) }
        }
        var left = max(0, quantity)
        var result: [(SellableLot, Decimal)] = []
        for lot in ordered where left > 0 {
            let take = min(left, lot.available)
            result.append((lot, take))
            left -= take
        }
        return result
    }

    /// Simule la vente des quantités données, avec les ventes déjà faites dans l'année.
    static func simulate(
        allocations: [(SellableLot, Decimal)],
        priceUSD: Decimal,
        eurPerUsd: Decimal,
        feesUSD: Decimal = 0,
        otherFeesEUR: Decimal = 0,
        yearSales: [SoldShares],
        household: Household,
        rules: TaxRules
    ) -> SimulationResult {
        var result = SimulationResult()
        let salePriceEUR = priceUSD * eurPerUsd
        let used = allocations.filter { $0.1 > 0 }
        let total = used.reduce(Decimal(0)) { $0 + $1.1 }
        let fees = feesUSD * eurPerUsd + otherFeesEUR
        for (lot, quantity) in used {
            guard let vestValue = lot.vestValueEUR else {
                result.excludedLots.append(lot)
                continue
            }
            result.lines.append(SimulatedLine(
                lot: lot, quantity: quantity, vestValueEUR: vestValue, salePriceEUR: salePriceEUR,
                feesEUR: total > 0 ? fees * quantity / total : 0
            ))
        }
        result.quantity = result.lines.reduce(0) { $0 + $1.quantity }
        result.grossProceeds = result.lines.reduce(0) { $0 + $1.proceeds }
        result.fees = result.lines.reduce(0) { $0 + $1.feesEUR }
        let simulated = result.lines.map {
            SoldShares(quantity: $0.quantity, vestValueEUR: $0.vestValueEUR, salePriceEUR: $0.salePriceEUR, feesEUR: $0.feesEUR)
        }
        result.yearWithout = TaxEngine.compute(sales: yearSales, household: household, rules: rules)
        result.yearWith = TaxEngine.compute(sales: yearSales + simulated, household: household, rules: rules)
        return result
    }

    /// Plus petit nombre entier d'actions dont le net atteint `targetNet` (vide si inatteignable).
    static func quantity(
        forNet targetNet: Decimal,
        lots: [SellableLot],
        order: LotOrder,
        priceUSD: Decimal,
        eurPerUsd: Decimal,
        feesUSD: Decimal = 0,
        otherFeesEUR: Decimal = 0,
        yearSales: [SoldShares],
        household: Household,
        rules: TaxRules
    ) -> Decimal? {
        func net(_ quantity: Decimal) -> Decimal {
            simulate(allocations: allocate(quantity, among: lots, order: order), priceUSD: priceUSD, eurPerUsd: eurPerUsd,
                     feesUSD: feesUSD, otherFeesEUR: otherFeesEUR, yearSales: yearSales,
                     household: household, rules: rules).netProceeds
        }
        let maximum = lots.filter { $0.vestValueEUR != nil }.reduce(Decimal(0)) { $0 + $1.available }
        var high = NSDecimalNumber(decimal: maximum).intValue
        guard targetNet > 0, high > 0, net(Decimal(high)) >= targetNet else { return nil }
        var low = 0
        while low < high {
            let mid = (low + high) / 2
            if net(Decimal(mid)) >= targetNet { high = mid } else { low = mid + 1 }
        }
        return Decimal(high)
    }
}
