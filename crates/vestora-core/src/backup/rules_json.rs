//! Lecture tolérante des paramètres fiscaux enregistrés : une valeur absente prend celle de l'année.

use crate::rules::{TaxBracket, TaxRules};
use rust_decimal::Decimal;
use serde::Deserialize;

#[derive(Deserialize)]
struct Number(#[serde(deserialize_with = "super::json::number")] Decimal);

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Bracket {
    up_to: Option<Number>,
    rate: Number,
}

fn brackets(list: Vec<Bracket>) -> Vec<TaxBracket> {
    list.into_iter()
        .map(|b| TaxBracket {
            up_to: b.up_to.map(|n| n.0),
            rate: b.rate.0,
        })
        .collect()
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Stored {
    year: i32,
    brackets: Option<Vec<Bracket>>,
    quotient_cap_per_half_part: Option<Number>,
    acquisition_gain_threshold: Option<Number>,
    acquisition_gain_allowance: Option<Number>,
    social_rate_patrimony: Option<Number>,
    social_rate_activity: Option<Number>,
    salary_contribution_rate: Option<Number>,
    flat_tax_income_rate: Option<Number>,
    cehr_single: Option<Vec<Bracket>>,
    cehr_couple: Option<Vec<Bracket>>,
    cdhr_rate: Option<Number>,
    cdhr_threshold_single: Option<Number>,
    cdhr_threshold_couple: Option<Number>,
    is_provisional: Option<bool>,
    salary_deduction_min: Option<Number>,
    salary_deduction_max: Option<Number>,
    childcare_rate: Option<Number>,
    childcare_cap_per_child: Option<Number>,
    home_employment_rate: Option<Number>,
    home_employment_cap: Option<Number>,
    home_employment_cap_per_child: Option<Number>,
    home_employment_cap_max: Option<Number>,
    donation_hardship_rate: Option<Number>,
    donation_hardship_cap: Option<Number>,
    donation_other_rate: Option<Number>,
    donation_other_income_limit: Option<Number>,
}

/// Paramètres enregistrés pour `year` ; valeurs par défaut s'ils sont illisibles.
pub fn read(data: &[u8], year: i32) -> TaxRules {
    let Ok(stored) = serde_json::from_slice::<Stored>(data) else {
        return TaxRules::defaults(year);
    };
    let mut rules = TaxRules::defaults(stored.year);
    let has_brackets = stored.brackets.is_some();
    if let Some(list) = stored.brackets {
        rules.brackets = brackets(list);
    }
    if let Some(list) = stored.cehr_single {
        rules.cehr_single = brackets(list);
    }
    if let Some(list) = stored.cehr_couple {
        rules.cehr_couple = brackets(list);
    }
    if let Some(flag) = stored.is_provisional {
        rules.is_provisional = flag;
    }
    macro_rules! read {
        ($($field:ident),*) => {
            $(if let Some(value) = stored.$field { rules.$field = value.0; })*
        };
    }
    read!(
        quotient_cap_per_half_part,
        acquisition_gain_threshold,
        acquisition_gain_allowance,
        social_rate_patrimony,
        social_rate_activity,
        salary_contribution_rate,
        flat_tax_income_rate,
        cdhr_threshold_single,
        cdhr_threshold_couple,
        salary_deduction_min,
        salary_deduction_max,
        childcare_rate,
        childcare_cap_per_child,
        home_employment_rate,
        home_employment_cap,
        home_employment_cap_per_child,
        home_employment_cap_max,
        donation_hardship_rate,
        donation_hardship_cap,
        donation_other_rate,
        donation_other_income_limit
    );
    // Ce plafond ne se modifie pas dans l'app : des paramètres enregistrés avant son relèvement gardent l'ancien.
    rules.donation_hardship_cap = rules
        .donation_hardship_cap
        .max(TaxRules::defaults(stored.year).donation_hardship_cap);
    // Absent de paramètres complets : la contribution différentielle ne s'applique pas.
    if has_brackets {
        rules.cdhr_rate = stored.cdhr_rate.map(|n| n.0);
    }
    rules
}

/// Mêmes clés que l'encodage Swift, pour que l'archive reste lisible par les deux applications.
pub fn write(rules: &TaxRules) -> Vec<u8> {
    let number = |d: Decimal| serde_json::Value::Number(super::json::to_number(d));
    let list = |brackets: &[TaxBracket]| {
        brackets
            .iter()
            .map(|b| {
                let mut entry = serde_json::Map::new();
                if let Some(up_to) = b.up_to {
                    entry.insert("upTo".into(), number(up_to));
                }
                entry.insert("rate".into(), number(b.rate));
                serde_json::Value::Object(entry)
            })
            .collect::<Vec<_>>()
    };
    let mut map = serde_json::Map::new();
    map.insert("year".into(), rules.year.into());
    map.insert("isProvisional".into(), rules.is_provisional.into());
    map.insert("brackets".into(), list(&rules.brackets).into());
    map.insert("cehrSingle".into(), list(&rules.cehr_single).into());
    map.insert("cehrCouple".into(), list(&rules.cehr_couple).into());
    if let Some(rate) = rules.cdhr_rate {
        map.insert("cdhrRate".into(), number(rate));
    }
    macro_rules! write {
        ($($key:literal => $field:ident),*) => {
            $(map.insert($key.into(), number(rules.$field));)*
        };
    }
    write!(
        "quotientCapPerHalfPart" => quotient_cap_per_half_part,
        "acquisitionGainThreshold" => acquisition_gain_threshold,
        "acquisitionGainAllowance" => acquisition_gain_allowance,
        "socialRatePatrimony" => social_rate_patrimony,
        "socialRateActivity" => social_rate_activity,
        "salaryContributionRate" => salary_contribution_rate,
        "flatTaxIncomeRate" => flat_tax_income_rate,
        "cdhrThresholdSingle" => cdhr_threshold_single,
        "cdhrThresholdCouple" => cdhr_threshold_couple,
        "salaryDeductionMin" => salary_deduction_min,
        "salaryDeductionMax" => salary_deduction_max,
        "childcareRate" => childcare_rate,
        "childcareCapPerChild" => childcare_cap_per_child,
        "homeEmploymentRate" => home_employment_rate,
        "homeEmploymentCap" => home_employment_cap,
        "homeEmploymentCapPerChild" => home_employment_cap_per_child,
        "homeEmploymentCapMax" => home_employment_cap_max,
        "donationHardshipRate" => donation_hardship_rate,
        "donationHardshipCap" => donation_hardship_cap,
        "donationOtherRate" => donation_other_rate,
        "donationOtherIncomeLimit" => donation_other_income_limit
    );
    serde_json::to_vec(&map).expect("JSON")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parametres_relus_apres_ecriture() {
        for year in [2024, 2025, 2027] {
            let rules = TaxRules::defaults(year);
            assert_eq!(read(&write(&rules), year), rules);
        }
    }

    #[test]
    fn ancien_plafond_des_dons_releve() {
        for year in [2025, 2026] {
            let mut rules = TaxRules::defaults(year);
            rules.donation_hardship_cap = Decimal::from(1000);
            assert_eq!(read(&write(&rules), year), TaxRules::defaults(year));
        }
        let rules = TaxRules::defaults(2024);
        assert_eq!(
            read(&write(&rules), 2024).donation_hardship_cap,
            Decimal::from(1000)
        );
    }
}
