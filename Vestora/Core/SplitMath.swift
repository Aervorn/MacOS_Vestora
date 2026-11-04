import Foundation

/// Une division d'actions (split). `ratio` = nombre d'actions nouvelles pour une ancienne (10 pour un 10:1).
/// `date` = premier jour de cotation ajustée (jour « ex-split ») : une opération ce jour-là est déjà en actions nouvelles.
struct SplitEvent: Hashable, Sendable {
    var date: Date
    var ratio: Decimal
}

/// Conversion des quantités et des cours entre « unités de l'époque » et « unités actuelles ».
///
/// Les relevés d'avant un split affichent les quantités et les cours de l'époque.
/// L'app les stocke tels quels et convertit à l'affichage et dans les calculs.
enum SplitMath {
    /// Facteur qui transforme une quantité observée le jour `date` en actions d'aujourd'hui.
    /// Produit des ratios de tous les splits dont la date ex-split est strictement postérieure à `date`.
    static func factor(for date: Date, splits: [SplitEvent], calendar: Calendar = .current) -> Decimal {
        let day = calendar.startOfDay(for: date)
        return splits
            .filter { calendar.startOfDay(for: $0.date) > day && $0.ratio > 0 }
            .reduce(Decimal(1)) { $0 * $1.ratio }
    }

    /// Facteur entre deux dates : transforme une quantité observée le jour `from` en unités du jour `to`.
    static func factor(from: Date, to: Date, splits: [SplitEvent], calendar: Calendar = .current) -> Decimal {
        let start = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: to)
        guard end > start else { return 1 }
        return splits
            .filter {
                let d = calendar.startOfDay(for: $0.date)
                return d > start && d <= end && $0.ratio > 0
            }
            .reduce(Decimal(1)) { $0 * $1.ratio }
    }
}
