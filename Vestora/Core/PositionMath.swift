import Foundation

/// Vue « valeur » d'un lot, indépendante de SwiftData, pour les calculs et les tests.
struct LotFacts: Hashable, Sendable {
    var id: UUID
    /// Date de l'attribution dont le lot est issu (sert au délai de conservation).
    var grantDate: Date?
    var vestDate: Date
    /// Quantité acquise, telle que saisie (actions d'aujourd'hui, sauf split ultérieur enregistré).
    var rawQuantity: Decimal
    /// Cours de l'action au vesting, en USD.
    var fmvUSD: Decimal?
    /// Taux de change au vesting : nombre d'euros pour 1 $.
    var eurPerUsd: Decimal?
}

/// Vue « valeur » d'une ligne de vente.
struct SaleLineFacts: Hashable, Sendable {
    var saleID: UUID
    var lotID: UUID
    var saleDate: Date
    /// Quantité vendue, telle que saisie.
    var rawQuantity: Decimal
}

/// Problème bloquant l'enregistrement d'une vente.
enum SaleIssue: Hashable, Sendable {
    case noLines
    case invalidPrice
    case invalidRate
    case nonPositiveQuantity(lotID: UUID)
    case lotNotVested(lotID: UUID)
    case lotNotYetSellable(lotID: UUID, sellableFrom: Date)
    case missingVestData(lotID: UUID)
    case exceedsRemaining(lotID: UUID, available: Decimal)

    var message: String {
        switch self {
        case .noLines: "Indique au moins un lot vendu."
        case .invalidPrice: "Le cours de vente doit être supérieur à zéro."
        case .invalidRate: "Le taux de change doit être supérieur à zéro."
        case .nonPositiveQuantity: "Une quantité vendue doit être supérieure à zéro."
        case .lotNotVested: "Un lot n'était pas encore acquis à la date de vente."
        case let .lotNotYetSellable(_, date):
            "Un lot n'était cessible qu'à partir du \(Fmt.date(date)) (2 ans après l'attribution)."
        case .missingVestData: "Un lot n'a pas de cours ou de taux au vesting : complète-le d'abord."
        case let .exceedsRemaining(_, available):
            "Une quantité dépasse ce qui reste dans le lot (\(Fmt.qty(available)) disponibles à cette date)."
        }
    }
}

/// Quantités restantes, valeurs au vesting et contrôles de cohérence des ventes.
enum PositionMath {
    /// Délai minimal entre l'attribution et la cession d'actions gratuites d'un plan qualifié
    /// (période d'acquisition et de conservation cumulées).
    static let minimumYearsFromGrantToSale = 2

    /// Quantité du lot en actions d'aujourd'hui.
    static func currentQuantity(_ lot: LotFacts, splits: [SplitEvent]) -> Decimal {
        lot.rawQuantity * SplitMath.factor(for: lot.vestDate, splits: splits)
    }

    /// Quantité déjà vendue sur ce lot, en actions d'aujourd'hui.
    static func soldCurrentQuantity(
        lotID: UUID,
        lines: [SaleLineFacts],
        splits: [SplitEvent],
        excludingSale: UUID? = nil
    ) -> Decimal {
        lines
            .filter { $0.lotID == lotID && $0.saleID != excludingSale }
            .reduce(Decimal(0)) { $0 + $1.rawQuantity * SplitMath.factor(for: $1.saleDate, splits: splits) }
    }

    /// Quantité restante du lot, en actions d'aujourd'hui.
    static func remainingCurrentQuantity(
        _ lot: LotFacts,
        lines: [SaleLineFacts],
        splits: [SplitEvent],
        excludingSale: UUID? = nil
    ) -> Decimal {
        currentQuantity(lot, splits: splits)
            - soldCurrentQuantity(lotID: lot.id, lines: lines, splits: splits, excludingSale: excludingSale)
    }

    /// Quantité restante exprimée dans les unités en vigueur à `date`.
    static func remainingQuantity(
        _ lot: LotFacts,
        at date: Date,
        lines: [SaleLineFacts],
        splits: [SplitEvent],
        excludingSale: UUID? = nil
    ) -> Decimal {
        let current = remainingCurrentQuantity(lot, lines: lines, splits: splits, excludingSale: excludingSale)
        return current / SplitMath.factor(for: date, splits: splits)
    }

    static func isVested(_ lot: LotFacts, asOf date: Date, calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: lot.vestDate) <= calendar.startOfDay(for: date)
    }

    /// Première date à laquelle le lot peut être vendu : le vesting,
    /// et au plus tôt 2 ans après l'attribution.
    static func sellableDate(_ lot: LotFacts, calendar: Calendar = .current) -> Date {
        guard let grantDate = lot.grantDate,
              let holdingEnd = calendar.date(byAdding: .year, value: minimumYearsFromGrantToSale, to: grantDate)
        else { return lot.vestDate }
        return max(lot.vestDate, holdingEnd)
    }

    static func isSellable(_ lot: LotFacts, asOf date: Date, calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: sellableDate(lot, calendar: calendar)) <= calendar.startOfDay(for: date)
    }

    /// Cours au vesting en USD, ramené à une action d'aujourd'hui.
    static func vestPriceUSDPerCurrentShare(_ lot: LotFacts, splits: [SplitEvent]) -> Decimal? {
        guard let fmv = lot.fmvUSD, fmv > 0 else { return nil }
        return fmv / SplitMath.factor(for: lot.vestDate, splits: splits)
    }

    /// Valeur au vesting en €, pour une action d'aujourd'hui : base du gain d'acquisition.
    static func vestValueEURPerCurrentShare(_ lot: LotFacts, splits: [SplitEvent]) -> Decimal? {
        guard let usd = vestPriceUSDPerCurrentShare(lot, splits: splits),
              let rate = lot.eurPerUsd, rate > 0 else { return nil }
        return usd * rate
    }

    /// Produit brut d'une vente en €.
    static func grossProceedsEUR(rawQuantity: Decimal, priceUSD: Decimal, eurPerUsd: Decimal) -> Decimal {
        rawQuantity * priceUSD * eurPerUsd
    }

    /// Contrôle une vente avant enregistrement.
    /// - Parameters:
    ///   - allocations: quantités vendues par lot.
    ///   - existingLines: toutes les lignes de vente déjà enregistrées.
    ///   - editingSale: identifiant de la vente modifiée, dont les lignes actuelles sont ignorées.
    static func validateSale(
        saleDate: Date,
        priceUSD: Decimal,
        eurPerUsd: Decimal,
        allocations: [UUID: Decimal],
        lots: [LotFacts],
        existingLines: [SaleLineFacts],
        splits: [SplitEvent],
        editingSale: UUID? = nil
    ) -> [SaleIssue] {
        var issues: [SaleIssue] = []
        if priceUSD <= 0 { issues.append(.invalidPrice) }
        if eurPerUsd <= 0 { issues.append(.invalidRate) }

        let used = allocations.filter { $0.value != 0 }
        if used.isEmpty { issues.append(.noLines) }

        let byID = Dictionary(uniqueKeysWithValues: lots.map { ($0.id, $0) })
        for (lotID, quantity) in used.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let lot = byID[lotID] else { continue }
            if quantity < 0 {
                issues.append(.nonPositiveQuantity(lotID: lotID))
                continue
            }
            if !isVested(lot, asOf: saleDate) {
                issues.append(.lotNotVested(lotID: lotID))
                continue
            }
            if !isSellable(lot, asOf: saleDate) {
                issues.append(.lotNotYetSellable(lotID: lotID, sellableFrom: sellableDate(lot)))
            }
            if vestValueEURPerCurrentShare(lot, splits: splits) == nil {
                issues.append(.missingVestData(lotID: lotID))
            }
            let available = remainingQuantity(
                lot, at: saleDate, lines: existingLines, splits: splits, excludingSale: editingSale
            )
            if quantity > available {
                issues.append(.exceedsRemaining(lotID: lotID, available: available))
            }
        }
        return issues
    }

    /// Répartit une quantité totale sur les lots cessibles, du plus ancien au plus récent.
    static func allocateOldestFirst(
        total: Decimal,
        saleDate: Date,
        lots: [LotFacts],
        existingLines: [SaleLineFacts],
        splits: [SplitEvent],
        editingSale: UUID? = nil
    ) -> [UUID: Decimal] {
        var left = total
        var result: [UUID: Decimal] = [:]
        let eligible = lots
            .filter {
                isVested($0, asOf: saleDate)
                    && isSellable($0, asOf: saleDate)
                    && vestValueEURPerCurrentShare($0, splits: splits) != nil
            }
            .sorted { $0.vestDate < $1.vestDate }
        for lot in eligible where left > 0 {
            let available = remainingQuantity(
                lot, at: saleDate, lines: existingLines, splits: splits, excludingSale: editingSale
            )
            guard available > 0 else { continue }
            let take = min(available, left)
            result[lot.id] = take
            left -= take
        }
        return result
    }
}
