import Foundation
import SwiftData

/// Une attribution de RSU : regroupe les lots qui en découlent.
@Model
final class Grant {
    var uuid: UUID = UUID()
    /// Numéro de l'attribution chez le broker (« Grant ID »).
    /// `originalName` : nom de la propriété dans les versions 0.1.0, pour garder les numéros déjà saisis.
    @Attribute(originalName: "schwabID") var grantNumber: String = ""
    var grantDate: Date = Date()
    /// Nombre total d'actions attribuées.
    var sharesGranted: Decimal = 0
    var note: String = ""

    @Relationship(deleteRule: .cascade, inverse: \VestLot.grant)
    var lots: [VestLot] = []

    init(grantDate: Date, sharesGranted: Decimal, grantNumber: String = "", note: String = "") {
        self.grantDate = grantDate
        self.sharesGranted = sharesGranted
        self.grantNumber = grantNumber
        self.note = note
    }

    var sortedLots: [VestLot] { lots.sorted { $0.vestDate < $1.vestDate } }

    /// Somme des quantités des lots, à comparer au nombre d'actions attribuées.
    var lotsTotal: Decimal { lots.reduce(Decimal(0)) { $0 + $1.rawQuantity } }
}

/// Origine du taux de change d'un lot ou d'une vente.
enum FXSource: String, Codable, CaseIterable, Identifiable {
    case ecb
    case manual
    case imported

    var id: Self { self }
    var label: String {
        switch self {
        case .ecb: "BCE"
        case .manual: "Saisi"
        case .imported: "Importé"
        }
    }
}

/// Un lot : un vesting d'une attribution.
@Model
final class VestLot {
    var uuid: UUID = UUID()
    var vestDate: Date = Date()
    /// Quantité acquise, en actions d'aujourd'hui.
    var rawQuantity: Decimal = 0
    /// Cours de l'action au vesting, en USD. Vide pour un lot à venir.
    var fmvUSD: Decimal?
    /// Nombre d'euros pour 1 $ au jour du vesting. Vide pour un lot à venir.
    var eurPerUsd: Decimal?
    var fxSourceRaw: String = FXSource.manual.rawValue
    var grant: Grant?

    @Relationship(deleteRule: .nullify, inverse: \SaleLine.lot)
    var saleLines: [SaleLine] = []

    init(vestDate: Date, rawQuantity: Decimal, fmvUSD: Decimal? = nil, eurPerUsd: Decimal? = nil) {
        self.vestDate = vestDate
        self.rawQuantity = rawQuantity
        self.fmvUSD = fmvUSD
        self.eurPerUsd = eurPerUsd
    }

    var fxSource: FXSource {
        get { FXSource(rawValue: fxSourceRaw) ?? .manual }
        set { fxSourceRaw = newValue.rawValue }
    }

    var facts: LotFacts {
        LotFacts(
            id: uuid,
            grantDate: grant?.grantDate,
            vestDate: vestDate,
            rawQuantity: rawQuantity,
            fmvUSD: fmvUSD,
            eurPerUsd: eurPerUsd
        )
    }

    var hasSales: Bool { !saleLines.isEmpty }
}

/// Une vente réelle, telle qu'exécutée chez le broker.
@Model
final class Sale {
    var uuid: UUID = UUID()
    var saleDate: Date = Date()
    /// Cours de vente en USD.
    var priceUSD: Decimal = 0
    /// Nombre d'euros pour 1 $ au jour de la vente.
    var eurPerUsd: Decimal = 0
    var fxSourceRaw: String = FXSource.manual.rawValue
    /// Commission et frais du broker, en USD.
    var feesUSD: Decimal = 0
    /// Frais de change et de virement vers la banque française, en €.
    var otherFeesEUR: Decimal = 0
    var note: String = ""
    /// Broker qui a exécuté la vente (texte libre, facultatif).
    var broker: String = ""
    /// Taux obtenu en rapatriant les dollars vers la banque française (€ pour 1 $), s'il diffère du taux du jour.
    var repatriationEurPerUsd: Decimal?
    var repatriationDate: Date?

    @Relationship(deleteRule: .cascade, inverse: \SaleLine.sale)
    var lines: [SaleLine] = []

    init(saleDate: Date, priceUSD: Decimal, eurPerUsd: Decimal) {
        self.saleDate = saleDate
        self.priceUSD = priceUSD
        self.eurPerUsd = eurPerUsd
    }

    var fxSource: FXSource {
        get { FXSource(rawValue: fxSourceRaw) ?? .manual }
        set { fxSourceRaw = newValue.rawValue }
    }

    /// Vente importée dont le cours ou le taux reste à saisir.
    var isIncomplete: Bool { priceUSD <= 0 || eurPerUsd <= 0 }

    /// Quantité totale vendue.
    var totalRawQuantity: Decimal {
        lines.reduce(Decimal(0)) { $0 + $1.rawQuantity }
    }

    var grossProceedsEUR: Decimal {
        PositionMath.grossProceedsEUR(rawQuantity: totalRawQuantity, priceUSD: priceUSD, eurPerUsd: eurPerUsd)
    }

    /// Dollars restant chez le broker après ses frais.
    var netProceedsUSD: Decimal { totalRawQuantity * priceUSD - feesUSD }

    /// Gain (ou perte) de change du rapatriement : écart entre le taux obtenu et celui du jour de la vente.
    /// L'impôt reste calculé au taux du jour de la vente.
    var fxGainEUR: Decimal {
        guard !isIncomplete, let rate = repatriationEurPerUsd, rate > 0 else { return 0 }
        return netProceedsUSD * (rate - eurPerUsd)
    }
}

/// La part d'une vente prise sur un lot donné.
@Model
final class SaleLine {
    var uuid: UUID = UUID()
    /// Quantité vendue sur ce lot.
    var rawQuantity: Decimal = 0
    var sale: Sale?
    var lot: VestLot?

    init(rawQuantity: Decimal) {
        self.rawQuantity = rawQuantity
    }

    var facts: SaleLineFacts? {
        guard let sale, let lot else { return nil }
        return SaleLineFacts(saleID: sale.uuid, lotID: lot.uuid, saleDate: sale.saleDate, rawQuantity: rawQuantity)
    }
}

/// Une opération sur titres (pour l'instant, uniquement les splits).
///
/// Les brokers réaffichent en général l'historique ajusté après un split : un split ne doit être enregistré ici
/// que si des valeurs ont été saisies dans les unités d'avant ce split.
@Model
final class CorporateAction {
    var uuid: UUID = UUID()
    /// Premier jour de cotation ajustée.
    var date: Date = Date()
    /// Actions nouvelles pour une ancienne.
    var ratio: Decimal = 1
    var note: String = ""

    init(date: Date, ratio: Decimal, note: String = "") {
        self.date = date
        self.ratio = ratio
        self.note = note
    }

    var splitEvent: SplitEvent { SplitEvent(date: date, ratio: ratio) }
}

extension Array where Element == CorporateAction {
    var splitEvents: [SplitEvent] { map(\.splitEvent) }
}

/// Situation du foyer pour une année de revenus (hors RSU), saisie dans l'écran Fiscalité.
@Model
final class TaxYearProfile {
    var year: Int = 0
    /// Revenu net imposable du foyer, hors ventes d'actions.
    var netTaxableIncome: Decimal = 0
    var parts: Decimal = 1
    var isCouple: Bool = false
    /// Moins-values de cession reportables des années précédentes.
    var carriedLosses: Decimal = 0
    var taxReductions: Decimal = 0
    var taxCredits: Decimal = 0
    /// Prélèvement à la source payé sur l'année.
    var withholdingPaid: Decimal = 0
    /// Revenus nets imposables des 3 années précédentes (système du quotient), de N-1 à N-3.
    var priorIncome1: Decimal?
    var priorIncome2: Decimal?
    var priorIncome3: Decimal?

    var priorIncomes: [Decimal?] { [priorIncome1, priorIncome2, priorIncome3] }

    // Revenus du foyer (cases de la déclaration)
    /// Cases saisies ou importées, en JSON.
    var boxesData: Data = Data()
    var children: Int = 0
    /// Avance de 60 % sur réductions et crédits, reçue en janvier.
    var advanceReceived: Decimal = 0
    /// Revenus fiscaux de référence des deux années précédentes (lissage de la CEHR).
    var priorReferenceIncome1: Decimal?
    var priorReferenceIncome2: Decimal?
    /// Valeurs relevées sur l'avis d'imposition, en JSON.
    var noticeData: Data = Data()

    var boxes: [DeclarationBox] {
        get { (try? JSONDecoder().decode([DeclarationBox].self, from: boxesData)) ?? [] }
        set { boxesData = (try? JSONEncoder().encode(newValue.sorted { $0.code < $1.code })) ?? Data() }
    }

    var noticeReference: NoticeReference? {
        get { noticeData.isEmpty ? nil : try? JSONDecoder().decode(NoticeReference.self, from: noticeData) }
        set { noticeData = newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data() }
    }

    var priorReferenceIncomes: [Decimal] {
        [priorReferenceIncome1, priorReferenceIncome2].compactMap { $0 }
    }

    /// Foyer pour le calcul : d'après les cases de la déclaration si elles existent, sinon les champs saisis.
    func household(rules: TaxRules) -> Household {
        let boxes = self.boxes
        guard !boxes.isEmpty else {
            var household = self.household
            household.children = children
            household.advanceReceived = advanceReceived
            household.priorReferenceIncomes = priorReferenceIncomes
            return household
        }
        return Household(
            declaration: DeclarationSummary.compute(boxes: boxes, rules: rules),
            parts: parts, isCouple: isCouple, children: children,
            carriedLosses: carriedLosses, advanceReceived: advanceReceived,
            priorReferenceIncomes: priorReferenceIncomes
        )
    }

    init(year: Int) {
        self.year = year
    }

    var household: Household {
        Household(
            netTaxableIncome: netTaxableIncome, parts: parts, isCouple: isCouple, carriedLosses: carriedLosses,
            taxReductions: taxReductions, taxCredits: taxCredits, withholdingPaid: withholdingPaid
        )
    }
}

/// Paramètres fiscaux d'une année, modifiables (stockés en JSON).
@Model
final class TaxYearParameters {
    var year: Int = 0
    var rulesData: Data = Data()
    var updatedAt: Date = Date()

    init(rules: TaxRules) {
        self.year = rules.year
        self.rules = rules
    }

    var rules: TaxRules {
        get { (try? JSONDecoder().decode(TaxRules.self, from: rulesData)) ?? TaxRules.defaults(for: year) }
        set {
            rulesData = (try? JSONEncoder().encode(newValue)) ?? Data()
            updatedAt = .now
        }
    }
}

extension Sale {
    var saleFacts: SaleFacts {
        SaleFacts(
            id: uuid,
            date: saleDate,
            priceUSD: priceUSD,
            eurPerUsd: eurPerUsd,
            feesUSD: feesUSD,
            otherFeesEUR: otherFeesEUR,
            lines: lines.compactMap { line in
                line.lot.map { SaleFacts.Line(lot: $0.facts, rawQuantity: line.rawQuantity) }
            }
        )
    }
}
