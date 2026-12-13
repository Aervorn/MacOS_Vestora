import Foundation

/// Une tranche de barème : `rate` s'applique jusqu'à `upTo` (vide pour la dernière tranche).
struct TaxBracket: Codable, Hashable, Sendable {
    var upTo: Decimal?
    var rate: Decimal
}

/// Paramètres fiscaux d'une année de revenus (l'année de la vente).
/// Valeurs modifiables dans l'app : la loi change chaque année.
struct TaxRules: Codable, Hashable, Sendable {
    var year: Int
    /// Barème de l'impôt sur le revenu, par part.
    var brackets: [TaxBracket]
    /// Plafond de l'avantage du quotient familial par demi-part au-delà des parts de base.
    var quotientCapPerHalfPart: Decimal

    /// Seuil annuel du gain d'acquisition bénéficiant de l'abattement.
    var acquisitionGainThreshold: Decimal = 300_000
    /// Abattement sur la fraction sous le seuil (régime post-2018 : 50 %).
    var acquisitionGainAllowance: Decimal = Decimal(string: "0.5")!
    /// Prélèvements sociaux sur les revenus du patrimoine (gain d'acquisition sous le seuil, plus-value).
    var socialRatePatrimony: Decimal
    /// Prélèvements sociaux sur les revenus d'activité (fraction du gain au-delà du seuil).
    var socialRateActivity: Decimal = Decimal(string: "0.097")!
    /// Contribution salariale spécifique sur la fraction au-delà du seuil.
    var salaryContributionRate: Decimal = Decimal(string: "0.10")!
    /// Part impôt sur le revenu du prélèvement forfaitaire unique.
    var flatTaxIncomeRate: Decimal = Decimal(string: "0.128")!

    /// Contribution exceptionnelle sur les hauts revenus, sur le RFR.
    var cehrSingle: [TaxBracket] = [
        TaxBracket(upTo: 250_000, rate: 0),
        TaxBracket(upTo: 500_000, rate: Decimal(string: "0.03")!),
        TaxBracket(upTo: nil, rate: Decimal(string: "0.04")!),
    ]
    var cehrCouple: [TaxBracket] = [
        TaxBracket(upTo: 500_000, rate: 0),
        TaxBracket(upTo: 1_000_000, rate: Decimal(string: "0.03")!),
        TaxBracket(upTo: nil, rate: Decimal(string: "0.04")!),
    ]

    /// Contribution différentielle sur les hauts revenus : taux minimal d'imposition (vide si non applicable).
    var cdhrRate: Decimal?
    var cdhrThresholdSingle: Decimal = 250_000
    var cdhrThresholdCouple: Decimal = 500_000

    /// Valeurs reprises de l'année précédente, en attendant la loi de finances.
    var isProvisional = false

    // Revenus du foyer (déclaration 2042)
    /// Abattement de 10 % sur salaires : minimum et maximum par déclarant.
    var salaryDeductionMin: Decimal = 495
    var salaryDeductionMax: Decimal = 14_171
    /// Frais de garde des enfants de moins de 6 ans : 50 % des frais, dans la limite de 3 500 € par enfant.
    var childcareRate: Decimal = Decimal(string: "0.5")!
    var childcareCapPerChild: Decimal = 3_500
    /// Emploi d'un salarié à domicile : 50 % des dépenses, plafond de 12 000 € + 1 500 € par enfant (15 000 € au plus).
    var homeEmploymentRate: Decimal = Decimal(string: "0.5")!
    var homeEmploymentCap: Decimal = 12_000
    var homeEmploymentCapPerChild: Decimal = 1_500
    var homeEmploymentCapMax: Decimal = 15_000
    /// Dons aux personnes en difficulté : 75 % dans la limite d'un plafond, l'excédent passe en « autres dons ».
    var donationHardshipRate: Decimal = Decimal(string: "0.75")!
    var donationHardshipCap: Decimal = 1_000
    /// Autres dons : 66 % dans la limite de 20 % du revenu imposable.
    var donationOtherRate: Decimal = Decimal(string: "0.66")!
    var donationOtherIncomeLimit: Decimal = Decimal(string: "0.20")!

    /// Valeurs par défaut connues, ou reprises de la dernière année connue (marquées provisoires).
    static func defaults(for year: Int) -> TaxRules {
        switch year {
        case ...2024:
            // Revenus 2024 (loi de finances pour 2025).
            return TaxRules(
                year: year,
                brackets: [
                    TaxBracket(upTo: 11_497, rate: 0),
                    TaxBracket(upTo: 29_315, rate: Decimal(string: "0.11")!),
                    TaxBracket(upTo: 83_823, rate: Decimal(string: "0.30")!),
                    TaxBracket(upTo: 180_294, rate: Decimal(string: "0.41")!),
                    TaxBracket(upTo: nil, rate: Decimal(string: "0.45")!),
                ],
                quotientCapPerHalfPart: 1_791,
                socialRatePatrimony: Decimal(string: "0.172")!,
                cdhrRate: nil,
                isProvisional: year < 2024
            )
        case 2025:
            // Revenus 2025 (loi de finances pour 2026, LFSS 2026 : CSG du patrimoine à 10,6 %).
            return TaxRules(
                year: year,
                brackets: [
                    TaxBracket(upTo: 11_600, rate: 0),
                    TaxBracket(upTo: 29_579, rate: Decimal(string: "0.11")!),
                    TaxBracket(upTo: 84_577, rate: Decimal(string: "0.30")!),
                    TaxBracket(upTo: 181_917, rate: Decimal(string: "0.41")!),
                    TaxBracket(upTo: nil, rate: Decimal(string: "0.45")!),
                ],
                quotientCapPerHalfPart: 1_807,
                socialRatePatrimony: Decimal(string: "0.186")!,
                cdhrRate: Decimal(string: "0.20")!,
                salaryDeductionMin: 509,
                salaryDeductionMax: 14_426
            )
        default:
            var rules = defaults(for: 2025)
            rules.year = year
            rules.isProvisional = true
            return rules
        }
    }
}

/// Situation du foyer pour une année de revenus, hors RSU.
struct Household: Codable, Hashable, Sendable {
    /// Revenu net imposable du foyer, hors ventes d'actions.
    var netTaxableIncome: Decimal
    /// Nombre de parts de quotient familial.
    var parts: Decimal
    /// Couple soumis à imposition commune (seuils CEHR / CDHR doublés, 2 parts de base).
    var isCouple: Bool
    /// Moins-values de cession reportables des années précédentes.
    var carriedLosses: Decimal = 0
    /// Réductions d'impôt (dons…), limitées à l'impôt dû.
    var taxReductions: Decimal = 0
    /// Crédits d'impôt (garde d'enfants…), remboursés au-delà de l'impôt dû.
    var taxCredits: Decimal = 0
    /// Prélèvement à la source payé sur l'année (salaires).
    var withholdingPaid: Decimal = 0

    /// Cases de la déclaration (écran Revenus du foyer), si elles sont saisies.
    var declaration: DeclarationSummary?
    /// Enfants à charge (plafond du crédit pour l'emploi à domicile).
    var children: Int = 0
    /// Avance de 60 % sur les réductions et crédits, reçue en janvier (rajoutée au solde).
    var advanceReceived: Decimal = 0
    /// Revenus fiscaux de référence des deux années précédentes (lissage de la CEHR).
    var priorReferenceIncomes: [Decimal] = []

    var baseParts: Decimal { isCouple ? 2 : 1 }

    /// Salaires bruts du déclarant 1 et leur abattement : la part du gain d'acquisition au-delà de
    /// 300 000 €, imposée comme un salaire, profite du même abattement de 10 % (dans son plafond).
    var salary1Gross: Decimal { declaration?.salary1Gross ?? 0 }
    var salary1Deduction: Decimal { declaration?.salary1Deduction ?? 0 }

    /// Revenus imposés à 12,8 % hors ventes d'actions (dividendes, intérêts).
    var otherFlatIncome: Decimal { declaration?.flatIncome ?? 0 }
    /// Base des prélèvements sociaux sur ces revenus.
    var otherSocialBase: Decimal { declaration?.socialBase ?? 0 }
}

extension Household {
    /// Foyer décrit par les cases de sa déclaration.
    init(declaration: DeclarationSummary, parts: Decimal, isCouple: Bool, children: Int,
         carriedLosses: Decimal = 0, advanceReceived: Decimal = 0, priorReferenceIncomes: [Decimal] = []) {
        self.init(netTaxableIncome: declaration.netTaxableIncome, parts: parts, isCouple: isCouple,
                  carriedLosses: carriedLosses)
        self.declaration = declaration
        self.children = children
        self.advanceReceived = advanceReceived
        self.priorReferenceIncomes = priorReferenceIncomes
    }
}

extension TaxRules {
    /// Lecture tolérante : une valeur absente (paramètres enregistrés par une version précédente)
    /// prend la valeur par défaut de l'année au lieu de faire échouer la lecture.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let year = try container.decode(Int.self, forKey: .year)
        var rules = TaxRules.defaults(for: year)

        func read<T: Decodable>(_ key: CodingKeys, into path: WritableKeyPath<TaxRules, T>) throws {
            if let value = try container.decodeIfPresent(T.self, forKey: key) {
                rules[keyPath: path] = value
            }
        }
        try read(.brackets, into: \.brackets)
        try read(.quotientCapPerHalfPart, into: \.quotientCapPerHalfPart)
        try read(.acquisitionGainThreshold, into: \.acquisitionGainThreshold)
        try read(.acquisitionGainAllowance, into: \.acquisitionGainAllowance)
        try read(.socialRatePatrimony, into: \.socialRatePatrimony)
        try read(.socialRateActivity, into: \.socialRateActivity)
        try read(.salaryContributionRate, into: \.salaryContributionRate)
        try read(.flatTaxIncomeRate, into: \.flatTaxIncomeRate)
        try read(.cehrSingle, into: \.cehrSingle)
        try read(.cehrCouple, into: \.cehrCouple)
        try read(.cdhrThresholdSingle, into: \.cdhrThresholdSingle)
        try read(.cdhrThresholdCouple, into: \.cdhrThresholdCouple)
        try read(.isProvisional, into: \.isProvisional)
        try read(.salaryDeductionMin, into: \.salaryDeductionMin)
        try read(.salaryDeductionMax, into: \.salaryDeductionMax)
        try read(.childcareRate, into: \.childcareRate)
        try read(.childcareCapPerChild, into: \.childcareCapPerChild)
        try read(.homeEmploymentRate, into: \.homeEmploymentRate)
        try read(.homeEmploymentCap, into: \.homeEmploymentCap)
        try read(.homeEmploymentCapPerChild, into: \.homeEmploymentCapPerChild)
        try read(.homeEmploymentCapMax, into: \.homeEmploymentCapMax)
        try read(.donationHardshipRate, into: \.donationHardshipRate)
        try read(.donationHardshipCap, into: \.donationHardshipCap)
        try read(.donationOtherRate, into: \.donationOtherRate)
        try read(.donationOtherIncomeLimit, into: \.donationOtherIncomeLimit)
        // Taux de CDHR : absent signifie « non applicable » dans des paramètres complets.
        if container.contains(.brackets) {
            rules.cdhrRate = try container.decodeIfPresent(Decimal.self, forKey: .cdhrRate)
        }
        self = rules
    }
}
