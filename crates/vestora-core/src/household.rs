//! Foyer d'une année, à partir de ce qui est enregistré : cases de la déclaration ou champs saisis.

use crate::backup::payload::TaxProfileRecord;
use crate::backup::BackupError;
use crate::declaration::{BoxKind, DeclarationSummary};
use crate::rules::{Household, TaxRules};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Deserialize;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredBox {
    code: String,
    #[serde(deserialize_with = "crate::backup::json::number")]
    amount: Decimal,
    custom_kind: Option<String>,
}

/// Foyer sans profil enregistré : aucun revenu, une part.
pub fn empty() -> Household {
    Household::new(dec!(0), dec!(1), false)
}

/// D'après les cases de la déclaration si elles existent, sinon d'après les champs saisis.
pub fn from_profile(
    profile: &TaxProfileRecord,
    rules: &TaxRules,
) -> Result<Household, BackupError> {
    let boxes: Vec<StoredBox> = if profile.boxes_data.0.is_empty() {
        Vec::new()
    } else {
        serde_json::from_slice(&profile.boxes_data.0).map_err(|_| BackupError::UnreadableContent)?
    };
    let prior: Vec<Decimal> = [
        profile.prior_reference_income1,
        profile.prior_reference_income2,
    ]
    .into_iter()
    .flatten()
    .map(|d| d.0)
    .collect();

    let mut household = Household::new(
        profile.net_taxable_income.0,
        profile.parts.0,
        profile.is_couple,
    );
    household.carried_losses = profile.carried_losses.0;
    household.children = u32::try_from(profile.children).unwrap_or(0);
    household.advance_received = profile.advance_received.0;
    household.prior_reference_incomes = prior;

    if boxes.is_empty() {
        household.tax_reductions = profile.tax_reductions.0;
        household.tax_credits = profile.tax_credits.0;
        household.withholding_paid = profile.withholding_paid.0;
    } else {
        let kinds: Vec<(BoxKind, Decimal)> = boxes
            .iter()
            .map(|b| {
                let kind = BoxKind::of_code(&b.code)
                    .or_else(|| b.custom_kind.as_deref().and_then(BoxKind::from_name))
                    .unwrap_or(BoxKind::Info);
                (kind, b.amount)
            })
            .collect();
        let declaration = DeclarationSummary::compute(&kinds, rules);
        household.net_taxable_income = declaration.net_taxable_income();
        household.declaration = Some(declaration);
    }
    Ok(household)
}
