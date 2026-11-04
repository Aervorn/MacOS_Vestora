import Foundation
import Testing

private func approx(_ a: Decimal, _ b: Decimal, tolerance: Decimal = dec("0.01")) -> Bool {
    abs(a - b) <= tolerance
}

@Suite("Moteur fiscal")
struct TaxEngineTests {
    let rules2025 = TaxRules.defaults(for: 2025)

    /// Exemple chiffré du document de cadrage : couple à 2 parts, 120 000 € de revenu imposable,
    /// 200 actions vendues à 300 $, au taux de 1,15 $ pour 1 €.
    @Test func exempleDuCadrage() {
        let saleRate = 1 / dec("1.15")
        let sales = [
            SoldShares(quantity: 100, vestValueEUR: 180 / dec("1.08"), salePriceEUR: 300 * saleRate),
            SoldShares(quantity: 100, vestValueEUR: 320 / dec("1.10"), salePriceEUR: 300 * saleRate),
        ]
        let household = Household(netTaxableIncome: 120_000, parts: 2, isCouple: true)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)

        #expect(approx(result.grossProceeds, dec("52173.91")))
        // Le lot B est vendu sous sa valeur au vesting : la moins-value réduit son gain d'acquisition.
        #expect(approx(result.lossesOnAcquisitionGain, dec("3003.95")))
        #expect(approx(result.acquisitionGain, dec("42753.62")))
        #expect(approx(result.capitalGain, dec("9420.29")))
        #expect(approx(result.progressiveTax, dec("6413.04")))
        #expect(approx(result.socialPatrimony, dec("9704.35")))
        #expect(approx(result.flatTax, dec("1205.80")))
        #expect(result.cehr == 0)
        #expect(result.cdhr == 0)
        #expect(approx(result.totalTax, dec("17323.19")))
        #expect(approx(result.netProceeds, dec("34850.72")))
        #expect(approx(result.declarationGainAfterAllowance, dec("21376.81")))
        #expect(approx(result.declarationAllowance, dec("21376.81")))
    }

    @Test func seuilDe300000Euros() {
        // Personne seule, 50 000 € de revenu, 400 000 € de gain d'acquisition, vente au cours du vesting.
        let sales = [SoldShares(quantity: 1000, vestValueEUR: 400, salePriceEUR: 400)]
        let household = Household(netTaxableIncome: 50_000, parts: 1, isCouple: false)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)

        #expect(result.acquisitionGainUnderThreshold == 300_000)
        #expect(result.acquisitionGainOverThreshold == 100_000)
        #expect(result.allowance == 150_000)
        #expect(result.capitalGain == 0)
        #expect(approx(result.progressiveTax, dec("103419.85")))
        #expect(approx(result.socialPatrimony, 300_000 * dec("0.186")))
        #expect(approx(result.socialActivity, 9_700))
        #expect(approx(result.salaryContribution, 10_000))
        // RFR estimé : 50 000 + 400 000 → CEHR de 3 % sur 200 000 €.
        #expect(approx(result.cehr, 6_000))
        // L'impôt dépasse déjà 20 % du RFR : pas de contribution différentielle.
        #expect(result.cdhr == 0)
        #expect(result.marginalRate == dec("0.45"))
    }

    @Test func venteSousLaValeurAuVesting() {
        // Vesting à 300 €, vente à 250 € avec 10 € de frais : le gain d'acquisition imposable est de 240 €.
        let sales = [SoldShares(quantity: 1, vestValueEUR: 300, salePriceEUR: 250, feesEUR: 10)]
        let household = Household(netTaxableIncome: 0, parts: 1, isCouple: false)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)
        #expect(result.lossesOnAcquisitionGain == 60)
        #expect(result.acquisitionGain == 240)
        #expect(result.capitalGain == 0)
    }

    @Test func moinsValuesReportees() {
        let sales = [SoldShares(quantity: 10, vestValueEUR: 100, salePriceEUR: 150)]
        let household = Household(netTaxableIncome: 0, parts: 1, isCouple: false, carriedLosses: 200)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)
        #expect(result.capitalGainGross == 500)
        #expect(result.carriedLossesUsed == 200)
        #expect(result.capitalGain == 300)
    }

    @Test func plafonnementDuQuotientFamilial() {
        // Couple avec deux enfants (3 parts), 200 000 € : l'avantage des 2 demi-parts est plafonné à 2 × 1 807 €.
        let household = Household(netTaxableIncome: 0, parts: 3, isCouple: true)
        let tax = TaxEngine.progressiveTax(income: 200_000, household: household, rules: rules2025)
        #expect(approx(tax, dec("45987.04")))
        // Sans plafonnement, l'impôt serait de 39 311,97 €.
        #expect(approx(3 * TaxEngine.bracketTax(Decimal(200_000) / 3, brackets: rules2025.brackets), dec("39311.97")))
    }

    @Test func cehrSeuilsPersonneSeuleEtCouple() {
        let single = Household(netTaxableIncome: 0, parts: 1, isCouple: false)
        let couple = Household(netTaxableIncome: 0, parts: 2, isCouple: true)
        #expect(TaxEngine.cehr(rfr: 300_000, household: single, rules: rules2025) == 1_500)
        #expect(TaxEngine.cehr(rfr: 600_000, household: single, rules: rules2025) == 11_500)
        #expect(TaxEngine.cehr(rfr: 700_000, household: couple, rules: rules2025) == 6_000)
    }

    @Test func parametresParAnnee() {
        #expect(TaxRules.defaults(for: 2024).socialRatePatrimony == dec("0.172"))
        #expect(TaxRules.defaults(for: 2024).cdhrRate == nil)
        #expect(TaxRules.defaults(for: 2025).quotientCapPerHalfPart == 1_807)
        let rules2026 = TaxRules.defaults(for: 2026)
        #expect(rules2026.isProvisional)
        #expect(rules2026.year == 2026)
        #expect(rules2026.brackets == rules2025.brackets)
    }

    @Test func preparationDesVentesDeLAnnee() {
        let lot = LotFacts(id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2023, 3, 15),
                           rawQuantity: 100, fmvUSD: 80, eurPerUsd: dec("0.9"))
        let other = LotFacts(id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2023, 6, 15),
                             rawQuantity: 100, fmvUSD: nil, eurPerUsd: nil)
        let complete = SaleFacts(id: UUID(), date: day(2025, 5, 15), priceUSD: 200, eurPerUsd: dec("0.88"),
                                 feesUSD: 10, otherFeesEUR: 2,
                                 lines: [.init(lot: lot, rawQuantity: 30), .init(lot: other, rawQuantity: 10)])
        let incomplete = SaleFacts(id: UUID(), date: day(2025, 8, 1), priceUSD: 0, eurPerUsd: 0,
                                   feesUSD: 0, otherFeesEUR: 0, lines: [.init(lot: lot, rawQuantity: 5)])
        let otherYear = SaleFacts(id: UUID(), date: day(2024, 8, 22), priceUSD: 150, eurPerUsd: dec("0.9"),
                                  feesUSD: 0, otherFeesEUR: 0, lines: [.init(lot: lot, rawQuantity: 5)])

        let prep = TaxYear.prepare(sales: [complete, incomplete, otherYear], year: 2025, splits: [])
        #expect(prep.includedSales == 1)
        #expect(prep.shares.count == 1)
        #expect(prep.issues.count == 2)
        let line = prep.shares[0]
        #expect(line.quantity == 30)
        #expect(line.vestValueEUR == 72)
        #expect(line.salePriceEUR == 176)
        // Frais : 10 $ × 0,88 + 2 € = 10,80 €, dont 30/40 sur cette ligne.
        #expect(approx(line.feesEUR, dec("8.1")))
    }

    @Test func avisDImpositionEstime() {
        let sales = [SoldShares(quantity: 100, vestValueEUR: 200, salePriceEUR: 250)]
        let household = Household(netTaxableIncome: 80_000, parts: 2, isCouple: true,
                                   taxReductions: 500, taxCredits: 1_750, withholdingPaid: 9_000)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)
        let notice = TaxEngine.notice(for: result, household: household, rules: rules2025)

        let taxWithout = TaxEngine.progressiveTax(income: 80_000, household: household, rules: rules2025)
        #expect(approx(notice.grossIncomeTax, taxWithout + result.progressiveTax + result.flatTax, tolerance: 1))
        #expect(notice.reductionsUsed == 500)
        #expect(!notice.reductionsCapped)
        #expect(approx(notice.netIncomeTax, notice.grossIncomeTax - 2_250))
        #expect(approx(notice.total, notice.netIncomeTax + result.socialCharges))
        #expect(approx(notice.balance, notice.total - 9_000))
    }

    @Test func reductionsLimiteesALImpot() {
        let household = Household(netTaxableIncome: 10_000, parts: 1, isCouple: false, taxReductions: 300, taxCredits: 100)
        let result = TaxEngine.compute(sales: [], household: household, rules: rules2025)
        let notice = TaxEngine.notice(for: result, household: household, rules: rules2025)
        // Revenu sous la première tranche : pas d'impôt, réduction perdue, crédit remboursé.
        #expect(notice.grossIncomeTax == 0)
        #expect(notice.reductionsUsed == 0)
        #expect(notice.reductionsCapped)
        #expect(notice.balance == -100)
    }

    @Test func systemeDuQuotient() {
        // 80 000 € de gain d'acquisition → 40 000 € imposés au barème, sans autre revenu.
        let sales = [SoldShares(quantity: 1000, vestValueEUR: 80, salePriceEUR: 80)]
        let household = Household(netTaxableIncome: 0, parts: 1, isCouple: false)
        let result = TaxEngine.compute(sales: sales, household: household, rules: rules2025)
        let estimate = TaxEngine.quotient(for: result, household: household, rules: rules2025,
                                          priorIncomes: [30_000, 35_000, nil])
        #expect(estimate.exceptionalIncome == 40_000)
        #expect(approx(estimate.taxWithout, dec("5103.99")))
        // Un quart (10 000 €) reste sous la première tranche : aucun impôt avec le quotient.
        #expect(estimate.taxWith == 0)
        #expect(approx(estimate.savings, dec("5103.99")))
        #expect(estimate.averagePriorIncome == nil)

        let complete = TaxEngine.quotient(for: result, household: household, rules: rules2025,
                                          priorIncomes: [30_000, 36_000, 39_000])
        #expect(complete.averagePriorIncome == 35_000)
        #expect(complete.exceedsAverage == true)
    }
}
