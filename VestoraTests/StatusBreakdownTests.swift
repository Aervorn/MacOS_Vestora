import Foundation
import Testing

@Suite("Répartition par statut")
struct StatusBreakdownTests {
    @Test func quatreStatuts() {
        // Attribution du 15/12/2024 vue le 03/11/2026 : cessible à partir du 15/12/2026.
        let grantDate = day(2024, 12, 15)
        let vendu = LotFacts(id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2022, 3, 15), rawQuantity: 100, fmvUSD: 60, eurPerUsd: 1)
        let enPartieVendu = LotFacts(id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2022, 6, 15), rawQuantity: 100, fmvUSD: 50, eurPerUsd: 1)
        let enConservation = LotFacts(id: UUID(), grantDate: grantDate, vestDate: day(2025, 12, 15), rawQuantity: 187, fmvUSD: 340, eurPerUsd: 1)
        let aVenir = LotFacts(id: UUID(), grantDate: grantDate, vestDate: day(2026, 12, 15), rawQuantity: 47, fmvUSD: nil, eurPerUsd: nil)
        let sale = UUID()
        let lines = [
            SaleLineFacts(saleID: sale, lotID: vendu.id, saleDate: day(2024, 8, 22), rawQuantity: 100),
            SaleLineFacts(saleID: sale, lotID: enPartieVendu.id, saleDate: day(2024, 8, 22), rawQuantity: 30),
        ]

        let result = StatusBreakdown.compute(
            lots: [vendu, enPartieVendu, enConservation, aVenir],
            lines: lines, splits: [], asOf: day(2026, 11, 3)
        )

        #expect(result.sold == 130)
        #expect(result.sellable == 70)
        #expect(result.holding == 187)
        #expect(result.upcoming == 47)
        #expect(result.total == 434)
        #expect(result.share(.upcoming) == Decimal(47) / Decimal(434))
    }

    @Test func attributionVide() {
        let result = StatusBreakdown.compute(lots: [], lines: [], splits: [], asOf: day(2026, 11, 3))
        #expect(result.total == 0)
        #expect(result.share(.sold) == 0)
    }
}
