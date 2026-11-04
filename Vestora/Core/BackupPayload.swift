import CryptoKit
import Foundation

/// Décimal enregistré en texte dans l'archive : aucun passage par `Double`, donc aucune perte de précision.
struct ExactDecimal: Codable, Equatable, Sendable {
    var value: Decimal

    init(_ value: Decimal) {
        self.value = value
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = Decimal(string: text, locale: Self.posix) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Nombre illisible : \(text)")
        }
        self.value = value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value.description)
    }
}

extension Optional where Wrapped == Decimal {
    var exact: ExactDecimal? { map(ExactDecimal.init) }
}

/// Valeur d'un réglage de l'app (UserDefaults).
enum SettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case string(String)

    private enum CodingKeys: String, CodingKey { case bool, int, string }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try container.decodeIfPresent(Bool.self, forKey: .bool) {
            self = .bool(value)
        } else if let value = try container.decodeIfPresent(Int.self, forKey: .int) {
            self = .int(value)
        } else {
            self = .string(try container.decode(String.self, forKey: .string))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .bool(let value): try container.encode(value, forKey: .bool)
        case .int(let value): try container.encode(value, forKey: .int)
        case .string(let value): try container.encode(value, forKey: .string)
        }
    }
}

/// Contenu d'une sauvegarde, indépendant de SwiftData : une archive reste lisible
/// même si le modèle de données évolue (on ajoute alors des champs facultatifs).
struct BackupPayload: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var formatVersion: Int = BackupPayload.currentVersion
    var createdAt: Date
    var appVersion: String
    var grants: [GrantRecord] = []
    var sales: [SaleRecord] = []
    var corporateActions: [CorporateActionRecord] = []
    var taxProfiles: [TaxProfileRecord] = []
    var taxParameters: [TaxParametersRecord] = []
    var settings: [String: SettingValue] = [:]

    struct GrantRecord: Codable, Equatable, Sendable {
        var uuid: UUID
        var grantNumber: String
        var grantDate: Date
        var sharesGranted: ExactDecimal
        var note: String
        var lots: [LotRecord]
    }

    struct LotRecord: Codable, Equatable, Sendable {
        var uuid: UUID
        var vestDate: Date
        var rawQuantity: ExactDecimal
        var fmvUSD: ExactDecimal?
        var eurPerUsd: ExactDecimal?
        var fxSource: String
    }

    struct SaleRecord: Codable, Equatable, Sendable {
        var uuid: UUID
        var saleDate: Date
        var priceUSD: ExactDecimal
        var eurPerUsd: ExactDecimal
        var fxSource: String
        var feesUSD: ExactDecimal
        var otherFeesEUR: ExactDecimal
        var note: String
        /// Absent des archives 0.1.0.
        var broker: String?
        var repatriationEurPerUsd: ExactDecimal?
        var repatriationDate: Date?
        var lines: [SaleLineRecord]
    }

    struct SaleLineRecord: Codable, Equatable, Sendable {
        var uuid: UUID
        var rawQuantity: ExactDecimal
        /// Lot d'origine ; vide si le lot a été supprimé.
        var lotUUID: UUID?
    }

    struct CorporateActionRecord: Codable, Equatable, Sendable {
        var uuid: UUID
        var date: Date
        var ratio: ExactDecimal
        var note: String
    }

    struct TaxProfileRecord: Codable, Equatable, Sendable {
        var year: Int
        var netTaxableIncome: ExactDecimal
        var parts: ExactDecimal
        var isCouple: Bool
        var carriedLosses: ExactDecimal
        var taxReductions: ExactDecimal
        var taxCredits: ExactDecimal
        var withholdingPaid: ExactDecimal
        var priorIncome1: ExactDecimal?
        var priorIncome2: ExactDecimal?
        var priorIncome3: ExactDecimal?
        /// Cases de la déclaration, telles que stockées par l'app (JSON).
        var boxesData: Data
        var children: Int
        var advanceReceived: ExactDecimal
        var priorReferenceIncome1: ExactDecimal?
        var priorReferenceIncome2: ExactDecimal?
        /// Avis d'imposition, tel que stocké par l'app (JSON).
        var noticeData: Data
    }

    struct TaxParametersRecord: Codable, Equatable, Sendable {
        var year: Int
        var rulesData: Data
        var updatedAt: Date
    }

    /// Résumé affiché avant une restauration.
    struct Summary: Equatable, Sendable {
        var grants: Int
        var lots: Int
        var sales: Int
        var taxYears: [Int]
        var settings: Int
    }

    var summary: Summary {
        Summary(
            grants: grants.count,
            lots: grants.reduce(0) { $0 + $1.lots.count },
            sales: sales.count,
            taxYears: Set(taxProfiles.map(\.year) + taxParameters.map(\.year)).sorted(),
            settings: settings.count
        )
    }

    /// Empreinte du contenu, hors date de création et version de l'app :
    /// deux instantanés des mêmes données ont la même empreinte.
    var fingerprint: String {
        var neutral = self
        neutral.createdAt = .distantPast
        neutral.appVersion = ""
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(neutral)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// Archives 0.1.0 : le numéro d'attribution s'appelait « schwabID ».
extension BackupPayload.GrantRecord {
    private enum CodingKeys: String, CodingKey {
        case uuid, grantNumber, grantDate, sharesGranted, note, lots
        case legacyGrantNumber = "schwabID"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try container.decode(UUID.self, forKey: .uuid)
        grantNumber = try container.decodeIfPresent(String.self, forKey: .grantNumber)
            ?? container.decodeIfPresent(String.self, forKey: .legacyGrantNumber) ?? ""
        grantDate = try container.decode(Date.self, forKey: .grantDate)
        sharesGranted = try container.decode(ExactDecimal.self, forKey: .sharesGranted)
        note = try container.decode(String.self, forKey: .note)
        lots = try container.decode([BackupPayload.LotRecord].self, forKey: .lots)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uuid, forKey: .uuid)
        try container.encode(grantNumber, forKey: .grantNumber)
        try container.encode(grantDate, forKey: .grantDate)
        try container.encode(sharesGranted, forKey: .sharesGranted)
        try container.encode(note, forKey: .note)
        try container.encode(lots, forKey: .lots)
    }
}
