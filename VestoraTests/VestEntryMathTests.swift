import Foundation
import Testing

@Suite("Saisie d'un vesting")
struct VestEntryMathTests {
    @Test func coursAPartirDuMontantDuReleve() {
        #expect(VestEntryMath.price(amount: dec("4567.80"), quantity: 30) == dec("152.26"))
        #expect(VestEntryMath.price(amount: dec("9000"), quantity: 60) == 150)
        // Arrondi à 4 décimales : 100 / 3 = 33,3333.
        #expect(VestEntryMath.price(amount: 100, quantity: 3) == dec("33.3333"))
        #expect(VestEntryMath.price(amount: 100, quantity: 0) == nil)
    }

    @Test func dateProposee() {
        let today = day(2026, 12, 20)
        let valorise = LotFacts(id: UUID(), grantDate: nil, vestDate: day(2026, 9, 15), rawQuantity: 28, fmvUSD: dec("339.51"), eurPerUsd: dec("0.8667"))
        let aSaisir = LotFacts(id: UUID(), grantDate: nil, vestDate: day(2026, 12, 15), rawQuantity: 47, fmvUSD: nil, eurPerUsd: nil)
        let futur = LotFacts(id: UUID(), grantDate: nil, vestDate: day(2027, 3, 15), rawQuantity: 47, fmvUSD: nil, eurPerUsd: nil)

        // Le plus ancien vesting passé sans cours.
        #expect(VestEntryMath.suggestedDate(lots: [valorise, aSaisir, futur], today: today) == day(2026, 12, 15))
        // Tout est saisi : le vesting passé le plus récent.
        #expect(VestEntryMath.suggestedDate(lots: [valorise, futur], today: today) == day(2026, 9, 15))
    }
}
