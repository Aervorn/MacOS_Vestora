import Foundation

/// Une ligne de cession : des actions d'un même lot, vendues ensemble.
struct SoldShares: Hashable, Sendable {
    var quantity: Decimal
    /// Valeur au vesting d'une action, en € (cours du broker × taux du vesting).
    var vestValueEUR: Decimal
    /// Prix de vente d'une action, en € (cours de vente × taux de la vente).
    var salePriceEUR: Decimal
    /// Frais de cession imputables à cette ligne, en €.
    var feesEUR: Decimal = 0
}

/// Détail de l'imposition des cessions d'une année.
struct TaxResult: Hashable, Sendable {
    // Assiettes
    var grossProceeds: Decimal = 0
    var fees: Decimal = 0
    /// Gain d'acquisition avant imputation des moins-values (valeur au vesting des actions vendues).
    var acquisitionGainGross: Decimal = 0
    /// Moins-values de cession déduites du gain d'acquisition (lots vendus sous leur valeur au vesting).
    var lossesOnAcquisitionGain: Decimal = 0
    /// Gain d'acquisition imposable.
    var acquisitionGain: Decimal = 0
    /// Fraction sous le seuil annuel (abattement de 50 %).
    var acquisitionGainUnderThreshold: Decimal = 0
    var allowance: Decimal = 0
    /// Fraction au-delà du seuil (imposée comme un salaire).
    var acquisitionGainOverThreshold: Decimal = 0
    /// Plus-value de cession avant imputation des moins-values reportées.
    var capitalGainGross: Decimal = 0
    var carriedLossesUsed: Decimal = 0
    /// Plus-value de cession imposable.
    var capitalGain: Decimal = 0

    // Impôts dus du fait des ventes
    /// Supplément d'impôt sur le revenu au barème (gain d'acquisition).
    var progressiveTax: Decimal = 0
    /// Impôt sur la plus-value au taux forfaitaire (12,8 %).
    var flatTax: Decimal = 0
    var socialPatrimony: Decimal = 0
    var socialActivity: Decimal = 0
    var salaryContribution: Decimal = 0
    var cehr: Decimal = 0
    var cdhr: Decimal = 0

    /// Revenu fiscal de référence estimé avec les ventes.
    var estimatedRFR: Decimal = 0
    /// Taux marginal du barème atteint avec les ventes.
    var marginalRate: Decimal = 0
    /// Abattement de 10 % sur salaires gagné par la part du gain au-delà du seuil.
    var salaryDeductionOnGain: Decimal = 0

    // Impôts du foyer entier, avec les ventes (pour l'estimation de l'avis d'imposition)
    var householdProgressiveTax: Decimal = 0
    var householdCEHR: Decimal = 0
    var householdCDHR: Decimal = 0

    /// Gain d'acquisition ajouté au revenu imposé au barème (après abattements).
    var taxableAcquisitionGain: Decimal {
        acquisitionGainUnderThreshold - allowance + acquisitionGainOverThreshold - salaryDeductionOnGain
    }

    var incomeTax: Decimal { progressiveTax + flatTax }
    var socialCharges: Decimal { socialPatrimony + socialActivity + salaryContribution }
    var totalTax: Decimal { incomeTax + socialCharges + cehr + cdhr }
    var netProceeds: Decimal { grossProceeds - fees - totalTax }

    /// Montants à reporter sur la déclaration (déclaration n° 2042-C et annexes).
    var declarationGainAfterAllowance: Decimal { acquisitionGainUnderThreshold - allowance } // case 1TZ
    var declarationAllowance: Decimal { allowance } // case 1WZ
}

/// Estimation de l'avis d'imposition du foyer pour l'année, dans l'ordre de l'avis.
struct NoticeEstimate: Hashable, Sendable {
    /// Revenu imposable au barème, ventes comprises.
    var taxableIncome: Decimal = 0
    /// Impôt sur les revenus soumis au barème.
    var progressiveTax: Decimal = 0
    /// Réductions d'impôt retenues (limitées à l'impôt au barème).
    var reductionsUsed: Decimal = 0
    /// Réductions calculées supérieures à l'impôt : l'excédent est perdu.
    var reductionsCapped = false
    /// Impôt proportionnel : 12,8 % sur la plus-value et les autres revenus de capitaux.
    var flatTax: Decimal = 0
    /// Crédits d'impôt et imputations (garde, emploi à domicile, impôt étranger…).
    var credits: Decimal = 0
    var highIncomeContributions: Decimal = 0
    /// Prélèvements sociaux : ventes d'actions et autres revenus de capitaux.
    var socialCharges: Decimal = 0
    var withholdingPaid: Decimal = 0
    /// Avances déjà perçues (60 % en janvier, avance immédiate pour l'emploi à domicile), rajoutées au solde.
    var advances: Decimal = 0
    var referenceIncome: Decimal = 0

    /// Impôt sur le revenu net, contributions sur les hauts revenus comprises (négatif : restitution).
    var netIncomeTax: Decimal { progressiveTax - reductionsUsed + flatTax - credits + highIncomeContributions }
    var total: Decimal { netIncomeTax + socialCharges }
    /// Solde : positif à payer, négatif à rembourser.
    var balance: Decimal { total - withholdingPaid + advances }

    /// Compatibilité avec l'écran Fiscalité.
    var grossIncomeTax: Decimal { progressiveTax + flatTax }
}

/// Système du quotient (article 163-0 A du CGI) appliqué au gain d'acquisition.
struct QuotientEstimate: Hashable, Sendable {
    /// Revenu exceptionnel : gain d'acquisition imposé au barème.
    var exceptionalIncome: Decimal = 0
    /// Moyenne des revenus nets imposables des 3 années précédentes (vide si incomplète).
    var averagePriorIncome: Decimal?
    /// Impôt au barème dû au gain, sans et avec le quotient.
    var taxWithout: Decimal = 0
    var taxWith: Decimal = 0

    var exceedsAverage: Bool? { averagePriorIncome.map { exceptionalIncome > $0 } }
    var savings: Decimal { max(0, taxWithout - taxWith) }
}

/// Calcul de l'impôt dû sur les cessions d'actions gratuites d'une année, pour un foyer.
///
/// Méthode : l'impôt sur le revenu est calculé par différence, avec et sans les ventes,
/// pour tenir compte du barème progressif et du plafonnement du quotient familial.
enum TaxEngine {
    static func compute(sales: [SoldShares], household: Household, rules: TaxRules) -> TaxResult {
        var result = TaxResult()

        // 1. Gain d'acquisition et plus-value, ligne par ligne.
        var capitalGainGross: Decimal = 0
        for line in sales {
            let proceeds = line.quantity * line.salePriceEUR
            let vestValue = line.quantity * line.vestValueEUR
            let capital = proceeds - line.feesEUR - vestValue
            result.grossProceeds += proceeds
            result.fees += line.feesEUR
            result.acquisitionGainGross += vestValue
            if capital < 0 {
                // Moins-value : déduite du gain d'acquisition des mêmes actions, dans la limite de ce gain.
                let loss = min(-capital, vestValue)
                result.lossesOnAcquisitionGain += loss
            } else {
                capitalGainGross += capital
            }
        }
        result.acquisitionGain = result.acquisitionGainGross - result.lossesOnAcquisitionGain

        // 2. Seuil annuel de 300 000 € (apprécié après imputation des moins-values).
        result.acquisitionGainUnderThreshold = min(result.acquisitionGain, rules.acquisitionGainThreshold)
        result.acquisitionGainOverThreshold = result.acquisitionGain - result.acquisitionGainUnderThreshold
        result.allowance = result.acquisitionGainUnderThreshold * rules.acquisitionGainAllowance

        // 3. Plus-value, après moins-values reportées.
        result.capitalGainGross = capitalGainGross
        result.carriedLossesUsed = min(max(household.carriedLosses, 0), capitalGainGross)
        result.capitalGain = capitalGainGross - result.carriedLossesUsed

        // 4. Impôt sur le revenu : barème (par différence) + taux forfaitaire sur la plus-value.
        // La part au-delà du seuil s'ajoute aux salaires du déclarant 1 et profite de leur abattement de 10 %.
        let base = household.netTaxableIncome
        result.salaryDeductionOnGain = household.declaration == nil || result.acquisitionGainOverThreshold <= 0 ? 0
            : DeclarationSummary.salaryDeduction(household.salary1Gross + result.acquisitionGainOverThreshold, rules: rules)
                - household.salary1Deduction
        let taxableGain = result.acquisitionGainUnderThreshold - result.allowance
            + result.acquisitionGainOverThreshold - result.salaryDeductionOnGain
        let taxWithout = progressiveTax(income: base, household: household, rules: rules)
        let taxWith = progressiveTax(income: base + taxableGain, household: household, rules: rules)
        result.progressiveTax = taxWith - taxWithout
        result.flatTax = result.capitalGain * rules.flatTaxIncomeRate
        result.marginalRate = marginalRate(income: base + taxableGain, parts: household.parts, rules: rules)

        // 5. Prélèvements sociaux et contribution salariale.
        result.socialPatrimony = (result.acquisitionGainUnderThreshold + result.capitalGain) * rules.socialRatePatrimony
        result.socialActivity = result.acquisitionGainOverThreshold * rules.socialRateActivity
        result.salaryContribution = result.acquisitionGainOverThreshold * rules.salaryContributionRate

        // 6. Contributions sur les hauts revenus, sur le RFR : revenu imposable, abattement de 50 % réintégré,
        //    et revenus imposés à 12,8 %.
        let otherFlat = household.otherFlatIncome
        let rfrWithout = base + otherFlat
        let rfrWith = base + taxableGain + result.allowance + result.capitalGain + otherFlat
        result.estimatedRFR = rfrWith
        let cehrWithout = cehr(rfr: rfrWithout, household: household, rules: rules)
        let cehrWith = cehr(rfr: rfrWith, household: household, rules: rules)
        result.cehr = cehrWith - cehrWithout
        let otherFlatTax = otherFlat * rules.flatTaxIncomeRate
        let cdhrWithout = cdhr(rfr: rfrWithout, incomeTax: taxWithout + otherFlatTax, cehr: cehrWithout,
                               household: household, rules: rules)
        let cdhrWith = cdhr(
            rfr: rfrWith, incomeTax: taxWith + result.flatTax + otherFlatTax, cehr: cehrWith,
            household: household, rules: rules
        )
        result.cdhr = max(0, cdhrWith - cdhrWithout)
        result.householdProgressiveTax = taxWith
        result.householdCEHR = cehrWith
        result.householdCDHR = cdhrWith

        return result
    }

    // MARK: - Avis d'imposition

    /// Estimation de l'avis d'imposition du foyer, ventes comprises.
    static func notice(for result: TaxResult, household: Household, rules: TaxRules) -> NoticeEstimate {
        var notice = NoticeEstimate()
        let declaration = household.declaration ?? DeclarationSummary()
        notice.taxableIncome = household.netTaxableIncome + result.taxableAcquisitionGain
        notice.progressiveTax = result.householdProgressiveTax
        notice.referenceIncome = result.estimatedRFR

        // Réductions : dons (75 % puis 66 %), autres réductions saisies.
        let hardshipBase = min(declaration.donationsHardship, rules.donationHardshipCap)
        let otherDonations = min(
            declaration.donationsOther + declaration.donationsHardship - hardshipBase,
            notice.taxableIncome * rules.donationOtherIncomeLimit
        )
        let reductions = (hardshipBase * rules.donationHardshipRate).rounded(0)
            + (otherDonations * rules.donationOtherRate).rounded(0)
            + declaration.reductions + max(household.taxReductions, 0)
        notice.reductionsUsed = min(reductions, notice.progressiveTax)
        notice.reductionsCapped = reductions > notice.reductionsUsed

        notice.flatTax = ((result.capitalGain + household.otherFlatIncome) * rules.flatTaxIncomeRate).rounded(0)

        // Crédits : frais de garde par enfant, emploi à domicile, crédits directs, crédits saisis.
        let childcare = declaration.childcare.reduce(Decimal(0)) { $0 + min($1, rules.childcareCapPerChild) }
        let homeCap = min(rules.homeEmploymentCap + Decimal(household.children) * rules.homeEmploymentCapPerChild,
                          rules.homeEmploymentCapMax)
        notice.credits = (childcare * rules.childcareRate).rounded(0)
            + (min(declaration.homeEmployment, homeCap) * rules.homeEmploymentRate).rounded(0)
            + declaration.credits + max(household.taxCredits, 0)

        notice.highIncomeContributions = result.householdCEHR + result.householdCDHR
        notice.socialCharges = result.socialCharges + household.otherSocialBase * rules.socialRatePatrimony
        notice.withholdingPaid = declaration.withholding + max(household.withholdingPaid, 0)
        notice.advances = household.advanceReceived + declaration.homeAdvance
        return notice
    }

    // MARK: - Système du quotient

    /// Impôt sur le gain d'acquisition avec le quotient : un quart du revenu exceptionnel est ajouté
    /// au revenu imposable, et le supplément d'impôt obtenu est multiplié par 4.
    static func quotient(for result: TaxResult, household: Household, rules: TaxRules, priorIncomes: [Decimal?]) -> QuotientEstimate {
        var estimate = QuotientEstimate()
        estimate.exceptionalIncome = result.taxableAcquisitionGain
        let known = priorIncomes.compactMap { $0 }
        if known.count == 3 {
            estimate.averagePriorIncome = known.reduce(0, +) / 3
        }
        estimate.taxWithout = result.progressiveTax
        let base = household.netTaxableIncome
        let taxBase = progressiveTax(income: base, household: household, rules: rules)
        let taxQuarter = progressiveTax(income: base + estimate.exceptionalIncome / 4, household: household, rules: rules)
        estimate.taxWith = 4 * (taxQuarter - taxBase)
        return estimate
    }

    // MARK: - Barème

    /// Impôt d'une part selon le barème.
    static func bracketTax(_ income: Decimal, brackets: [TaxBracket]) -> Decimal {
        var tax: Decimal = 0
        var lower: Decimal = 0
        for bracket in brackets {
            let upper = bracket.upTo ?? income
            if income > lower {
                tax += (min(income, upper) - lower) * bracket.rate
            }
            guard let next = bracket.upTo else { break }
            lower = next
        }
        return tax
    }

    /// Impôt du foyer au barème, avec plafonnement de l'avantage du quotient familial.
    static func progressiveTax(income: Decimal, household: Household, rules: TaxRules) -> Decimal {
        guard income > 0, household.parts > 0 else { return 0 }
        let withAllParts = household.parts * bracketTax(income / household.parts, brackets: rules.brackets)
        let extraHalfParts = max(0, (household.parts - household.baseParts) * 2)
        guard extraHalfParts > 0 else { return withAllParts }
        let withBaseParts = household.baseParts * bracketTax(income / household.baseParts, brackets: rules.brackets)
        let capped = withBaseParts - extraHalfParts * rules.quotientCapPerHalfPart
        return max(withAllParts, capped)
    }

    /// Taux de la tranche atteinte par le revenu d'une part.
    static func marginalRate(income: Decimal, parts: Decimal, rules: TaxRules) -> Decimal {
        guard parts > 0 else { return 0 }
        let perPart = income / parts
        for bracket in rules.brackets {
            guard let upper = bracket.upTo else { return bracket.rate }
            if perPart <= upper { return bracket.rate }
        }
        return rules.brackets.last?.rate ?? 0
    }

    // MARK: - Hauts revenus

    /// CEHR, avec le lissage des revenus exceptionnels quand il s'applique : si le RFR dépasse 1,5 fois
    /// la moyenne des deux années précédentes, restées sous le seuil, la contribution vaut le double
    /// de celle calculée sur « moyenne + moitié de l'excédent ».
    static func cehr(rfr: Decimal, household: Household, rules: TaxRules) -> Decimal {
        let brackets = household.isCouple ? rules.cehrCouple : rules.cehrSingle
        let normal = bracketTax(rfr, brackets: brackets)
        let prior = household.priorReferenceIncomes
        let threshold = brackets.first?.upTo ?? 0
        guard prior.count == 2, prior.allSatisfy({ $0 <= threshold }) else { return normal }
        let average = (prior[0] + prior[1]) / 2
        guard rfr > Decimal(string: "1.5")! * average else { return normal }
        let smoothed = 2 * bracketTax(average + (rfr - average) / 2, brackets: brackets)
        return min(normal, smoothed)
    }

    /// Contribution différentielle : complète l'impôt pour atteindre 20 % du RFR.
    /// Estimation : RFR non retraité, décote d'entrée appliquée sous forme de plafond de 82,5 % de l'excédent.
    static func cdhr(rfr: Decimal, incomeTax: Decimal, cehr: Decimal, household: Household, rules: TaxRules) -> Decimal {
        guard let rate = rules.cdhrRate else { return 0 }
        let threshold = household.isCouple ? rules.cdhrThresholdCouple : rules.cdhrThresholdSingle
        guard rfr > threshold else { return 0 }
        let raw = max(0, rate * rfr - incomeTax - cehr)
        let smoothingLimit = Decimal(string: "0.825")! * (rfr - threshold)
        return min(raw, smoothingLimit)
    }
}
