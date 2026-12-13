//! Conversion des quantités et des cours entre unités d'avant et d'après un split.

use chrono::NaiveDate;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

/// `ratio` = actions nouvelles pour une ancienne ; `date` = jour « ex-split ».
#[derive(Clone, Debug, PartialEq)]
pub struct SplitEvent {
    pub date: NaiveDate,
    pub ratio: Decimal,
}

/// Facteur qui transforme une quantité observée le jour `date` en actions d'aujourd'hui.
pub fn factor(date: NaiveDate, splits: &[SplitEvent]) -> Decimal {
    splits
        .iter()
        .filter(|s| s.date > date && s.ratio > dec!(0))
        .fold(dec!(1), |acc, s| acc * s.ratio)
}

/// Facteur qui transforme une quantité observée le jour `from` en unités du jour `to`.
pub fn factor_between(from: NaiveDate, to: NaiveDate, splits: &[SplitEvent]) -> Decimal {
    if to <= from {
        return dec!(1);
    }
    splits
        .iter()
        .filter(|s| s.date > from && s.date <= to && s.ratio > dec!(0))
        .fold(dec!(1), |acc, s| acc * s.ratio)
}
