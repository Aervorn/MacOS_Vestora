//! Calendrier de vesting type : un premier vesting renforcé, puis trimestriel.

use chrono::{Months, NaiveDate};
use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    pub date: NaiveDate,
    pub quantity: Decimal,
}

/// Quantités entières ; le reliquat d'arrondi va aux derniers vestings.
pub fn make(
    total: Decimal,
    first_vest_date: NaiveDate,
    first_share: Decimal,
    quarterly_count: u32,
) -> Vec<Entry> {
    if total <= dec!(0) {
        return Vec::new();
    }
    if quarterly_count == 0 {
        return vec![Entry {
            date: first_vest_date,
            quantity: total,
        }];
    }
    let count = Decimal::from(quarterly_count);
    let first = (total * first_share.max(dec!(0)).min(dec!(1))).trunc();
    let rest = total - first;
    let base = (rest / count).trunc();
    let remainder = (rest - base * count).trunc().to_u32().unwrap_or(0);

    let mut entries = vec![Entry {
        date: first_vest_date,
        quantity: first,
    }];
    for index in 1..=quarterly_count {
        let Some(date) = first_vest_date.checked_add_months(Months::new(3 * index)) else {
            continue;
        };
        let extra = if index > quarterly_count - remainder {
            dec!(1)
        } else {
            dec!(0)
        };
        entries.push(Entry {
            date,
            quantity: base + extra,
        });
    }
    entries.retain(|e| e.quantity > dec!(0));
    entries
}
