//! Quantités restantes, valeurs au vesting et contrôles de cohérence des ventes.

use crate::splits::{self, SplitEvent};
use chrono::{Months, NaiveDate};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::collections::HashMap;
use uuid::Uuid;

/// Vue « valeur » d'un lot.
#[derive(Clone, Debug, PartialEq)]
pub struct LotFacts {
    pub id: Uuid,
    /// Date de l'attribution (sert au délai de conservation).
    pub grant_date: Option<NaiveDate>,
    pub vest_date: NaiveDate,
    /// Quantité acquise, telle que saisie.
    pub raw_quantity: Decimal,
    /// Cours au vesting, en USD.
    pub fmv_usd: Option<Decimal>,
    /// Nombre d'euros pour 1 $ au vesting.
    pub eur_per_usd: Option<Decimal>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct SaleLineFacts {
    pub sale_id: Uuid,
    pub lot_id: Uuid,
    pub sale_date: NaiveDate,
    pub raw_quantity: Decimal,
}

/// Problème bloquant l'enregistrement d'une vente. Le message est composé par l'interface.
#[derive(Clone, Debug, PartialEq)]
pub enum SaleIssue {
    NoLines,
    InvalidPrice,
    InvalidRate,
    NonPositiveQuantity {
        lot_id: Uuid,
    },
    LotNotVested {
        lot_id: Uuid,
    },
    LotNotYetSellable {
        lot_id: Uuid,
        sellable_from: NaiveDate,
    },
    MissingVestData {
        lot_id: Uuid,
    },
    ExceedsRemaining {
        lot_id: Uuid,
        available: Decimal,
    },
}

/// Délai minimal entre l'attribution et la cession, en années.
pub const MINIMUM_YEARS_FROM_GRANT_TO_SALE: u32 = 2;

pub fn current_quantity(lot: &LotFacts, splits: &[SplitEvent]) -> Decimal {
    lot.raw_quantity * splits::factor(lot.vest_date, splits)
}

pub fn sold_current_quantity(
    lot_id: Uuid,
    lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    excluding_sale: Option<Uuid>,
) -> Decimal {
    lines
        .iter()
        .filter(|l| l.lot_id == lot_id && Some(l.sale_id) != excluding_sale)
        .map(|l| l.raw_quantity * splits::factor(l.sale_date, splits))
        .sum()
}

/// Quantité restante du lot, en actions d'aujourd'hui.
pub fn remaining_current_quantity(
    lot: &LotFacts,
    lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    excluding_sale: Option<Uuid>,
) -> Decimal {
    current_quantity(lot, splits) - sold_current_quantity(lot.id, lines, splits, excluding_sale)
}

/// Quantité restante dans les unités en vigueur à `date`.
pub fn remaining_quantity(
    lot: &LotFacts,
    date: NaiveDate,
    lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    excluding_sale: Option<Uuid>,
) -> Decimal {
    remaining_current_quantity(lot, lines, splits, excluding_sale) / splits::factor(date, splits)
}

pub fn is_vested(lot: &LotFacts, as_of: NaiveDate) -> bool {
    lot.vest_date <= as_of
}

/// Le vesting, et au plus tôt 2 ans après l'attribution.
pub fn sellable_date(lot: &LotFacts) -> NaiveDate {
    lot.grant_date
        .and_then(|g| g.checked_add_months(Months::new(12 * MINIMUM_YEARS_FROM_GRANT_TO_SALE)))
        .map_or(lot.vest_date, |end| lot.vest_date.max(end))
}

pub fn is_sellable(lot: &LotFacts, as_of: NaiveDate) -> bool {
    sellable_date(lot) <= as_of
}

pub fn vest_price_usd_per_current_share(lot: &LotFacts, splits: &[SplitEvent]) -> Option<Decimal> {
    let fmv = lot.fmv_usd.filter(|v| *v > dec!(0))?;
    Some(fmv / splits::factor(lot.vest_date, splits))
}

/// Valeur au vesting en €, pour une action d'aujourd'hui : base du gain d'acquisition.
pub fn vest_value_eur_per_current_share(lot: &LotFacts, splits: &[SplitEvent]) -> Option<Decimal> {
    let usd = vest_price_usd_per_current_share(lot, splits)?;
    let rate = lot.eur_per_usd.filter(|v| *v > dec!(0))?;
    Some(usd * rate)
}

pub fn gross_proceeds_eur(
    raw_quantity: Decimal,
    price_usd: Decimal,
    eur_per_usd: Decimal,
) -> Decimal {
    raw_quantity * price_usd * eur_per_usd
}

/// Contrôle une vente avant enregistrement.
#[allow(clippy::too_many_arguments)]
pub fn validate_sale(
    sale_date: NaiveDate,
    price_usd: Decimal,
    eur_per_usd: Decimal,
    allocations: &HashMap<Uuid, Decimal>,
    lots: &[LotFacts],
    existing_lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    editing_sale: Option<Uuid>,
) -> Vec<SaleIssue> {
    let mut issues = Vec::new();
    if price_usd <= dec!(0) {
        issues.push(SaleIssue::InvalidPrice);
    }
    if eur_per_usd <= dec!(0) {
        issues.push(SaleIssue::InvalidRate);
    }
    let mut used: Vec<(Uuid, Decimal)> = allocations
        .iter()
        .filter(|(_, q)| !q.is_zero())
        .map(|(id, q)| (*id, *q))
        .collect();
    used.sort_by_key(|(id, _)| *id);
    if used.is_empty() {
        issues.push(SaleIssue::NoLines);
    }
    for (lot_id, quantity) in used {
        let Some(lot) = lots.iter().find(|l| l.id == lot_id) else {
            continue;
        };
        if quantity < dec!(0) {
            issues.push(SaleIssue::NonPositiveQuantity { lot_id });
            continue;
        }
        if !is_vested(lot, sale_date) {
            issues.push(SaleIssue::LotNotVested { lot_id });
            continue;
        }
        if !is_sellable(lot, sale_date) {
            issues.push(SaleIssue::LotNotYetSellable {
                lot_id,
                sellable_from: sellable_date(lot),
            });
        }
        if vest_value_eur_per_current_share(lot, splits).is_none() {
            issues.push(SaleIssue::MissingVestData { lot_id });
        }
        let available = remaining_quantity(lot, sale_date, existing_lines, splits, editing_sale);
        if quantity > available {
            issues.push(SaleIssue::ExceedsRemaining { lot_id, available });
        }
    }
    issues
}

/// Répartit une quantité sur les lots cessibles, du plus ancien au plus récent.
pub fn allocate_oldest_first(
    total: Decimal,
    sale_date: NaiveDate,
    lots: &[LotFacts],
    existing_lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    editing_sale: Option<Uuid>,
) -> HashMap<Uuid, Decimal> {
    let mut eligible: Vec<&LotFacts> = lots
        .iter()
        .filter(|l| {
            is_vested(l, sale_date)
                && is_sellable(l, sale_date)
                && vest_value_eur_per_current_share(l, splits).is_some()
        })
        .collect();
    eligible.sort_by_key(|l| l.vest_date);
    let mut left = total;
    let mut result = HashMap::new();
    for lot in eligible {
        if left <= dec!(0) {
            break;
        }
        let available = remaining_quantity(lot, sale_date, existing_lines, splits, editing_sale);
        if available <= dec!(0) {
            continue;
        }
        let take = available.min(left);
        result.insert(lot.id, take);
        left -= take;
    }
    result
}
