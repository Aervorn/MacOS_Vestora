//! Ce que les cases d'une déclaration apportent au calcul (catalogue et import PDF : à porter).

use crate::amount::round;
use crate::rules::TaxRules;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

/// Rôle d'une case de la déclaration dans le calcul de l'impôt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BoxKind {
    Salary1,
    Salary2,
    OtherIncome,
    FlatIncome,
    AlreadySocial,
    Deduction,
    DonationHardship,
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
    pub donations_other: Decimal,
    pub childcare: Vec<Decimal>,
    pub home_employment: Decimal,
    pub home_advance: Decimal,
    pub credits: Decimal,
    pub reductions: Decimal,
    pub withholding: Decimal,
}

impl BoxKind {
    /// Nom utilisé dans les sauvegardes (`customKind`).
    pub fn from_name(name: &str) -> Option<Self> {
        Some(match name {
            "salary1" => Self::Salary1,
            "salary2" => Self::Salary2,
            "otherIncome" => Self::OtherIncome,
            "flatIncome" => Self::FlatIncome,
            "alreadySocial" => Self::AlreadySocial,
            "deduction" => Self::Deduction,
            "donationHardship" => Self::DonationHardship,
            "donationOther" => Self::DonationOther,
            "childcare" => Self::Childcare,
            "homeEmployment" => Self::HomeEmployment,
            "homeAdvance" => Self::HomeAdvance,
            "credit" => Self::Credit,
            "reduction" => Self::Reduction,
            "withholding" => Self::Withholding,
            "shareSale" => Self::ShareSale,
            "info" => Self::Info,
            _ => return None,
        })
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
