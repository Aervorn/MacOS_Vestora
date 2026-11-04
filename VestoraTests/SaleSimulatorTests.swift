import Foundation
import Testing

@Suite("Simulateur")
struct SaleSimulatorTests {
    let rules = TaxRules.defaults(for: 2026)
    let household = Household(netTaxableIncome: 100_000, parts: 2, isCouple: true)

    /// Deux lots cessibles : 100 actions acquises à 270 € et 50 actions acquises à 450 €.
    var lots: [SellableLot] {
        let a = LotFacts(id: UUID(), grantDate: day(2022, 3, 15), vestDate: day(2023, 3, 15), rawQuantity: 100,
                         fmvUSD: 300, eurPerUsd: dec("0.9"))
        let b = LotFacts(id: UUID(), grantDate: day(2022, 3, 15), vestDate: day(2024, 3, 15), rawQuantity: 50,
                         fmvUSD: 500, eurPerUsd: dec("0.9"))
        let c = LotFacts(id: UUID(), grantDate: day(2025, 3, 15), vestDate: day(2026, 3, 15), rawQuantity: 50,
                         fmvUSD: 400, eurPerUsd: dec("0.9"))
        let portfolio = [a, b, c].map { PortfolioLot(lot: $0, grantLabel: "n° 1") }
        return SaleSimulator.sellableLots(portfolio, lines: [], splits: [], asOf: day(2026, 11, 4))
    }

    @Test func lotsCessiblesSeulement() {
        // Le lot de 2026 est encore en conservation (attribution + 2 ans = 15/03/2027).
        #expect(lots.count == 2)
        #expect(lots.map(\.available) == [100, 50])
    }

    @Test func ordreDesLots() {
        let oldest = SaleSimulator.allocate(120, among: lots, order: .oldestFirst)
        #expect(oldest.map(\.1) == [100, 20])
        #expect(oldest[0].0.vestValueEUR == 270)

        let highest = SaleSimulator.allocate(120, among: lots, order: .highestVestValueFirst)
        #expect(highest.map(\.1) == [50, 70])
        #expect(highest[0].0.vestValueEUR == 450)

        // Plus que disponible : on s'arrête aux 150 actions cessibles.
        let all = SaleSimulator.allocate(500, among: lots, order: .oldestFirst)
        #expect(all.reduce(Decimal(0)) { $0 + $1.1 } == 150)
    }

    @Test func impotMarginalDeLaVente() {
        let allocation = SaleSimulator.allocate(100, among: lots, order: .oldestFirst)
        // Vente à 400 $ et 0,9 € / $ = 360 € l'action.
        let alone = SaleSimulator.simulate(allocations: allocation, priceUSD: 400, eurPerUsd: dec("0.9"),
                                           yearSales: [], household: household, rules: rules)
        #expect(alone.grossProceeds == 36_000)
        #expect(alone.lines.first?.acquisitionGain == 27_000)
        #expect(alone.lines.first?.capitalGain == 9_000)
        #expect(alone.taxForSale == alone.yearWith.totalTax)
        #expect(alone.netProceeds == 36_000 - alone.taxForSale)

        // Avec une vente déjà faite dans l'année, la même vente coûte au moins autant d'impôt.
        let earlier = [SoldShares(quantity: 500, vestValueEUR: 400, salePriceEUR: 400)]
        let after = SaleSimulator.simulate(allocations: allocation, priceUSD: 400, eurPerUsd: dec("0.9"),
                                           yearSales: earlier, household: household, rules: rules)
        #expect(after.yearWithout.acquisitionGain == 200_000)
        #expect(after.taxForSale >= alone.taxForSale)
        #expect(after.thresholdLeft(rules: rules) == 100_000)
    }

    @Test func quantitePourUnNetVise() {
        let quantity = SaleSimulator.quantity(forNet: 20_000, lots: lots, order: .oldestFirst,
                                              priceUSD: 400, eurPerUsd: dec("0.9"),
                                              yearSales: [], household: household, rules: rules)
        #expect(quantity != nil)
        if let quantity {
            let net = { (q: Decimal) in
                SaleSimulator.simulate(allocations: SaleSimulator.allocate(q, among: lots, order: .oldestFirst),
                                       priceUSD: 400, eurPerUsd: dec("0.9"), yearSales: [],
                                       household: household, rules: rules).netProceeds
            }
            #expect(net(quantity) >= 20_000)
            #expect(net(quantity - 1) < 20_000)
        }
        // Inatteignable avec 150 actions.
        #expect(SaleSimulator.quantity(forNet: 10_000_000, lots: lots, order: .oldestFirst,
                                       priceUSD: 400, eurPerUsd: dec("0.9"),
                                       yearSales: [], household: household, rules: rules) == nil)
    }
}
