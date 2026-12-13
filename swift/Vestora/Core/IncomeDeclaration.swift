import Foundation

/// Rôle d'une case de la déclaration dans le calcul de l'impôt.
enum BoxKind: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Salaires et assimilés du déclarant 1 ou 2 (abattement de 10 %).
    case salary1, salary2
    /// Autres revenus imposés au barème, sans abattement.
    case otherIncome
    /// Revenus imposés à 12,8 % et soumis aux prélèvements sociaux (dividendes, intérêts).
    case flatIncome
    /// Revenus déjà soumis aux prélèvements sociaux (à retirer de leur base).
    case alreadySocial
    /// Charges déductibles du revenu (CSG déductible, pensions alimentaires…).
    case deduction
    /// Dons aux personnes en difficulté (75 %) et autres dons (66 %).
    case donationHardship, donationOther
    /// Frais de garde d'un enfant de moins de 6 ans (50 %, 3 500 € par enfant).
    case childcare
    /// Emploi d'un salarié à domicile (crédit de 50 %).
    case homeEmployment
    /// Avance immédiate déjà perçue pour l'emploi à domicile (rajoutée au solde).
    case homeAdvance
    /// Crédits d'impôt directs (prélèvement forfaitaire déjà versé, impôt payé à l'étranger…).
    case credit
    /// Autre réduction d'impôt, au montant de la réduction.
    case reduction
    /// Prélèvement à la source déjà payé.
    case withholding
    /// Case de vente d'actions : calculée par l'app, jamais saisie.
    case shareSale
    /// Information sans effet sur le calcul.
    case info

    var id: Self { self }

    var label: String {
        switch self {
        case .salary1: "Salaires, déclarant 1"
        case .salary2: "Salaires, déclarant 2"
        case .otherIncome: "Autre revenu au barème"
        case .flatIncome: "Revenu à 12,8 %"
        case .alreadySocial: "Déjà soumis aux prélèvements sociaux"
        case .deduction: "Charge déductible"
        case .donationHardship: "Dons, personnes en difficulté"
        case .donationOther: "Autres dons"
        case .childcare: "Frais de garde"
        case .homeEmployment: "Emploi à domicile"
        case .homeAdvance: "Avance immédiate perçue"
        case .credit: "Crédit d'impôt"
        case .reduction: "Réduction d'impôt"
        case .withholding: "Prélèvement à la source"
        case .shareSale: "Vente d'actions (calculée)"
        case .info: "Information"
        }
    }

    /// Ordre d'affichage par grande famille.
    var section: String {
        switch self {
        case .salary1, .salary2, .otherIncome: "Revenus au barème"
        case .flatIncome, .alreadySocial: "Revenus de capitaux"
        case .deduction: "Charges déductibles"
        case .donationHardship, .donationOther, .reduction: "Réductions d'impôt"
        case .childcare, .homeEmployment, .homeAdvance, .credit: "Crédits d'impôt"
        case .withholding: "Prélèvement à la source"
        case .shareSale: "Ventes d'actions"
        case .info: "Pour information"
        }
    }
}

/// Cases connues de la déclaration 2042.
enum BoxCatalog {
    struct Entry: Sendable {
        var label: String
        var kind: BoxKind
    }

    static let entries: [String: Entry] = [
        "1AJ": Entry(label: "Salaires, déclarant 1", kind: .salary1),
        "1BJ": Entry(label: "Salaires, déclarant 2", kind: .salary2),
        "1AP": Entry(label: "Autres revenus imposables, déclarant 1", kind: .salary1),
        "1BP": Entry(label: "Autres revenus imposables, déclarant 2", kind: .salary2),
        "1GB": Entry(label: "Revenus d'activité non salariée imposables comme salaires, déclarant 1", kind: .salary1),
        "1HB": Entry(label: "Revenus d'activité non salariée imposables comme salaires, déclarant 2", kind: .salary2),
        "1TT": Entry(label: "Gains de levée d'options et assimilés (part au-delà de 300 000 €)", kind: .shareSale),
        "1UT": Entry(label: "Gains de levée d'options et assimilés, déclarant 2", kind: .shareSale),
        "1TZ": Entry(label: "Gain d'acquisition d'actions gratuites", kind: .shareSale),
        "1WZ": Entry(label: "Abattement de 50 % sur actions gratuites", kind: .shareSale),
        "3VG": Entry(label: "Plus-value de cession", kind: .shareSale),
        "3VH": Entry(label: "Moins-value de cession", kind: .shareSale),
        "2DC": Entry(label: "Dividendes ouvrant droit à abattement", kind: .flatIncome),
        "2TS": Entry(label: "Autres revenus distribués", kind: .flatIncome),
        "2TR": Entry(label: "Produits de placement à revenu fixe", kind: .flatIncome),
        "2FU": Entry(label: "Revenus imposables de titres non cotés", kind: .flatIncome),
        "2TT": Entry(label: "Intérêts des prêts participatifs", kind: .flatIncome),
        "2BH": Entry(label: "Revenus déjà soumis aux prélèvements sociaux", kind: .alreadySocial),
        "2CK": Entry(label: "Prélèvement forfaitaire déjà versé", kind: .credit),
        "8VL": Entry(label: "Impôt payé à l'étranger sur revenus de capitaux et plus-values", kind: .credit),
        "6DE": Entry(label: "CSG déductible", kind: .deduction),
        "6GI": Entry(label: "Pensions alimentaires versées à des enfants majeurs", kind: .deduction),
        "6GU": Entry(label: "Autres pensions alimentaires versées", kind: .deduction),
        "6NS": Entry(label: "Versements sur un plan d'épargne retraite, déclarant 1", kind: .deduction),
        "6NT": Entry(label: "Versements sur un plan d'épargne retraite, déclarant 2", kind: .deduction),
        "6QS": Entry(label: "Cotisations retraite d'entreprise, déclarant 1 (plafond épargne retraite)", kind: .info),
        "6QT": Entry(label: "Cotisations retraite d'entreprise, déclarant 2 (plafond épargne retraite)", kind: .info),
        "7UD": Entry(label: "Dons aux personnes en difficulté", kind: .donationHardship),
        "7UF": Entry(label: "Autres dons", kind: .donationOther),
        "7GA": Entry(label: "Frais de garde, 1er enfant de moins de 6 ans", kind: .childcare),
        "7GB": Entry(label: "Frais de garde, 2e enfant de moins de 6 ans", kind: .childcare),
        "7GC": Entry(label: "Frais de garde, 3e enfant de moins de 6 ans", kind: .childcare),
        "7DB": Entry(label: "Emploi d'un salarié à domicile", kind: .homeEmployment),
        "7HB": Entry(label: "Avance immédiate du crédit d'impôt pour l'emploi à domicile", kind: .homeAdvance),
        "8HV": Entry(label: "Prélèvement à la source sur salaires, déclarant 1", kind: .withholding),
        "8IV": Entry(label: "Prélèvement à la source sur salaires, déclarant 2", kind: .withholding),
        "8HW": Entry(label: "Prélèvement à la source sur salaires, personne à charge 1", kind: .withholding),
    ]

    static func entry(for code: String) -> Entry? { entries[code.uppercased()] }

    /// Codes de case valides : un chiffre puis deux lettres (« 7UD »).
    static func isValidCode(_ code: String) -> Bool {
        code.range(of: "^[0-9][A-Z]{2}$", options: .regularExpression) != nil
    }
}

/// Une case de la déclaration et son montant.
struct DeclarationBox: Codable, Hashable, Identifiable, Sendable {
    var code: String
    var amount: Decimal
    /// Rôle choisi pour une case inconnue du catalogue.
    var customKind: BoxKind?
    var note: String = ""

    var id: String { code }
    var kind: BoxKind { BoxCatalog.entry(for: code)?.kind ?? customKind ?? .info }
    var label: String { BoxCatalog.entry(for: code)?.label ?? (note.isEmpty ? "Case \(code)" : note) }
}

/// Ce que donnent les cases d'une déclaration, hors ventes d'actions.
struct DeclarationSummary: Codable, Hashable, Sendable {
    var salary1Gross: Decimal = 0
    var salary2Gross: Decimal = 0
    var salary1Deduction: Decimal = 0
    var salary2Deduction: Decimal = 0
    var otherIncome: Decimal = 0
    var deductions: Decimal = 0
    var flatIncome: Decimal = 0
    var alreadySocial: Decimal = 0
    var donationsHardship: Decimal = 0
    var donationsOther: Decimal = 0
    var childcare: [Decimal] = []
    var homeEmployment: Decimal = 0
    var homeAdvance: Decimal = 0
    var credits: Decimal = 0
    var reductions: Decimal = 0
    var withholding: Decimal = 0

    /// Revenu net imposable au barème, sans les ventes d'actions.
    var netTaxableIncome: Decimal {
        max(0, salary1Gross - salary1Deduction + salary2Gross - salary2Deduction + otherIncome - deductions)
    }

    /// Base des prélèvements sociaux sur les autres revenus de capitaux.
    var socialBase: Decimal { max(0, flatIncome - alreadySocial) }

    static func compute(boxes: [DeclarationBox], rules: TaxRules) -> DeclarationSummary {
        var summary = DeclarationSummary()
        for box in boxes {
            let amount = max(0, box.amount)
            switch box.kind {
            case .salary1: summary.salary1Gross += amount
            case .salary2: summary.salary2Gross += amount
            case .otherIncome: summary.otherIncome += amount
            case .flatIncome: summary.flatIncome += amount
            case .alreadySocial: summary.alreadySocial += amount
            case .deduction: summary.deductions += amount
            case .donationHardship: summary.donationsHardship += amount
            case .donationOther: summary.donationsOther += amount
            case .childcare: summary.childcare.append(amount)
            case .homeEmployment: summary.homeEmployment += amount
            case .homeAdvance: summary.homeAdvance += amount
            case .credit: summary.credits += amount
            case .reduction: summary.reductions += amount
            case .withholding: summary.withholding += amount
            case .shareSale, .info: break
            }
        }
        summary.salary1Deduction = salaryDeduction(summary.salary1Gross, rules: rules)
        summary.salary2Deduction = salaryDeduction(summary.salary2Gross, rules: rules)
        return summary
    }

    /// Abattement forfaitaire de 10 %, entre le minimum et le maximum de l'année, sans dépasser le revenu.
    static func salaryDeduction(_ gross: Decimal, rules: TaxRules) -> Decimal {
        guard gross > 0 else { return 0 }
        let tenPercent = (gross * Decimal(string: "0.1")!).rounded(0)
        return min(gross, min(max(tenPercent, rules.salaryDeductionMin), rules.salaryDeductionMax))
    }
}

/// Valeurs relevées sur un avis d'imposition, pour comparer avec le calcul de l'app.
struct NoticeReference: Codable, Hashable, Sendable {
    var taxableIncome: Decimal?
    var progressiveTax: Decimal?
    var reductions: Decimal?
    var flatTax: Decimal?
    var netIncomeTax: Decimal?
    var socialCharges: Decimal?
    var totalDue: Decimal?
    var referenceIncome: Decimal?
    var parts: Decimal?

    /// Complète les montants manquants avec ceux d'une autre lecture.
    mutating func fill(from other: NoticeReference) {
        taxableIncome = taxableIncome ?? other.taxableIncome
        progressiveTax = progressiveTax ?? other.progressiveTax
        reductions = reductions ?? other.reductions
        flatTax = flatTax ?? other.flatTax
        netIncomeTax = netIncomeTax ?? other.netIncomeTax
        socialCharges = socialCharges ?? other.socialCharges
        totalDue = totalDue ?? other.totalDue
        referenceIncome = referenceIncome ?? other.referenceIncome
        parts = parts ?? other.parts
    }
}

extension Decimal {
    /// Arrondi à `scale` décimales (au plus proche).
    func rounded(_ scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
