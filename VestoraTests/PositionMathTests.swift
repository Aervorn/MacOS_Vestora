import Foundation
import Testing

func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
}

func dec(_ text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
}

/// Un split 10:1 fictif, pour tester la conversion quand des valeurs d'avant split sont saisies.
private let split = [SplitEvent(date: day(2024, 7, 15), ratio: 10)]

@Suite("Splits")
struct SplitMathTests {
    @Test func avantLeSplitLeFacteurVaut10() {
        #expect(SplitMath.factor(for: day(2024, 6, 15), splits: split) == 10)
    }

    @Test func leJourExSplitLeFacteurVaut1() {
        #expect(SplitMath.factor(for: day(2024, 7, 15), splits: split) == 1)
    }

    @Test func sansSplitLeFacteurVaut1() {
        #expect(SplitMath.factor(for: day(2021, 6, 15), splits: []) == 1)
    }

    @Test func facteurEntreDeuxDates() {
        #expect(SplitMath.factor(from: day(2024, 3, 15), to: day(2025, 3, 15), splits: split) == 10)
        #expect(SplitMath.factor(from: day(2024, 9, 15), to: day(2025, 3, 15), splits: split) == 1)
    }
}

@Suite("Positions")
struct PositionMathTests {
    // Valeurs fictives, en actions d'aujourd'hui, taux en € pour 1 $.
    let ancien = LotFacts(
        id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2022, 3, 15),
        rawQuantity: 100, fmvUSD: 60, eurPerUsd: dec("0.9")
    )
    let recent = LotFacts(
        id: UUID(), grantDate: day(2024, 12, 15), vestDate: day(2025, 12, 15),
        rawQuantity: 50, fmvUSD: 300, eurPerUsd: dec("0.85")
    )
    let futur = LotFacts(
        id: UUID(), grantDate: day(2025, 3, 15), vestDate: day(2027, 3, 15),
        rawQuantity: 30, fmvUSD: nil, eurPerUsd: nil
    )

    @Test func valeurAuVestingEnEuros() {
        #expect(PositionMath.vestValueEURPerCurrentShare(ancien, splits: []) == 54)
        #expect(PositionMath.vestValueEURPerCurrentShare(recent, splits: []) == 255)
    }

    @Test func lotSansCoursNaPasDeValeur() {
        #expect(PositionMath.vestValueEURPerCurrentShare(futur, splits: []) == nil)
    }

    @Test func valeurSaisieAvantUnSplitEnregistre() {
        let lot = LotFacts(
            id: UUID(), grantDate: nil, vestDate: day(2024, 3, 15),
            rawQuantity: 10, fmvUSD: 1300, eurPerUsd: dec("0.9")
        )
        #expect(PositionMath.currentQuantity(lot, splits: split) == 100)
        #expect(PositionMath.vestValueEURPerCurrentShare(lot, splits: split) == 117)
    }

    @Test func cessibleDeuxAnsApresLAttribution() {
        // Attribution du 15/12/2024, vesting du 15/12/2025 : cessible le 15/12/2026.
        #expect(PositionMath.sellableDate(recent) == day(2026, 12, 15))
        #expect(!PositionMath.isSellable(recent, asOf: day(2026, 11, 3)))
        #expect(PositionMath.isSellable(recent, asOf: day(2026, 12, 15)))
        // Attribution du 15/03/2021, vesting du 15/03/2022 : cessible le 15/03/2023.
        #expect(PositionMath.sellableDate(ancien) == day(2023, 3, 15))
        let tardif = LotFacts(
            id: UUID(), grantDate: day(2021, 3, 15), vestDate: day(2024, 3, 15),
            rawQuantity: 10, fmvUSD: 120, eurPerUsd: dec("0.92")
        )
        // Vesting plus de 2 ans après l'attribution : cessible dès le vesting.
        #expect(PositionMath.sellableDate(tardif) == day(2024, 3, 15))
    }

    @Test func quantiteRestanteApresVente() {
        let sale = UUID()
        let lines = [SaleLineFacts(saleID: sale, lotID: ancien.id, saleDate: day(2024, 8, 22), rawQuantity: 40)]
        #expect(PositionMath.remainingCurrentQuantity(ancien, lines: lines, splits: []) == 60)
        #expect(PositionMath.remainingCurrentQuantity(ancien, lines: lines, splits: [], excludingSale: sale) == 100)
    }

    @Test func venteValide() {
        let issues = PositionMath.validateSale(
            saleDate: day(2027, 1, 10), priceUSD: 350, eurPerUsd: dec("0.86"),
            allocations: [ancien.id: 100, recent.id: 20],
            lots: [ancien, recent, futur], existingLines: [], splits: []
        )
        #expect(issues.isEmpty)
    }

    @Test func venteDUnLotEncoreConserve() {
        let issues = PositionMath.validateSale(
            saleDate: day(2026, 11, 3), priceUSD: 350, eurPerUsd: dec("0.86"),
            allocations: [recent.id: 10],
            lots: [recent], existingLines: [], splits: []
        )
        #expect(issues == [.lotNotYetSellable(lotID: recent.id, sellableFrom: day(2026, 12, 15))])
    }

    @Test func venteQuiDepasseLeLot() {
        let issues = PositionMath.validateSale(
            saleDate: day(2027, 1, 10), priceUSD: 350, eurPerUsd: dec("0.86"),
            allocations: [recent.id: 51],
            lots: [recent], existingLines: [], splits: []
        )
        #expect(issues == [.exceedsRemaining(lotID: recent.id, available: 50)])
    }

    @Test func venteDUnLotNonAcquis() {
        let issues = PositionMath.validateSale(
            saleDate: day(2027, 1, 10), priceUSD: 350, eurPerUsd: dec("0.86"),
            allocations: [futur.id: 1],
            lots: [futur], existingLines: [], splits: []
        )
        #expect(issues == [.lotNotVested(lotID: futur.id)])
    }

    @Test func venteVideOuSansCours() {
        let issues = PositionMath.validateSale(
            saleDate: day(2027, 1, 10), priceUSD: 0, eurPerUsd: 0,
            allocations: [:], lots: [], existingLines: [], splits: []
        )
        #expect(issues == [.invalidPrice, .invalidRate, .noLines])
    }

    @Test func repartitionDuPlusAncienAuPlusRecent() {
        let result = PositionMath.allocateOldestFirst(
            total: 120, saleDate: day(2027, 1, 10),
            lots: [recent, ancien, futur], existingLines: [], splits: []
        )
        #expect(result == [ancien.id: 100, recent.id: 20])
    }

    @Test func repartitionIgnoreLesLotsEncoreConserves() {
        let result = PositionMath.allocateOldestFirst(
            total: 120, saleDate: day(2026, 11, 3),
            lots: [recent, ancien], existingLines: [], splits: []
        )
        #expect(result == [ancien.id: 100])
    }

    @Test func produitBrutEnEuros() {
        #expect(PositionMath.grossProceedsEUR(rawQuantity: 200, priceUSD: 300, eurPerUsd: dec("0.8")) == 48000)
    }
}

@Suite("Calendrier de vesting")
struct VestingScheduleTests {
    @Test func premierVestingA25PourcentPuisTrimestriel() {
        let entries = VestingSchedule.make(
            total: 2000, firstVestDate: day(2021, 6, 15), firstShare: dec("0.25"), quarterlyCount: 12
        )
        #expect(entries.count == 13)
        #expect(entries.first?.quantity == 500)
        #expect(entries.last?.date == day(2024, 6, 15))
        #expect(entries.reduce(Decimal(0)) { $0 + $1.quantity } == 2000)
    }

    @Test func calendrierSansPremierVestingRenforce() {
        // 16 vestings égaux : premier vesting de 1/16.
        let entries = VestingSchedule.make(
            total: 520, firstVestDate: day(2026, 6, 15), firstShare: dec("0.0625"), quarterlyCount: 15
        )
        #expect(entries.count == 16)
        #expect(entries.reduce(Decimal(0)) { $0 + $1.quantity } == 520)
        #expect(entries.allSatisfy { $0.quantity == 32 || $0.quantity == 33 })
    }
}
