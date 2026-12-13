import Foundation

/// Un cours de vesting lu dans un fichier de corrections.
struct VestPrice: Hashable, Sendable {
    var date: Date
    /// Cours en USD, en actions d'aujourd'hui (ajusté des splits).
    var priceUSD: Decimal
}

/// Lecture d'un fichier « date ; cours » : une ligne par date de vesting.
///
/// Exemple :
/// ```
/// Date de vesting;Cours ($);Source
/// 15/03/2025;123,45;Relevé de l'ancien broker
/// 15/06/2025;156,78;Relevé du broker
/// ```
/// Les lignes dont la première colonne n'est pas une date (en-tête, commentaires) sont ignorées.
enum VestPriceImporter {
    struct Result: Sendable {
        var prices: [VestPrice]
        var warnings: [String]
    }

    static func parse(_ text: String) -> Result {
        let delimiter = CalendarImporter.detectDelimiter(text)
        var byDay: [Date: Decimal] = [:]
        var warnings: [String] = []
        for (index, row) in CalendarImporter.parseRows(text, delimiter: delimiter).enumerated() {
            guard let first = row.first, let date = CalendarImporter.parseDate(first) else { continue }
            let priceText = row.count > 1 ? row[1] : ""
            guard let price = CalendarImporter.parseNumber(priceText), price > 0 else {
                warnings.append("Ligne \(index + 1) : cours illisible (« \(priceText) »), ignorée.")
                continue
            }
            let day = Calendar.current.startOfDay(for: date)
            if let existing = byDay[day], existing != price {
                warnings.append("Ligne \(index + 1) : le \(Fmt.date(day)) apparaît deux fois avec des cours différents ; le dernier est retenu.")
            }
            byDay[day] = price
        }
        let prices = byDay
            .map { VestPrice(date: $0.key, priceUSD: $0.value) }
            .sorted { $0.date < $1.date }
        return Result(prices: prices, warnings: warnings)
    }
}
