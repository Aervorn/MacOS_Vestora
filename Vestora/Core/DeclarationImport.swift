import Foundation

/// Lecture du texte d'une déclaration de revenus en ligne (récapitulatif PDF d'impots.gouv.fr).
///
/// La page « Déclaration des revenus » liste les cases ainsi :
/// `1AJ Salaires - Déclarant 1 : 85408`. Les détails connus de l'administration reprennent
/// les codes suivis d'une parenthèse (`1AJ) Salaires…`) : ils sont ignorés.
enum DeclarationImport {
    struct Result: Sendable {
        var boxes: [DeclarationBox] = []
        /// Cases de vente d'actions trouvées et écartées (calculées par l'app).
        var skippedShareBoxes: [DeclarationBox] = []
        /// Avance de 60 % reçue en janvier (somme des déclarants).
        var advanceReceived: Decimal?
        /// Nombre d'enfants à charge (case F de la page 1), si lisible.
        var children: Int?
    }

    static func parse(_ text: String) -> Result {
        var result = Result()
        var seen = Set<String>()
        let pattern = #"^\s*([0-9][A-Z]{2})\s+(.+?)\s*:\s*([0-9][0-9 \x{00A0}\x{202F}]*)\s*(?:€|euros)?\s*$"#
        let regex = try! NSRegularExpression(pattern: pattern)
        for line in text.components(separatedBy: .newlines) {
            let range = NSRange(line.startIndex..., in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  let codeRange = Range(match.range(at: 1), in: line),
                  let labelRange = Range(match.range(at: 2), in: line),
                  let amountRange = Range(match.range(at: 3), in: line),
                  let amount = number(String(line[amountRange])) else { continue }
            let code = String(line[codeRange])
            guard seen.insert(code).inserted else { continue }
            var box = DeclarationBox(code: code, amount: amount)
            if BoxCatalog.entry(for: code) == nil {
                box.note = String(line[labelRange]).trimmingCharacters(in: .whitespaces)
            }
            if box.kind == .shareSale {
                result.skippedShareBoxes.append(box)
            } else {
                result.boxes.append(box)
            }
        }
        result.advanceReceived = advance(in: text)
        result.children = children(in: text)
        return result
    }

    /// « Avance de 60 % … : Déclarant 1 : 753 / Déclarant 2 : 752 ».
    static func advance(in text: String) -> Decimal? {
        guard let start = text.range(of: "Avance de 60") else { return nil }
        let tail = String(text[start.upperBound...].prefix(400))
        let regex = try! NSRegularExpression(pattern: #"Déclarant\s*[12]\s*:\s*([0-9][0-9 \x{00A0}\x{202F}]*)"#)
        let matches = regex.matches(in: tail, range: NSRange(tail.startIndex..., in: tail))
        let values = matches.compactMap { match -> Decimal? in
            guard let range = Range(match.range(at: 1), in: tail) else { return nil }
            return number(String(tail[range]))
        }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// Nombre d'enfants mineurs à charge : « … quel que soit l'âge . . . F 2 ».
    static func children(in text: String) -> Int? {
        // Selon l'ordre du texte : « … l'âge . . . F 2 », ou « 2 » sur la ligne précédente.
        let patterns = [
            #"quel que soit l.âge[ .]*F[ \t]+([0-9]{1,2})\b"#,
            #"\n[ \t]*([0-9]{1,2})[ \t]*\n[^\n]*quel que soit l.âge[ .]*F[ \t]*\n"#,
        ]
        for pattern in patterns {
            let regex = try! NSRegularExpression(pattern: pattern)
            if let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                return Int(text[range])
            }
        }
        return nil
    }

    /// « 85 408 » ou « 85408 » → 85408.
    static func number(_ text: String) -> Decimal? {
        let digits = text.filter(\.isNumber)
        return digits.isEmpty ? nil : Decimal(string: digits)
    }
}

/// Lecture d'un avis d'impôt sur le revenu.
enum NoticeImport {
    /// Intitulés recherchés : courts, pour résister aux variantes de l'avis (apostrophes, renvois).
    enum Field: CaseIterable {
        case taxableIncome, progressiveTax, reductions, flatTax, netIncomeTax, socialCharges, totalDue, referenceIncome

        var labels: [String] {
            switch self {
            case .taxableIncome: ["Revenu imposable"]
            case .progressiveTax: ["soumis au barème"]
            case .reductions: ["Total des réductions"]
            case .flatTax: ["Impôt proportionnel"]
            case .netIncomeTax: ["Total de l'impôt sur le revenu net", "Total de l’impôt sur le revenu net", "impôt sur le revenu net"]
            case .socialCharges: ["prélèvements sociaux nets"]
            case .totalDue: ["RESTANT A PAYER", "RESTANT À PAYER"]
            case .referenceIncome: ["Revenu fiscal de référence"]
            }
        }
    }

    /// Lecture à partir d'une fonction qui donne, pour un intitulé, les lignes candidates de l'avis
    /// (dans l'app : des bandes de la page PDF à la hauteur de l'intitulé, de plus en plus hautes).
    static func parse(lineFor: (String) -> [String]) -> NoticeReference {
        var reference = NoticeReference()
        for field in Field.allCases {
            var value: Decimal?
            search: for label in field.labels {
                for line in lineFor(label) {
                    if let amount = amount(in: line, after: label) {
                        value = amount
                        break search
                    }
                }
            }
            switch field {
            case .taxableIncome: reference.taxableIncome = value
            case .progressiveTax: reference.progressiveTax = value
            case .reductions: reference.reductions = value
            case .flatTax: reference.flatTax = value
            case .netIncomeTax: reference.netIncomeTax = value
            case .socialCharges: reference.socialCharges = value
            case .totalDue: reference.totalDue = value
            case .referenceIncome: reference.referenceIncome = value
            }
        }
        return reference
    }

    /// Lecture d'un texte déjà mis en lignes : la première ligne qui contient l'intitulé.
    static func parse(_ text: String) -> NoticeReference {
        let lines = text.components(separatedBy: .newlines)
        return parse { label in
            let wanted = normalize(label)
            return lines.filter { normalize($0).contains(wanted) }
        }
    }

    /// Montant qui suit l'intitulé sur sa ligne : le dernier nombre après l'intitulé.
    static func amount(in line: String, after label: String) -> Decimal? {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let cleaned = line.replacingOccurrences(of: "’", with: "'")
        let wanted = label.replacingOccurrences(of: "’", with: "'")
        guard let range = cleaned.range(of: wanted, options: options) else { return lastAmount(in: cleaned) }
        return lastAmount(in: String(cleaned[range.upperBound...]))
    }

    /// Dernier montant d'une ligne : groupes de chiffres séparés par des espaces simples (« 238 694 »).
    static func lastAmount(in text: String) -> Decimal? {
        let regex = try! NSRegularExpression(pattern: #"\d{1,3}(?:[ \x{00A0}\x{202F}]\d{3})+(?:,\d{2})?|\d+(?:,\d{2})?"#)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let last = matches.last, let range = Range(last.range, in: text) else { return nil }
        var token = String(text[range])
        if let comma = token.firstIndex(of: ",") { token = String(token[..<comma]) }
        let digits = token.filter(\.isNumber)
        // Un nombre de 1 ou 2 chiffres juste après l'intitulé est un renvoi de notice, pas un montant.
        guard digits.count >= 3 || matches.count == 1 && !text.contains(".") else { return nil }
        return Decimal(string: digits)
    }

    private static func normalize(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
    }
}
