import Foundation

/// Un lot lu dans le fichier.
struct ImportedLot: Hashable, Sendable {
    var vestDate: Date
    var quantity: Decimal
    var fmvUSD: Decimal?
    var eurPerUsd: Decimal?
    /// Date de vente si le fichier indique le lot comme déjà vendu.
    var soldOn: Date?
}

/// Une attribution lue dans le fichier, avec ses lots.
struct ImportedGrant: Hashable, Sendable {
    var grantDate: Date
    var grantNumber: String
    var totalShares: Decimal
    var lots: [ImportedLot]

    var lotsTotal: Decimal { lots.reduce(Decimal(0)) { $0 + $1.quantity } }
}

/// Une ligne de vente déduite du fichier : un lot entier vendu à une date.
struct ImportedSaleLine: Hashable, Sendable {
    var grantNumber: String
    var vestDate: Date
    var quantity: Decimal
}

/// Une vente déduite du fichier. Le cours et le taux de vente n'y figurent pas.
struct ImportedSale: Hashable, Sendable {
    var date: Date
    var lines: [ImportedSaleLine]

    var totalQuantity: Decimal { lines.reduce(Decimal(0)) { $0 + $1.quantity } }
}

/// Résultat de la lecture d'un fichier, présenté avant import.
struct CalendarImport: Identifiable, Sendable {
    let id = UUID()
    var grants: [ImportedGrant]
    var sales: [ImportedSale]
    var warnings: [String]

    var lotCount: Int { grants.reduce(0) { $0 + $1.lots.count } }
    var pricedLotCount: Int { grants.reduce(0) { $0 + $1.lots.filter { $0.fmvUSD != nil }.count } }
}

enum CalendarImportError: LocalizedError {
    case unreadableFile
    case headerNotFound
    case missingColumn(String)
    case noLots

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            "Le fichier n'a pas pu être lu comme du texte."
        case .headerNotFound:
            "Ligne d'en-tête introuvable : le fichier doit contenir les colonnes « Date d'attribution », « Grant ID » et « Date d'acquisition »."
        case let .missingColumn(name):
            "Colonne « \(name) » introuvable dans l'en-tête."
        case .noLots:
            "Aucun lot trouvé dans le fichier."
        }
    }
}

/// Lecture du tableau de suivi exporté d'Excel en CSV.
///
/// Format attendu (celui du classeur « Suivi RSUs ») : séparateur point-virgule ou virgule,
/// une ligne par lot, les cellules fusionnées (attribution, Grant ID, vendable, date de vente)
/// n'étant remplies que sur la première ligne de leur bloc.
enum CalendarImporter {
    // MARK: - Lecture du fichier

    static func readText(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        for encoding in [String.Encoding.utf8, .windowsCP1252, .macOSRoman] {
            if let text = String(data: data, encoding: encoding) {
                return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
            }
        }
        throw CalendarImportError.unreadableFile
    }

    // MARK: - Analyse

    private struct Columns {
        var grantDate: Int
        var grantID: Int
        var vestDate: Int
        var rate: Int
        var total: Int
        var lotQuantity: Int
        var fmvUSD: Int
        var sellable: Int?
        var saleDate: Int?
    }

    static func parse(_ text: String) throws -> CalendarImport {
        let rows = parseRows(text, delimiter: detectDelimiter(text))
        guard let headerIndex = rows.firstIndex(where: isHeader) else {
            throw CalendarImportError.headerNotFound
        }
        let columns = try mapColumns(rows[headerIndex])

        var grants: [ImportedGrant] = []
        var warnings: [String] = []
        var soldOn: Date?

        for (offset, row) in rows.dropFirst(headerIndex + 1).enumerated() {
            let lineNumber = headerIndex + offset + 2
            guard let vestDate = parseDate(cell(row, columns.vestDate)) else { continue }

            let grantDateText = cell(row, columns.grantDate)
            if !grantDateText.isEmpty {
                guard let grantDate = parseDate(grantDateText) else {
                    warnings.append("Ligne \(lineNumber) : date d'attribution illisible (« \(grantDateText) »), ligne ignorée.")
                    continue
                }
                grants.append(ImportedGrant(
                    grantDate: grantDate,
                    grantNumber: cell(row, columns.grantID),
                    totalShares: parseNumber(cell(row, columns.total)) ?? 0,
                    lots: []
                ))
                soldOn = nil
            }
            guard !grants.isEmpty else {
                warnings.append("Ligne \(lineNumber) : lot sans attribution, ignoré.")
                continue
            }

            if let sellableColumn = columns.sellable {
                let status = cell(row, sellableColumn)
                if !status.isEmpty {
                    if normalize(status).contains("vendu") {
                        soldOn = columns.saleDate.flatMap { parseDate(cell(row, $0)) }
                        if soldOn == nil {
                            warnings.append("Ligne \(lineNumber) : lots indiqués comme vendus, sans date de vente lisible.")
                        }
                    } else {
                        soldOn = nil
                    }
                }
            }

            guard let quantity = parseNumber(cell(row, columns.lotQuantity)), quantity > 0 else {
                warnings.append("Ligne \(lineNumber) : quantité illisible, lot ignoré.")
                continue
            }
            var fmv = parseNumber(cell(row, columns.fmvUSD))
            var rate = parseNumber(cell(row, columns.rate))
            if (fmv ?? 0) <= 0 || (rate ?? 0) <= 0 {
                if (fmv ?? 0) > 0 || (rate ?? 0) > 0 {
                    warnings.append("Ligne \(lineNumber) : cours ou taux manquant, lot importé sans valeur au vesting.")
                }
                fmv = nil
                rate = nil
            }
            var lotSoldOn = soldOn
            if let sold = lotSoldOn, sold < vestDate {
                warnings.append("Ligne \(lineNumber) : vente du \(Fmt.date(sold)) antérieure au vesting, ignorée pour ce lot.")
                lotSoldOn = nil
            }
            grants[grants.count - 1].lots.append(ImportedLot(
                vestDate: vestDate, quantity: quantity, fmvUSD: fmv, eurPerUsd: rate, soldOn: lotSoldOn
            ))
        }

        guard grants.contains(where: { !$0.lots.isEmpty }) else { throw CalendarImportError.noLots }

        for grant in grants where grant.totalShares > 0 && grant.lotsTotal != grant.totalShares {
            let name = grant.grantNumber.isEmpty ? Fmt.date(grant.grantDate) : "n° \(grant.grantNumber)"
            warnings.append("Attribution \(name) : les lots totalisent \(Fmt.qty(grant.lotsTotal)) actions pour \(Fmt.qty(grant.totalShares)) attribuées.")
        }

        return CalendarImport(grants: grants, sales: sales(from: grants), warnings: warnings)
    }

    /// Regroupe les lots vendus par date de vente.
    static func sales(from grants: [ImportedGrant]) -> [ImportedSale] {
        var byDate: [Date: [ImportedSaleLine]] = [:]
        for grant in grants {
            for lot in grant.lots {
                guard let date = lot.soldOn else { continue }
                byDate[date, default: []].append(
                    ImportedSaleLine(grantNumber: grant.grantNumber, vestDate: lot.vestDate, quantity: lot.quantity)
                )
            }
        }
        return byDate
            .map { ImportedSale(date: $0.key, lines: $0.value) }
            .sorted { $0.date < $1.date }
    }

    // MARK: - En-tête

    private static func isHeader(_ row: [String]) -> Bool {
        let cells = row.map(normalize)
        return cells.contains { $0.contains("grant") } && cells.contains { $0.contains("acquisition") }
    }

    private static func mapColumns(_ header: [String]) throws -> Columns {
        let cells = header.map(normalize)
        func find(_ name: String, _ predicate: (String) -> Bool) throws -> Int {
            guard let index = cells.firstIndex(where: predicate) else {
                throw CalendarImportError.missingColumn(name)
            }
            return index
        }
        let grantDate = try find("Date d'attribution") { $0.contains("attribution") }
        let grantID = try find("Grant ID") { $0.contains("grant") }
        let vestDate = try find("Date d'acquisition") { $0.contains("date") && $0.contains("acquisition") }
        let rate = try find("Taux de change") { $0.contains("taux") }
        // « Nombre d'actions » couvre deux colonnes : total de l'attribution, puis quantité du lot.
        let total = try find("Nombre d'actions") { $0.contains("nombre") }
        // « Valeur d'acquisition » couvre deux colonnes : en dollars, puis en euros.
        let fmv = try find("Valeur d'acquisition") { $0.contains("valeur") && $0.contains("acquisition") }
        return Columns(
            grantDate: grantDate,
            grantID: grantID,
            vestDate: vestDate,
            rate: rate,
            total: total,
            lotQuantity: total + 1,
            fmvUSD: fmv,
            sellable: cells.firstIndex { $0.contains("vendable") },
            saleDate: cells.firstIndex { $0.contains("date de vente") }
        )
    }

    // MARK: - Utilitaires

    private static func cell(_ row: [String], _ index: Int) -> String {
        index < row.count ? row[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    /// Minuscules, sans accents, espaces et retours à la ligne réduits à un espace.
    static func normalize(_ text: String) -> String {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Point-virgule si les premières lignes en contiennent plus que de virgules.
    static func detectDelimiter(_ text: String) -> Character {
        let sample = text.prefix(4000)
        let semicolons = sample.filter { $0 == ";" }.count
        let commas = sample.filter { $0 == "," }.count
        return semicolons >= commas ? ";" : ","
    }

    /// Découpe un CSV en lignes et cellules, en gérant les guillemets et les retours à la ligne entre guillemets.
    static func parseRows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character? = nil

        func nextChar() -> Character? {
            if let char = pending {
                pending = nil
                return char
            }
            return iterator.next()
        }

        while let char = nextChar() {
            if inQuotes {
                if char == "\"" {
                    if let following = nextChar() {
                        if following == "\"" {
                            field.append("\"")
                        } else {
                            inQuotes = false
                            pending = following
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(char)
                }
            } else if char == "\"" {
                inQuotes = true
            } else if char == delimiter {
                row.append(field)
                field = ""
            } else if char == "\n" || char == "\r\n" || char == "\r" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    /// Lit « 2 400 », « $52,10 », « 0,8500 € », « 1,234.56 » ou « 1.234,56 ».
    static func parseNumber(_ text: String) -> Decimal? {
        var kept = text.filter { $0.isNumber || $0 == "," || $0 == "." || $0 == "-" }
        guard kept.contains(where: \.isNumber) else { return nil }
        let lastComma = kept.lastIndex(of: ",")
        let lastDot = kept.lastIndex(of: ".")
        switch (lastComma, lastDot) {
        case let (comma?, dot?):
            if comma > dot {
                kept = kept.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                kept = kept.replacingOccurrences(of: ",", with: "")
            }
        case (_?, nil):
            kept = kept.replacingOccurrences(of: ",", with: ".")
        default:
            break
        }
        return Decimal(string: kept, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Lit « 15/03/2026 » ou « 2026-03-15 », à minuit heure locale.
    static func parseDate(_ text: String, calendar: Calendar = .current) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts: [Int]
        let isISO: Bool
        if trimmed.contains("/") {
            parts = trimmed.split(separator: "/").compactMap { Int($0) }
            isISO = false
        } else if trimmed.contains("-") {
            parts = trimmed.split(separator: "-").compactMap { Int($0) }
            isISO = true
        } else {
            return nil
        }
        guard parts.count == 3 else { return nil }
        let (day, month, year) = isISO ? (parts[2], parts[1], parts[0]) : (parts[0], parts[1], parts[2])
        guard (1...31).contains(day), (1...12).contains(month), year > 1900 else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }
}
