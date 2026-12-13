import Foundation

/// Vue « valeur » d'une vente, pour le calcul de l'impôt d'une année.
struct SaleFacts: Hashable, Sendable {
    struct Line: Hashable, Sendable {
        var lot: LotFacts
        /// Quantité vendue, telle que saisie.
        var rawQuantity: Decimal
    }

    var id: UUID
    var date: Date
    var priceUSD: Decimal
    var eurPerUsd: Decimal
    /// Frais du broker en USD et frais de change ou de virement en €.
    var feesUSD: Decimal
    var otherFeesEUR: Decimal
    var lines: [Line]

    var isComplete: Bool { priceUSD > 0 && eurPerUsd > 0 }
}

/// Préparation des ventes d'une année pour le moteur fiscal.
enum TaxYear {
    struct Preparation: Sendable {
        var shares: [SoldShares]
        /// Ventes ou lots exclus du calcul, avec la raison.
        var issues: [String]
        var includedSales: Int
    }

    static func year(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.year, from: date)
    }

    /// Convertit les ventes de l'année en lignes de cession en €.
    /// Les frais d'une vente sont répartis entre ses lignes au prorata des quantités.
    static func prepare(sales: [SaleFacts], year: Int, splits: [SplitEvent], calendar: Calendar = .current) -> Preparation {
        var shares: [SoldShares] = []
        var issues: [String] = []
        var included = 0
        for sale in sales where self.year(of: sale.date, calendar: calendar) == year {
            guard sale.isComplete else {
                issues.append("Vente du \(Fmt.date(sale.date)) : cours ou taux de vente à compléter, exclue du calcul.")
                continue
            }
            let factor = SplitMath.factor(for: sale.date, splits: splits, calendar: calendar)
            let totalRaw = sale.lines.reduce(Decimal(0)) { $0 + $1.rawQuantity }
            guard totalRaw > 0 else { continue }
            let fees = sale.feesUSD * sale.eurPerUsd + sale.otherFeesEUR
            included += 1
            for line in sale.lines {
                guard let vestValue = PositionMath.vestValueEURPerCurrentShare(line.lot, splits: splits) else {
                    issues.append("Vente du \(Fmt.date(sale.date)) : le lot du \(Fmt.date(line.lot.vestDate)) n'a pas de cours ou de taux au vesting, exclu.")
                    continue
                }
                let quantity = line.rawQuantity * factor
                shares.append(SoldShares(
                    quantity: quantity,
                    vestValueEUR: vestValue,
                    salePriceEUR: sale.priceUSD / factor * sale.eurPerUsd,
                    feesEUR: fees * line.rawQuantity / totalRaw
                ))
            }
        }
        return Preparation(shares: shares, issues: issues, includedSales: included)
    }
}
