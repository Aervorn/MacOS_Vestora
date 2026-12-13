import Foundation

/// Statut d'une action attribuée, à une date donnée.
enum HoldingStatus: CaseIterable, Identifiable, Sendable {
    /// Déjà vendue.
    case sold
    /// Acquise et vendable.
    case sellable
    /// Acquise, mais encore en période de conservation (moins de 2 ans après l'attribution).
    case holding
    /// Pas encore acquise (vesting à venir).
    case upcoming

    var id: Self { self }

    var label: String {
        switch self {
        case .sold: "Vendues"
        case .sellable: "Cessibles"
        case .holding: "En conservation"
        case .upcoming: "À venir"
        }
    }
}

/// Répartition des actions d'une attribution entre les quatre statuts, en actions d'aujourd'hui.
struct StatusBreakdown: Equatable, Sendable {
    var sold: Decimal = 0
    var sellable: Decimal = 0
    var holding: Decimal = 0
    var upcoming: Decimal = 0

    var total: Decimal { sold + sellable + holding + upcoming }

    func quantity(_ status: HoldingStatus) -> Decimal {
        switch status {
        case .sold: sold
        case .sellable: sellable
        case .holding: holding
        case .upcoming: upcoming
        }
    }

    /// Statut qui regroupe le plus d'actions (vide si aucune action).
    var dominant: HoldingStatus? {
        guard total > 0 else { return nil }
        return HoldingStatus.allCases.max { quantity($0) < quantity($1) }
    }

    /// Part du statut dans le total, entre 0 et 1.
    func share(_ status: HoldingStatus) -> Decimal {
        total > 0 ? quantity(status) / total : 0
    }

    static func compute(
        lots: [LotFacts],
        lines: [SaleLineFacts],
        splits: [SplitEvent],
        asOf date: Date
    ) -> StatusBreakdown {
        var result = StatusBreakdown()
        for lot in lots {
            let current = PositionMath.currentQuantity(lot, splits: splits)
            guard PositionMath.isVested(lot, asOf: date) else {
                result.upcoming += current
                continue
            }
            let remaining = max(Decimal(0), PositionMath.remainingCurrentQuantity(lot, lines: lines, splits: splits))
            result.sold += current - remaining
            if PositionMath.isSellable(lot, asOf: date) {
                result.sellable += remaining
            } else {
                result.holding += remaining
            }
        }
        return result
    }
}
