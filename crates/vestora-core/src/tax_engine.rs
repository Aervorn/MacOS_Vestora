//! Impôt dû sur les cessions d'actions gratuites d'une année, pour un foyer.
//! L'impôt sur le revenu est calculé par différence, avec et sans les ventes.

use crate::amount::round;
use crate::declaration::DeclarationSummary;
use crate::rules::{Household, TaxBracket, TaxRules};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

/// Une ligne de cession : des actions d'un même lot, vendues ensemble.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct SoldShares {
    pub quantity: Decimal,
    /// Valeur au vesting d'une action, en €.
    pub vest_value_eur: Decimal,
    /// Prix de vente d'une action, en €.
    pub sale_price_eur: Decimal,
    /// Frais de cession imputables à cette ligne, en €.
    pub fees_eur: Decimal,
}

/// Détail de l'imposition des cessions d'une année.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct TaxResult {
    pub gross_proceeds: Decimal,
    pub fees: Decimal,
    pub acquisition_gain_gross: Decimal,
    pub losses_on_acquisition_gain: Decimal,
    pub acquisition_gain: Decimal,
    pub acquisition_gain_under_threshold: Decimal,
    pub allowance: Decimal,
    pub acquisition_gain_over_threshold: Decimal,
    pub capital_gain_gross: Decimal,
    pub carried_losses_used: Decimal,
    pub capital_gain: Decimal,
    pub progressive_tax: Decimal,
    pub flat_tax: Decimal,
    pub social_patrimony: Decimal,
    pub social_activity: Decimal,
    pub salary_contribution: Decimal,
    pub cehr: Decimal,
    pub cdhr: Decimal,
    pub estimated_rfr: Decimal,
    pub marginal_rate: Decimal,
    pub salary_deduction_on_gain: Decimal,
    pub household_progressive_tax: Decimal,
    pub household_cehr: Decimal,
    pub household_cdhr: Decimal,
}

impl TaxResult {
    /// Gain d'acquisition ajouté au revenu imposé au barème (après abattements).
    pub fn taxable_acquisition_gain(&self) -> Decimal {
        self.acquisition_gain_under_threshold - self.allowance
            + self.acquisition_gain_over_threshold
            - self.salary_deduction_on_gain
    }
    pub fn income_tax(&self) -> Decimal {
        self.progressive_tax + self.flat_tax
    }
    pub fn social_charges(&self) -> Decimal {
        self.social_patrimony + self.social_activity + self.salary_contribution
    }
    pub fn total_tax(&self) -> Decimal {
        self.income_tax() + self.social_charges() + self.cehr + self.cdhr
    }
    pub fn net_proceeds(&self) -> Decimal {
        self.gross_proceeds - self.fees - self.total_tax()
    }
    /// Case 1TZ.
    pub fn declaration_gain_after_allowance(&self) -> Decimal {
        self.acquisition_gain_under_threshold - self.allowance
    }
    /// Case 1WZ.
    pub fn declaration_allowance(&self) -> Decimal {
        self.allowance
    }
}

/// Estimation de l'avis d'imposition du foyer, dans l'ordre de l'avis.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct NoticeEstimate {
    pub taxable_income: Decimal,
    pub progressive_tax: Decimal,
    pub reductions_used: Decimal,
    pub reductions_capped: bool,
    pub flat_tax: Decimal,
    pub credits: Decimal,
    pub high_income_contributions: Decimal,
    pub social_charges: Decimal,
    pub withholding_paid: Decimal,
    pub advances: Decimal,
    pub reference_income: Decimal,
}

impl NoticeEstimate {
    pub fn net_income_tax(&self) -> Decimal {
        self.progressive_tax - self.reductions_used + self.flat_tax - self.credits
            + self.high_income_contributions
    }
    pub fn total(&self) -> Decimal {
        self.net_income_tax() + self.social_charges
    }
    /// Solde : positif à payer, négatif à rembourser.
    pub fn balance(&self) -> Decimal {
        self.total() - self.withholding_paid + self.advances
    }
    pub fn gross_income_tax(&self) -> Decimal {
        self.progressive_tax + self.flat_tax
    }
}

/// Système du quotient (article 163-0 A du CGI) appliqué au gain d'acquisition.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct QuotientEstimate {
    pub exceptional_income: Decimal,
    pub average_prior_income: Option<Decimal>,
    pub tax_without: Decimal,
    pub tax_with: Decimal,
}

impl QuotientEstimate {
    pub fn exceeds_average(&self) -> Option<bool> {
        self.average_prior_income
            .map(|a| self.exceptional_income > a)
    }
    pub fn savings(&self) -> Decimal {
        (self.tax_without - self.tax_with).max(dec!(0))
    }
}

pub fn compute(sales: &[SoldShares], household: &Household, rules: &TaxRules) -> TaxResult {
    let mut r = TaxResult::default();

    // 1. Gain d'acquisition et plus-value, ligne par ligne.
    let mut capital_gain_gross = dec!(0);
    for line in sales {
        let proceeds = line.quantity * line.sale_price_eur;
        let vest_value = line.quantity * line.vest_value_eur;
        let capital = proceeds - line.fees_eur - vest_value;
        r.gross_proceeds += proceeds;
        r.fees += line.fees_eur;
        r.acquisition_gain_gross += vest_value;
        if capital < dec!(0) {
            // Moins-value : déduite du gain d'acquisition des mêmes actions, dans la limite de ce gain.
            r.losses_on_acquisition_gain += (-capital).min(vest_value);
        } else {
            capital_gain_gross += capital;
        }
    }
    r.acquisition_gain = r.acquisition_gain_gross - r.losses_on_acquisition_gain;

    // 2. Seuil annuel (apprécié après imputation des moins-values).
    r.acquisition_gain_under_threshold = r.acquisition_gain.min(rules.acquisition_gain_threshold);
    r.acquisition_gain_over_threshold = r.acquisition_gain - r.acquisition_gain_under_threshold;
    r.allowance = r.acquisition_gain_under_threshold * rules.acquisition_gain_allowance;

    // 3. Plus-value, après moins-values reportées.
    r.capital_gain_gross = capital_gain_gross;
    r.carried_losses_used = household
        .carried_losses
        .max(dec!(0))
        .min(capital_gain_gross);
    r.capital_gain = capital_gain_gross - r.carried_losses_used;

    // 4. Impôt sur le revenu : barème par différence + taux forfaitaire sur la plus-value.
    let base = household.net_taxable_income;
    r.salary_deduction_on_gain =
        if household.declaration.is_none() || r.acquisition_gain_over_threshold <= dec!(0) {
            dec!(0)
        } else {
            DeclarationSummary::salary_deduction(
                household.salary1_gross() + r.acquisition_gain_over_threshold,
                rules,
            ) - household.salary1_deduction()
        };
    let taxable_gain = r.taxable_acquisition_gain();
    let tax_without = progressive_tax(base, household, rules);
    let tax_with = progressive_tax(base + taxable_gain, household, rules);
    r.progressive_tax = tax_with - tax_without;
    r.flat_tax = r.capital_gain * rules.flat_tax_income_rate;
    r.marginal_rate = marginal_rate(base + taxable_gain, household.parts, rules);

    // 5. Prélèvements sociaux et contribution salariale.
    r.social_patrimony =
        (r.acquisition_gain_under_threshold + r.capital_gain) * rules.social_rate_patrimony;
    r.social_activity = r.acquisition_gain_over_threshold * rules.social_rate_activity;
    r.salary_contribution = r.acquisition_gain_over_threshold * rules.salary_contribution_rate;

    // 6. Contributions sur les hauts revenus, sur le RFR.
    let other_flat = household.other_flat_income();
    let rfr_without = base + other_flat;
    let rfr_with = base + taxable_gain + r.allowance + r.capital_gain + other_flat;
    r.estimated_rfr = rfr_with;
    let cehr_without = cehr(rfr_without, household, rules);
    let cehr_with = cehr(rfr_with, household, rules);
    r.cehr = cehr_with - cehr_without;
    let other_flat_tax = other_flat * rules.flat_tax_income_rate;
    let cdhr_without = cdhr(
        rfr_without,
        tax_without + other_flat_tax,
        cehr_without,
        household,
        rules,
    );
    let cdhr_with = cdhr(
        rfr_with,
        tax_with + r.flat_tax + other_flat_tax,
        cehr_with,
        household,
        rules,
    );
    r.cdhr = (cdhr_with - cdhr_without).max(dec!(0));
    r.household_progressive_tax = tax_with;
    r.household_cehr = cehr_with;
    r.household_cdhr = cdhr_with;
    r
}

/// Estimation de l'avis d'imposition du foyer, ventes comprises.
pub fn notice(result: &TaxResult, household: &Household, rules: &TaxRules) -> NoticeEstimate {
    let mut n = NoticeEstimate::default();
    let declaration = household.declaration.clone().unwrap_or_default();
    n.taxable_income = household.net_taxable_income + result.taxable_acquisition_gain();
    n.progressive_tax = result.household_progressive_tax;
    n.reference_income = result.estimated_rfr;

    // Réductions : dons (75 % puis 66 %), autres réductions saisies.
    let early = declaration.donations_hardship;
    let late = declaration.donations_hardship_late;
    let hardship_base = (rules
        .donation_hardship_early_cap
        .map_or(early, |cap| early.min(cap))
        + late)
        .min(rules.donation_hardship_cap);
    let other_donations = (declaration.donations_other + early + late - hardship_base)
        .min(n.taxable_income * rules.donation_other_income_limit);
    let reductions = round(hardship_base * rules.donation_hardship_rate, 0)
        + round(other_donations * rules.donation_other_rate, 0)
        + declaration.reductions
        + household.tax_reductions.max(dec!(0));
    n.reductions_used = reductions.min(n.progressive_tax);
    n.reductions_capped = reductions > n.reductions_used;

    n.flat_tax = round(
        (result.capital_gain + household.other_flat_income()) * rules.flat_tax_income_rate,
        0,
    );

    // Crédits : frais de garde, emploi à domicile, crédits directs et saisis.
    let childcare: Decimal = declaration
        .childcare
        .iter()
        .map(|c| (*c).min(rules.childcare_cap_per_child))
        .sum();
    let home_cap = (rules.home_employment_cap
        + Decimal::from(household.children) * rules.home_employment_cap_per_child)
        .min(rules.home_employment_cap_max);
    n.credits = round(childcare * rules.childcare_rate, 0)
        + round(
            declaration.home_employment.min(home_cap) * rules.home_employment_rate,
            0,
        )
        + declaration.credits
        + household.tax_credits.max(dec!(0));

    n.high_income_contributions = result.household_cehr + result.household_cdhr;
    n.social_charges =
        result.social_charges() + household.other_social_base() * rules.social_rate_patrimony;
    n.withholding_paid = declaration.withholding + household.withholding_paid.max(dec!(0));
    n.advances = household.advance_received + declaration.home_advance;
    n
}

/// Un quart du revenu exceptionnel est ajouté au revenu imposable, et le supplément est multiplié par 4.
pub fn quotient(
    result: &TaxResult,
    household: &Household,
    rules: &TaxRules,
    prior_incomes: &[Option<Decimal>],
) -> QuotientEstimate {
    let known: Vec<Decimal> = prior_incomes.iter().filter_map(|i| *i).collect();
    let exceptional = result.taxable_acquisition_gain();
    let base = household.net_taxable_income;
    let tax_base = progressive_tax(base, household, rules);
    let tax_quarter = progressive_tax(base + exceptional / dec!(4), household, rules);
    QuotientEstimate {
        exceptional_income: exceptional,
        average_prior_income: (known.len() == 3)
            .then(|| known.iter().copied().sum::<Decimal>() / dec!(3)),
        tax_without: result.progressive_tax,
        tax_with: dec!(4) * (tax_quarter - tax_base),
    }
}

/// Impôt d'une part selon le barème.
pub fn bracket_tax(income: Decimal, brackets: &[TaxBracket]) -> Decimal {
    let mut tax = dec!(0);
    let mut lower = dec!(0);
    for b in brackets {
        let upper = b.up_to.unwrap_or(income);
        if income > lower {
            tax += (income.min(upper) - lower) * b.rate;
        }
        match b.up_to {
            Some(next) => lower = next,
            None => break,
        }
    }
    tax
}

/// Impôt du foyer au barème, avec plafonnement de l'avantage du quotient familial.
pub fn progressive_tax(income: Decimal, household: &Household, rules: &TaxRules) -> Decimal {
    if income <= dec!(0) || household.parts <= dec!(0) {
        return dec!(0);
    }
    let with_all = household.parts * bracket_tax(income / household.parts, &rules.brackets);
    let extra_half_parts = ((household.parts - household.base_parts()) * dec!(2)).max(dec!(0));
    if extra_half_parts <= dec!(0) {
        return with_all;
    }
    let with_base =
        household.base_parts() * bracket_tax(income / household.base_parts(), &rules.brackets);
    with_all.max(with_base - extra_half_parts * rules.quotient_cap_per_half_part)
}

/// Taux de la tranche atteinte par le revenu d'une part.
pub fn marginal_rate(income: Decimal, parts: Decimal, rules: &TaxRules) -> Decimal {
    if parts <= dec!(0) {
        return dec!(0);
    }
    let per_part = income / parts;
    for b in &rules.brackets {
        match b.up_to {
            None => return b.rate,
            Some(upper) if per_part <= upper => return b.rate,
            _ => {}
        }
    }
    rules.brackets.last().map_or(dec!(0), |b| b.rate)
}

/// CEHR, avec le lissage des revenus exceptionnels quand il s'applique.
pub fn cehr(rfr: Decimal, household: &Household, rules: &TaxRules) -> Decimal {
    let brackets = if household.is_couple {
        &rules.cehr_couple
    } else {
        &rules.cehr_single
    };
    let normal = bracket_tax(rfr, brackets);
    let prior = &household.prior_reference_incomes;
    let threshold = brackets.first().and_then(|b| b.up_to).unwrap_or_default();
    if prior.len() != 2 || !prior.iter().all(|p| *p <= threshold) {
        return normal;
    }
    let average = (prior[0] + prior[1]) / dec!(2);
    if rfr <= dec!(1.5) * average {
        return normal;
    }
    normal.min(dec!(2) * bracket_tax(average + (rfr - average) / dec!(2), brackets))
}

/// Contribution différentielle : complète l'impôt pour atteindre 20 % du RFR.
/// Estimation : RFR non retraité, décote d'entrée appliquée sous forme de plafond de 82,5 % de l'excédent.
pub fn cdhr(
    rfr: Decimal,
    income_tax: Decimal,
    cehr: Decimal,
    household: &Household,
    rules: &TaxRules,
) -> Decimal {
    let Some(rate) = rules.cdhr_rate else {
        return dec!(0);
    };
    let threshold = if household.is_couple {
        rules.cdhr_threshold_couple
    } else {
        rules.cdhr_threshold_single
    };
    if rfr <= threshold {
        return dec!(0);
    }
    let raw = (rate * rfr - income_tax - cehr).max(dec!(0));
    raw.min(dec!(0.825) * (rfr - threshold))
}
