import Foundation

/// Lecture du barème de l'impôt sur le revenu publié sur service-public.gouv.fr (fiche F1419).
///
/// La page contient un tableau « Barème progressif applicable aux revenus de 2025 » dont les lignes sont
/// « Jusqu'à 11 600 € | 0 % », « De 11 601 € à 29 579 € | 11 % », … « Plus de 181 917 € | 45 % ».
enum OfficialBareme {
    static let url = URL(string: "https://www.service-public.gouv.fr/particuliers/vosdroits/F1419")!

    struct Result: Equatable, Sendable {
        /// Année des revenus à laquelle s'applique le barème.
        var year: Int
        var brackets: [TaxBracket]
    }

    static func parse(html: String) -> Result? {
        let text = plainText(html)
        guard let yearMatch = firstMatch(#"Barème progressif applicable aux revenus de (20\d{2})"#, in: text),
              let year = Int(yearMatch[0]) else { return nil }
        // Le tableau suit le titre : on lit les lignes jusqu'au taux de la dernière tranche (« Plus de »).
        guard let start = text.range(of: "applicable aux revenus de \(year)") else { return nil }
        let table = String(text[start.upperBound...].prefix(1500))

        let amount = #"(\d{1,3}(?: \d{3})*) €"#
        let rowPattern = #"(?:Jusqu'à \#(amount)|De \d{1,3}(?: \d{3})* € à \#(amount)|Plus de \d{1,3}(?: \d{3})* €)\D*?(\d{1,2}(?:,\d+)?) %"#
        let regex = try! NSRegularExpression(pattern: rowPattern)
        var brackets: [TaxBracket] = []
        for match in regex.matches(in: table, range: NSRange(table.startIndex..., in: table)) {
            func group(_ index: Int) -> String? {
                Range(match.range(at: index), in: table).map { String(table[$0]) }
            }
            let upper = (group(1) ?? group(2)).flatMap { Decimal(string: $0.replacingOccurrences(of: " ", with: "")) }
            guard let rateText = group(3),
                  let rate = Decimal(string: rateText.replacingOccurrences(of: ",", with: "."),
                                     locale: Locale(identifier: "en_US_POSIX")) else { continue }
            brackets.append(TaxBracket(upTo: upper, rate: rate / 100))
            if upper == nil { break }
        }
        guard brackets.count >= 3, brackets.last?.upTo == nil,
              brackets.dropLast().allSatisfy({ $0.upTo != nil }) else { return nil }
        return Result(year: year, brackets: brackets)
    }

    /// Texte de la page : balises retirées, espaces insécables et apostrophes normalisés.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, value) in ["&nbsp;": " ", "&#160;": " ", "&amp;": "&", "&#039;": "'", "&#39;": "'",
                                "&rsquo;": "'", "&euro;": "€", "\u{00A0}": " ", "\u{202F}": " ", "’": "'"] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        // Espaces simples, mais « 11 600 € » reste lisible comme montant.
        return text.replacingOccurrences(of: "[ \\t\\r\\n]+", with: " ", options: .regularExpression)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        let regex = try! NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
    }
}
