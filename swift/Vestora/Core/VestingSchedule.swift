import Foundation

/// Calendrier de vesting type : un premier vesting (souvent 1 an après l'attribution, environ 25 %),
/// puis des vestings trimestriels pour le reste.
enum VestingSchedule {
    struct Entry: Hashable, Sendable {
        var date: Date
        var quantity: Decimal
    }

    /// - Parameters:
    ///   - total: nombre d'actions attribuées.
    ///   - firstVestDate: date du premier vesting.
    ///   - firstShare: part du premier vesting, entre 0 et 1.
    ///   - quarterlyCount: nombre de vestings trimestriels après le premier.
    /// Les quantités sont des nombres entiers d'actions ; le reliquat d'arrondi va aux derniers vestings.
    static func make(
        total: Decimal,
        firstVestDate: Date,
        firstShare: Decimal,
        quarterlyCount: Int,
        calendar: Calendar = .current
    ) -> [Entry] {
        guard total > 0 else { return [] }
        let count = max(0, quarterlyCount)
        guard count > 0 else { return [Entry(date: firstVestDate, quantity: total)] }

        let share = min(max(firstShare, 0), 1)
        let first = floor(total * share)
        let rest = total - first
        let base = floor(rest / Decimal(count))
        let remainder = NSDecimalNumber(decimal: rest - base * Decimal(count)).intValue

        var entries = [Entry(date: firstVestDate, quantity: first)]
        for index in 1...count {
            guard let date = calendar.date(byAdding: .month, value: 3 * index, to: firstVestDate) else { continue }
            let extra: Decimal = index > count - remainder ? 1 : 0
            entries.append(Entry(date: date, quantity: base + extra))
        }
        return entries.filter { $0.quantity > 0 }
    }

    /// Arrondi à l'entier inférieur.
    static func floor(_ value: Decimal) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, 0, .down)
        return result
    }
}
