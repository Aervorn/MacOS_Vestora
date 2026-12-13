import Foundation
import SwiftData

/// Portefeuille de démonstration, entièrement fictif : deux attributions d'actions Apple, deux ventes
/// et un foyer, pour montrer l'app (captures d'écran du README) sans rien dévoiler de réel.
///
/// Il vit dans une base en mémoire, séparée de la vraie : rien n'est écrit sur le disque,
/// et tout disparaît en quittant le mode démonstration.
@MainActor
enum DemoPortfolio {
    static let stock = TrackedStock(symbol: "AAPL", name: "Apple")
    static let broker = "Broker Démo"

    static func makeContainer() -> ModelContainer {
        let container = Persistence.makePreviewContainer()
        seed(container.mainContext)
        return container
    }

    private static let calendar = Calendar(identifier: .gregorian)

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private static func dec(_ text: String) -> Decimal {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
    }

    /// Cours (en $) et taux (€ pour 1 $) aux dates de vesting, par « année-mois ». Valeurs d'exemple.
    private static let vestValues: [String: (price: String, rate: String)] = [
        "2023-03": ("152.99", "0.9420"), "2023-06": ("186.01", "0.9150"),
        "2023-09": ("175.01", "0.9380"), "2023-12": ("197.57", "0.9100"),
        "2024-03": ("172.62", "0.9190"), "2024-06": ("212.49", "0.9340"),
        "2024-09": ("216.32", "0.8980"), "2024-12": ("248.13", "0.9530"),
        "2025-03": ("213.49", "0.9180"), "2025-06": ("196.45", "0.8670"),
        "2025-09": ("236.70", "0.8520"), "2025-12": ("274.11", "0.8540"),
        "2026-03": ("252.80", "0.8690"), "2026-06": ("268.40", "0.8610"),
        "2026-09": ("281.25", "0.8580"),
    ]

    private static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year!, c.month!)
    }

    static func seed(_ context: ModelContext) {
        // Attributions : 25 % un an après, puis 12 vestings trimestriels.
        let first = addGrant(context, number: "100231", date: day(2022, 3, 15), shares: 240)
        _ = addGrant(context, number: "100587", date: day(2024, 3, 15), shares: 160)

        // Ventes
        let lots = first.sortedLots
        addSale(context, date: day(2024, 6, 12), price: "214.29", rate: "0.9290",
                fees: "0", otherFees: "15", note: "Exemple : apport pour des travaux",
                lines: [(lots[0], 60)])
        addSale(context, date: day(2025, 9, 18), price: "238.50", rate: "0.8515",
                fees: "4.95", otherFees: "25", note: "Exemple : vente de l'année",
                lines: (1...5).map { (lots[$0], Decimal(15)) },
                repatriation: ("0.8560", day(2025, 9, 22)))

        // Foyer : couple, un enfant
        for (year, raise) in [(2024, Decimal(1)), (2025, dec("1.03")), (2026, dec("1.05"))] {
            let profile = TaxYearProfile(year: year)
            profile.parts = dec("2.5")
            profile.isCouple = true
            profile.children = 1
            profile.advanceReceived = 780
            profile.boxes = [
                DeclarationBox(code: "1AJ", amount: (58_000 * raise).rounded(0)),
                DeclarationBox(code: "1BJ", amount: (41_000 * raise).rounded(0)),
                DeclarationBox(code: "2DC", amount: 650),
                DeclarationBox(code: "2TR", amount: 220),
                DeclarationBox(code: "7UF", amount: 250),
                DeclarationBox(code: "7GA", amount: 2_600),
                DeclarationBox(code: "8HV", amount: (6_900 * raise).rounded(0)),
            ]
            context.insert(profile)
        }
        try? context.save()
    }

    @discardableResult
    private static func addGrant(_ context: ModelContext, number: String, date: Date, shares: Decimal) -> Grant {
        let grant = Grant(grantDate: date, sharesGranted: shares, grantNumber: number)
        context.insert(grant)
        let firstVest = calendar.date(byAdding: .year, value: 1, to: date)!
        let entries = VestingSchedule.make(total: shares, firstVestDate: firstVest, firstShare: dec("0.25"),
                                           quarterlyCount: 12, calendar: calendar)
        for entry in entries {
            let values = entry.date <= .now ? vestValues[key(entry.date)] : nil
            let lot = VestLot(vestDate: entry.date, rawQuantity: entry.quantity,
                              fmvUSD: values.map { dec($0.price) }, eurPerUsd: values.map { dec($0.rate) })
            lot.fxSource = values == nil ? .manual : .ecb
            context.insert(lot)
            lot.grant = grant
        }
        return grant
    }

    private static func addSale(_ context: ModelContext, date: Date, price: String, rate: String,
                                fees: String, otherFees: String, note: String,
                                lines: [(VestLot, Decimal)], repatriation: (String, Date)? = nil) {
        let sale = Sale(saleDate: date, priceUSD: dec(price), eurPerUsd: dec(rate))
        sale.feesUSD = dec(fees)
        sale.otherFeesEUR = dec(otherFees)
        sale.note = note
        sale.broker = broker
        if let repatriation {
            sale.repatriationEurPerUsd = dec(repatriation.0)
            sale.repatriationDate = repatriation.1
        }
        context.insert(sale)
        for (lot, quantity) in lines {
            let line = SaleLine(rawQuantity: quantity)
            context.insert(line)
            line.sale = sale
            line.lot = lot
        }
    }
}
