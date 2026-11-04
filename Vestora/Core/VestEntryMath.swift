import Foundation

/// Calculs de la saisie d'un vesting à partir d'un relevé du broker.
enum VestEntryMath {
    /// Cours par action à partir d'un relevé qui ne donne que le montant total,
    /// arrondi à 4 décimales. Exemple : 4 567,80 $ ÷ 30 = 152,26 $.
    static func price(amount: Decimal, quantity: Decimal) -> Decimal? {
        guard amount > 0, quantity > 0 else { return nil }
        var input = amount / quantity
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, 4, .plain)
        return rounded
    }

    /// Date proposée par défaut : le plus ancien vesting passé dont des lots n'ont pas encore de cours,
    /// sinon le vesting passé le plus récent, sinon aujourd'hui.
    static func suggestedDate(lots: [LotFacts], today: Date = .now, calendar: Calendar = .current) -> Date {
        let past = lots.filter { PositionMath.isVested($0, asOf: today, calendar: calendar) }
        if let missing = past.filter({ $0.fmvUSD == nil || $0.eurPerUsd == nil }).map(\.vestDate).min() {
            return calendar.startOfDay(for: missing)
        }
        if let latest = past.map(\.vestDate).max() {
            return calendar.startOfDay(for: latest)
        }
        return calendar.startOfDay(for: today)
    }
}
