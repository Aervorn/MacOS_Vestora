//! Les cases d'une déclaration : catalogue et ce qu'elles apportent au calcul.

use crate::amount::round;
use crate::rules::TaxRules;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};

/// Rôle d'une case de la déclaration dans le calcul de l'impôt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoxKind {
    Salary1,
    Salary2,
    OtherIncome,
    FlatIncome,
    AlreadySocial,
    Deduction,
    /// Dons à 75 % ; pour 2025, ceux faits jusqu'au 13 octobre.
    DonationHardship,
    /// Dons à 75 % faits à partir du 14 octobre 2025.
    DonationHardshipLate,
    DonationOther,
    Childcare,
    HomeEmployment,
    HomeAdvance,
    Credit,
    Reduction,
    Withholding,
    ShareSale,
    Info,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct DeclarationSummary {
    pub salary1_gross: Decimal,
    pub salary2_gross: Decimal,
    pub salary1_deduction: Decimal,
    pub salary2_deduction: Decimal,
    pub other_income: Decimal,
    pub deductions: Decimal,
    pub flat_income: Decimal,
    pub already_social: Decimal,
    pub donations_hardship: Decimal,
    pub donations_hardship_late: Decimal,
    pub donations_other: Decimal,
    pub childcare: Vec<Decimal>,
    pub home_employment: Decimal,
    pub home_advance: Decimal,
    pub credits: Decimal,
    pub reductions: Decimal,
    pub withholding: Decimal,
}

/// (rôle, nom enregistré, intitulé, famille d'affichage), dans l'ordre de la déclaration.
pub const KINDS: [(BoxKind, &str, &str, &str); 17] = [
    (
        BoxKind::Salary1,
        "salary1",
        "Salaires, déclarant 1",
        "Revenus au barème",
    ),
    (
        BoxKind::Salary2,
        "salary2",
        "Salaires, déclarant 2",
        "Revenus au barème",
    ),
    (
        BoxKind::OtherIncome,
        "otherIncome",
        "Autre revenu au barème",
        "Revenus au barème",
    ),
    (
        BoxKind::FlatIncome,
        "flatIncome",
        "Revenu à 12,8 %",
        "Revenus de capitaux",
    ),
    (
        BoxKind::AlreadySocial,
        "alreadySocial",
        "Déjà soumis aux prélèvements sociaux",
        "Revenus de capitaux",
    ),
    (
        BoxKind::Deduction,
        "deduction",
        "Charge déductible",
        "Charges déductibles",
    ),
    (
        BoxKind::DonationHardship,
        "donationHardship",
        "Dons, personnes en difficulté",
        "Réductions d'impôt",
    ),
    (
        BoxKind::DonationHardshipLate,
        "donationHardshipLate",
        "Dons, personnes en difficulté (à partir du 14 octobre 2025)",
        "Réductions d'impôt",
    ),
    (
        BoxKind::DonationOther,
        "donationOther",
        "Autres dons",
        "Réductions d'impôt",
    ),
    (
        BoxKind::Childcare,
        "childcare",
        "Frais de garde",
        "Crédits d'impôt",
    ),
    (
        BoxKind::HomeEmployment,
        "homeEmployment",
        "Emploi à domicile",
        "Crédits d'impôt",
    ),
    (
        BoxKind::HomeAdvance,
        "homeAdvance",
        "Avance immédiate perçue",
        "Crédits d'impôt",
    ),
    (
        BoxKind::Credit,
        "credit",
        "Crédit d'impôt",
        "Crédits d'impôt",
    ),
    (
        BoxKind::Reduction,
        "reduction",
        "Réduction d'impôt",
        "Réductions d'impôt",
    ),
    (
        BoxKind::Withholding,
        "withholding",
        "Prélèvement à la source",
        "Prélèvement à la source",
    ),
    (
        BoxKind::ShareSale,
        "shareSale",
        "Vente d'actions (calculée)",
        "Ventes d'actions",
    ),
    (BoxKind::Info, "info", "Information", "Pour information"),
];

/// Cases connues de la déclaration 2042 : (code, intitulé). Leur rôle est donné par `BoxKind::of_code`.
pub const CATALOG: &[(&str, &str)] = &[
    ("1AJ", "Salaires, déclarant 1"),
    ("1BJ", "Salaires, déclarant 2"),
    ("1AP", "Autres revenus imposables, déclarant 1"),
    ("1BP", "Autres revenus imposables, déclarant 2"),
    (
        "1GB",
        "Revenus d'activité non salariée imposables comme salaires, déclarant 1",
    ),
    (
        "1HB",
        "Revenus d'activité non salariée imposables comme salaires, déclarant 2",
    ),
    (
        "1TT",
        "Gains de levée d'options et assimilés (part au-delà de 300 000 €)",
    ),
    ("1UT", "Gains de levée d'options et assimilés, déclarant 2"),
    ("1TZ", "Gain d'acquisition d'actions gratuites"),
    ("1WZ", "Abattement de 50 % sur actions gratuites"),
    ("3VG", "Plus-value de cession"),
    ("3VH", "Moins-value de cession"),
    ("2DC", "Dividendes ouvrant droit à abattement"),
    ("2TS", "Autres revenus distribués"),
    ("2TR", "Produits de placement à revenu fixe"),
    ("2FU", "Revenus imposables de titres non cotés"),
    ("2TT", "Intérêts des prêts participatifs"),
    ("2BH", "Revenus déjà soumis aux prélèvements sociaux"),
    ("2CK", "Prélèvement forfaitaire déjà versé"),
    (
        "8VL",
        "Impôt payé à l'étranger sur revenus de capitaux et plus-values",
    ),
    ("6DE", "CSG déductible"),
    ("6GI", "Pensions alimentaires versées à des enfants majeurs"),
    ("6GU", "Autres pensions alimentaires versées"),
    (
        "6NS",
        "Versements sur un plan d'épargne retraite, déclarant 1",
    ),
    (
        "6NT",
        "Versements sur un plan d'épargne retraite, déclarant 2",
    ),
    (
        "6QS",
        "Cotisations retraite d'entreprise, déclarant 1 (plafond épargne retraite)",
    ),
    (
        "6QT",
        "Cotisations retraite d'entreprise, déclarant 2 (plafond épargne retraite)",
    ),
    ("7UD", "Dons aux personnes en difficulté"),
    (
        "7UQ",
        "Dons aux personnes en difficulté, à partir du 14 octobre 2025",
    ),
    ("7UF", "Autres dons"),
    ("7GA", "Frais de garde, 1er enfant de moins de 6 ans"),
    ("7GB", "Frais de garde, 2e enfant de moins de 6 ans"),
    ("7GC", "Frais de garde, 3e enfant de moins de 6 ans"),
    ("7DB", "Emploi d'un salarié à domicile"),
    (
        "7HB",
        "Avance immédiate du crédit d'impôt pour l'emploi à domicile",
    ),
    ("8HV", "Prélèvement à la source sur salaires, déclarant 1"),
    ("8IV", "Prélèvement à la source sur salaires, déclarant 2"),
    (
        "8HW",
        "Prélèvement à la source sur salaires, personne à charge 1",
    ),
];

/// Un chiffre puis deux lettres (« 7UD »).
pub fn is_valid_code(code: &str) -> bool {
    let c = code.as_bytes();
    c.len() == 3 && c[0].is_ascii_digit() && c[1..].iter().all(u8::is_ascii_uppercase)
}

/// Une case et son montant, tels qu'ils sont enregistrés.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeclarationBox {
    pub code: String,
    #[serde(
        deserialize_with = "crate::backup::json::number",
        serialize_with = "crate::backup::json::as_number"
    )]
    pub amount: Decimal,
    /// Rôle choisi pour une case inconnue du catalogue.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub custom_kind: Option<String>,
    #[serde(default)]
    pub note: String,
}

impl DeclarationBox {
    pub fn known(&self) -> bool {
        CATALOG.iter().any(|(code, _)| *code == self.code)
    }

    pub fn kind(&self) -> BoxKind {
        BoxKind::of_code(&self.code)
            .or_else(|| self.custom_kind.as_deref().and_then(BoxKind::from_name))
            .unwrap_or(BoxKind::Info)
    }

    pub fn label(&self) -> String {
        match CATALOG.iter().find(|(code, _)| *code == self.code) {
            Some((_, label)) => (*label).to_string(),
            None if self.note.is_empty() => format!("Case {}", self.code),
            None => self.note.clone(),
        }
    }
}

impl BoxKind {
    fn row(self) -> (BoxKind, &'static str, &'static str, &'static str) {
        *KINDS
            .iter()
            .find(|k| k.0 == self)
            .expect("tous les rôles sont listés")
    }
    pub fn label(self) -> &'static str {
        self.row().2
    }
    pub fn section(self) -> &'static str {
        self.row().3
    }

    /// Nom utilisé dans les sauvegardes (`customKind`).
    pub fn from_name(name: &str) -> Option<Self> {
        KINDS.iter().find(|k| k.1 == name).map(|k| k.0)
    }

    /// Rôle des cases connues de la déclaration 2042.
    pub fn of_code(code: &str) -> Option<Self> {
        Some(match code.to_uppercase().as_str() {
            "1AJ" | "1AP" | "1GB" => Self::Salary1,
            "1BJ" | "1BP" | "1HB" => Self::Salary2,
            "1TT" | "1UT" | "1TZ" | "1WZ" | "3VG" | "3VH" => Self::ShareSale,
            "2DC" | "2TS" | "2TR" | "2FU" | "2TT" => Self::FlatIncome,
            "2BH" => Self::AlreadySocial,
            "2CK" | "8VL" => Self::Credit,
            "6DE" | "6GI" | "6GU" | "6NS" | "6NT" => Self::Deduction,
            "6QS" | "6QT" => Self::Info,
            "7UD" => Self::DonationHardship,
            "7UQ" => Self::DonationHardshipLate,
            "7UF" => Self::DonationOther,
            "7GA" | "7GB" | "7GC" => Self::Childcare,
            "7DB" => Self::HomeEmployment,
            "7HB" => Self::HomeAdvance,
            "8HV" | "8IV" | "8HW" => Self::Withholding,
            _ => return None,
        })
    }
}

impl DeclarationSummary {
    /// Revenu net imposable au barème, sans les ventes d'actions.
    pub fn net_taxable_income(&self) -> Decimal {
        (self.salary1_gross - self.salary1_deduction + self.salary2_gross - self.salary2_deduction
            + self.other_income
            - self.deductions)
            .max(dec!(0))
    }

    /// Base des prélèvements sociaux sur les autres revenus de capitaux.
    pub fn social_base(&self) -> Decimal {
        (self.flat_income - self.already_social).max(dec!(0))
    }

    pub fn compute(boxes: &[(BoxKind, Decimal)], rules: &TaxRules) -> Self {
        let mut s = DeclarationSummary::default();
        for &(kind, raw) in boxes {
            let amount = raw.max(dec!(0));
            match kind {
                BoxKind::Salary1 => s.salary1_gross += amount,
                BoxKind::Salary2 => s.salary2_gross += amount,
                BoxKind::OtherIncome => s.other_income += amount,
                BoxKind::FlatIncome => s.flat_income += amount,
                BoxKind::AlreadySocial => s.already_social += amount,
                BoxKind::Deduction => s.deductions += amount,
                BoxKind::DonationHardship => s.donations_hardship += amount,
                BoxKind::DonationHardshipLate => s.donations_hardship_late += amount,
                BoxKind::DonationOther => s.donations_other += amount,
                BoxKind::Childcare => s.childcare.push(amount),
                BoxKind::HomeEmployment => s.home_employment += amount,
                BoxKind::HomeAdvance => s.home_advance += amount,
                BoxKind::Credit => s.credits += amount,
                BoxKind::Reduction => s.reductions += amount,
                BoxKind::Withholding => s.withholding += amount,
                BoxKind::ShareSale | BoxKind::Info => {}
            }
        }
        s.salary1_deduction = Self::salary_deduction(s.salary1_gross, rules);
        s.salary2_deduction = Self::salary_deduction(s.salary2_gross, rules);
        s
    }

    /// Abattement de 10 %, entre le minimum et le maximum de l'année, sans dépasser le revenu.
    pub fn salary_deduction(gross: Decimal, rules: &TaxRules) -> Decimal {
        if gross <= dec!(0) {
            return dec!(0);
        }
        let ten_percent = round(gross * dec!(0.1), 0);
        gross.min(
            ten_percent
                .max(rules.salary_deduction_min)
                .min(rules.salary_deduction_max),
        )
    }
}
