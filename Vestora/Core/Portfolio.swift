import Foundation

/// Un lot vu par le tableau de bord : le lot, et l'attribution dont il provient.
struct PortfolioLot: Sendable {
    var lot: LotFacts
    var grantLabel: String
}

/// Événement à venir : un vesting, ou des actions qui deviennent cessibles.
struct PortfolioEvent: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case vest
        case becomesSellable
    }

    var id: String { "\(kind)-\(lotID)" }
    var kind: Kind
    var date: Date
    var quantity: Decimal
    var grantLabel: String
    var lotID: UUID
}

/// Synthèse des actions détenues, au cours et au taux du moment.
struct PortfolioSnapshot: Sendable {
    var breakdown = StatusBreakdown()
    /// Actions acquises et non vendues, en actions d'aujourd'hui.
    var ownedShares: Decimal = 0
    /// Valeur au vesting des actions détenues (gain d'acquisition latent), en €.
    var ownedVestValueEUR: Decimal = 0
    /// Actions détenues dont le cours ou le taux au vesting manque (exclues du gain latent).
    var ownedSharesWithoutVestValue: Decimal = 0
    /// Actions cessibles, et leur valeur au vesting.
    var sellableShares: Decimal = 0
    var sellableVestValueEUR: Decimal = 0

    /// Valeur au vesting moyenne d'une action détenue.
    var averageVestValueEUR: Decimal? {
        let valued = ownedShares - ownedSharesWithoutVestValue
        return valued > 0 ? ownedVestValueEUR / valued : nil
    }

    static func compute(lots: [LotFacts], lines: [SaleLineFacts], splits: [SplitEvent], asOf date: Date) -> PortfolioSnapshot {
        var snapshot = PortfolioSnapshot()
        snapshot.breakdown = StatusBreakdown.compute(lots: lots, lines: lines, splits: splits, asOf: date)
        for lot in lots where PositionMath.isVested(lot, asOf: date) {
            let remaining = max(0, PositionMath.remainingCurrentQuantity(lot, lines: lines, splits: splits))
            guard remaining > 0 else { continue }
            snapshot.ownedShares += remaining
            let sellable = PositionMath.isSellable(lot, asOf: date)
            if sellable { snapshot.sellableShares += remaining }
            if let perShare = PositionMath.vestValueEURPerCurrentShare(lot, splits: splits) {
                snapshot.ownedVestValueEUR += remaining * perShare
                if sellable { snapshot.sellableVestValueEUR += remaining * perShare }
            } else {
                snapshot.ownedSharesWithoutVestValue += remaining
            }
        }
        return snapshot
    }

    /// Prochains vestings et passages en cessible, du plus proche au plus lointain.
    static func upcomingEvents(lots: [PortfolioLot], lines: [SaleLineFacts], splits: [SplitEvent],
                               asOf date: Date, limit: Int = 8, calendar: Calendar = .current) -> [PortfolioEvent] {
        let today = calendar.startOfDay(for: date)
        var events: [PortfolioEvent] = []
        for item in lots {
            let lot = item.lot
            let quantity = PositionMath.currentQuantity(lot, splits: splits)
            if calendar.startOfDay(for: lot.vestDate) > today {
                events.append(PortfolioEvent(kind: .vest, date: lot.vestDate, quantity: quantity,
                                             grantLabel: item.grantLabel, lotID: lot.id))
            }
            let sellableDate = PositionMath.sellableDate(lot, calendar: calendar)
            // Seulement si la date de cession est distincte du vesting (période de conservation).
            if calendar.startOfDay(for: sellableDate) > today,
               calendar.startOfDay(for: sellableDate) > calendar.startOfDay(for: lot.vestDate) {
                let remaining = max(0, PositionMath.remainingCurrentQuantity(lot, lines: lines, splits: splits))
                if remaining > 0 {
                    events.append(PortfolioEvent(kind: .becomesSellable, date: sellableDate, quantity: remaining,
                                                 grantLabel: item.grantLabel, lotID: lot.id))
                }
            }
        }
        // Les lots d'une même attribution qui deviennent cessibles le même jour sont regroupés.
        var merged: [PortfolioEvent] = []
        for event in events.sorted(by: { $0.date < $1.date }) {
            if let index = merged.firstIndex(where: {
                $0.kind == event.kind && $0.grantLabel == event.grantLabel
                    && calendar.isDate($0.date, inSameDayAs: event.date)
            }) {
                merged[index].quantity += event.quantity
            } else {
                merged.append(event)
            }
        }
        return Array(merged.prefix(limit))
    }
}
