import Foundation
import Testing

@Suite("Tableau de bord")
struct PortfolioTests {
    let grantDate = day(2025, 1, 15)
    var lotA: LotFacts { LotFacts(id: UUID(), grantDate: grantDate, vestDate: day(2026, 1, 15), rawQuantity: 100, fmvUSD: 300, eurPerUsd: dec("0.9")) }
    var lotB: LotFacts { LotFacts(id: UUID(), grantDate: grantDate, vestDate: day(2026, 4, 15), rawQuantity: 50) }
    var lotC: LotFacts { LotFacts(id: UUID(), grantDate: grantDate, vestDate: day(2027, 4, 15), rawQuantity: 50) }

    @Test func syntheseDesActionsDetenues() {
        let snapshot = PortfolioSnapshot.compute(lots: [lotA, lotB, lotC], lines: [], splits: [], asOf: day(2026, 11, 3))
        #expect(snapshot.ownedShares == 150)
        #expect(snapshot.sellableShares == 0)
        #expect(snapshot.ownedVestValueEUR == 27_000)
        #expect(snapshot.ownedSharesWithoutVestValue == 50)
        #expect(snapshot.averageVestValueEUR == 270)
        #expect(snapshot.breakdown.upcoming == 50)
    }

    @Test func actionsVenduesExclues() {
        let a = lotA
        let line = SaleLineFacts(saleID: UUID(), lotID: a.id, saleDate: day(2027, 2, 1), rawQuantity: 40)
        let snapshot = PortfolioSnapshot.compute(lots: [a], lines: [line], splits: [], asOf: day(2027, 3, 1))
        #expect(snapshot.ownedShares == 60)
        #expect(snapshot.sellableShares == 60)
        #expect(abs(snapshot.sellableVestValueEUR - 16_200) < dec("0.01"))
    }

    @Test func prochainesEcheances() {
        let lots = [lotA, lotB, lotC].map { PortfolioLot(lot: $0, grantLabel: "Attribution n° 1") }
        let events = PortfolioSnapshot.upcomingEvents(lots: lots, lines: [], splits: [], asOf: day(2026, 11, 3))
        #expect(events.count == 2)
        // Les lots A et B deviennent cessibles le même jour (2 ans après l'attribution) : un seul événement.
        #expect(events[0].kind == .becomesSellable)
        #expect(events[0].quantity == 150)
        #expect(Calendar.current.isDate(events[0].date, inSameDayAs: day(2027, 1, 15)))
        // Le lot C est cessible dès son vesting : seul le vesting apparaît.
        #expect(events[1].kind == .vest)
        #expect(events[1].quantity == 50)
    }
}
