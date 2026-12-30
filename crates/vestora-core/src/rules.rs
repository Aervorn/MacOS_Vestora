//! Paramètres fiscaux par année et situation du foyer.

use crate::declaration::DeclarationSummary;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

/// Une tranche de barème : `rate` s'applique jusqu'à `up_to` (vide pour la dernière tranche).
#[derive(Clone, Debug, PartialEq)]
pub struct TaxBracket {
    pub up_to: Option<Decimal>,
    pub rate: Decimal,
}

fn bracket(up_to: Option<Decimal>, rate: Decimal) -> TaxBracket {
    TaxBracket { up_to, rate }
}

/// Paramètres fiscaux d'une année de revenus (l'année de la vente).
#[derive(Clone, Debug, PartialEq)]
pub struct TaxRules {
    pub year: i32,
    /// Barème de l'impôt sur le revenu, par part.
    pub brackets: Vec<TaxBracket>,
    /// Plafond de l'avantage du quotient familial par demi-part au-delà des parts de base.
    pub quotient_cap_per_half_part: Decimal,
    /// Seuil annuel du gain d'acquisition bénéficiant de l'abattement.
    pub acquisition_gain_threshold: Decimal,
    /// Abattement sur la fraction sous le seuil.
    pub acquisition_gain_allowance: Decimal,
    /// Prélèvements sociaux sur les revenus du patrimoine (gain sous le seuil, plus-value).
    pub social_rate_patrimony: Decimal,
    /// Prélèvements sociaux sur les revenus d'activité (fraction au-delà du seuil).
    pub social_rate_activity: Decimal,
    /// Contribution salariale spécifique sur la fraction au-delà du seuil.
    pub salary_contribution_rate: Decimal,
    /// Part impôt sur le revenu du prélèvement forfaitaire unique.
    pub flat_tax_income_rate: Decimal,
    /// Contribution exceptionnelle sur les hauts revenus, sur le RFR.
    pub cehr_single: Vec<TaxBracket>,
    pub cehr_couple: Vec<TaxBracket>,
    /// Contribution différentielle : taux minimal d'imposition (vide si non applicable).
    pub cdhr_rate: Option<Decimal>,
    pub cdhr_threshold_single: Decimal,
    pub cdhr_threshold_couple: Decimal,
    /// Valeurs reprises de l'année précédente, en attendant la loi de finances.
    pub is_provisional: bool,
    pub salary_deduction_min: Decimal,
    pub salary_deduction_max: Decimal,
    pub childcare_rate: Decimal,
    pub childcare_cap_per_child: Decimal,
    pub home_employment_rate: Decimal,
    pub home_employment_cap: Decimal,
    pub home_employment_cap_per_child: Decimal,
    pub home_employment_cap_max: Decimal,
    pub donation_hardship_rate: Decimal,
    /// Plafond annuel des dons à 75 %.
    pub donation_hardship_cap: Decimal,
    /// Sous-plafond des dons faits jusqu'au 13 octobre 2025 (revenus 2025 seulement).
    pub donation_hardship_early_cap: Option<Decimal>,
    pub donation_other_rate: Decimal,
    pub donation_other_income_limit: Decimal,
}

impl TaxRules {
    /// Revenus 2024 (loi de finances pour 2025).
    fn base_2024(year: i32) -> Self {
        TaxRules {
            year,
            brackets: vec![
                bracket(Some(dec!(11497)), dec!(0)),
                bracket(Some(dec!(29315)), dec!(0.11)),
                bracket(Some(dec!(83823)), dec!(0.30)),
                bracket(Some(dec!(180294)), dec!(0.41)),
                bracket(None, dec!(0.45)),
            ],
            quotient_cap_per_half_part: dec!(1791),
            acquisition_gain_threshold: dec!(300000),
            acquisition_gain_allowance: dec!(0.5),
            social_rate_patrimony: dec!(0.172),
            social_rate_activity: dec!(0.097),
            salary_contribution_rate: dec!(0.10),
            flat_tax_income_rate: dec!(0.128),
            cehr_single: vec![
                bracket(Some(dec!(250000)), dec!(0)),
                bracket(Some(dec!(500000)), dec!(0.03)),
                bracket(None, dec!(0.04)),
            ],
            cehr_couple: vec![
                bracket(Some(dec!(500000)), dec!(0)),
                bracket(Some(dec!(1000000)), dec!(0.03)),
                bracket(None, dec!(0.04)),
            ],
            cdhr_rate: None,
            cdhr_threshold_single: dec!(250000),
            cdhr_threshold_couple: dec!(500000),
            is_provisional: year < 2024,
            salary_deduction_min: dec!(495),
            salary_deduction_max: dec!(14171),
            childcare_rate: dec!(0.5),
            childcare_cap_per_child: dec!(3500),
            home_employment_rate: dec!(0.5),
            home_employment_cap: dec!(12000),
            home_employment_cap_per_child: dec!(1500),
            home_employment_cap_max: dec!(15000),
            donation_hardship_rate: dec!(0.75),
            donation_hardship_cap: dec!(1000),
            donation_hardship_early_cap: None,
            donation_other_rate: dec!(0.66),
            donation_other_income_limit: dec!(0.20),
        }
    }

    /// Valeurs par défaut connues, ou reprises de la dernière année connue (marquées provisoires).
    pub fn defaults(year: i32) -> Self {
        if year <= 2024 {
            return Self::base_2024(year);
        }
        // Revenus 2025 (loi de finances pour 2026, LFSS 2026).
        let mut rules = Self::base_2024(2025);
        rules.brackets = vec![
            bracket(Some(dec!(11600)), dec!(0)),
            bracket(Some(dec!(29579)), dec!(0.11)),
            bracket(Some(dec!(84577)), dec!(0.30)),
            bracket(Some(dec!(181917)), dec!(0.41)),
            bracket(None, dec!(0.45)),
        ];
        rules.quotient_cap_per_half_part = dec!(1807);
        rules.social_rate_patrimony = dec!(0.186);
        rules.cdhr_rate = Some(dec!(0.20));
        rules.salary_deduction_min = dec!(509);
        rules.salary_deduction_max = dec!(14426);
        // Dons à 75 % : 2 000 € par an, dont 1 000 € au plus pour ceux faits jusqu'au 13 octobre 2025
        // (BOI-IR-RICI-250-30).
        rules.donation_hardship_cap = dec!(2000);
        rules.donation_hardship_early_cap = (year == 2025).then_some(dec!(1000));
        rules.is_provisional = year > 2025;
        rules.year = year;
        rules
    }
}

/// Situation du foyer pour une année de revenus, hors RSU.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Household {
    /// Revenu net imposable du foyer, hors ventes d'actions.
    pub net_taxable_income: Decimal,
    /// Nombre de parts de quotient familial.
    pub parts: Decimal,
    /// Couple soumis à imposition commune.
    pub is_couple: bool,
    /// Moins-values de cession reportables des années précédentes.
    pub carried_losses: Decimal,
    /// Réductions d'impôt, limitées à l'impôt dû.
    pub tax_reductions: Decimal,
    /// Crédits d'impôt, remboursés au-delà de l'impôt dû.
    pub tax_credits: Decimal,
    /// Prélèvement à la source payé sur l'année.
    pub withholding_paid: Decimal,
    /// Cases de la déclaration, si elles sont saisies.
    pub declaration: Option<DeclarationSummary>,
    /// Enfants à charge.
    pub children: u32,
    /// Avance de 60 % sur les réductions et crédits, reçue en janvier.
    pub advance_received: Decimal,
    /// Revenus fiscaux de référence des deux années précédentes (lissage de la CEHR).
    pub prior_reference_incomes: Vec<Decimal>,
}

impl Household {
    pub fn new(net_taxable_income: Decimal, parts: Decimal, is_couple: bool) -> Self {
        Household {
            net_taxable_income,
            parts,
            is_couple,
            ..Default::default()
        }
    }

    pub fn base_parts(&self) -> Decimal {
        if self.is_couple {
            dec!(2)
        } else {
            dec!(1)
        }
    }

    pub fn salary1_gross(&self) -> Decimal {
        self.declaration
            .as_ref()
            .map_or(dec!(0), |d| d.salary1_gross)
    }

    pub fn salary1_deduction(&self) -> Decimal {
        self.declaration
            .as_ref()
            .map_or(dec!(0), |d| d.salary1_deduction)
    }

    /// Revenus imposés à 12,8 % hors ventes d'actions.
    pub fn other_flat_income(&self) -> Decimal {
        self.declaration.as_ref().map_or(dec!(0), |d| d.flat_income)
    }

    /// Base des prélèvements sociaux sur ces revenus.
    pub fn other_social_base(&self) -> Decimal {
        self.declaration
            .as_ref()
            .map_or(dec!(0), |d| d.social_base())
    }
}
