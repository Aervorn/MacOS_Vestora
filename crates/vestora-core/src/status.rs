//! Répartition des actions entre les quatre statuts, en actions d'aujourd'hui.

use crate::positions::{self, LotFacts, SaleLineFacts};
use crate::splits::SplitEvent;
use chrono::NaiveDate;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct StatusBreakdown {
    pub sold: Decimal,
    pub sellable: Decimal,
    pub holding: Decimal,
    pub upcoming: Decimal,
}

impl StatusBreakdown {
    pub fn total(&self) -> Decimal {
        self.sold + self.sellable + self.holding + self.upcoming
    }

    /// Part d'une quantité dans le total, entre 0 et 1.
    pub fn share(&self, quantity: Decimal) -> Decimal {
        if self.total() > dec!(0) {
            quantity / self.total()
        } else {
            dec!(0)
        }
    }

    pub fn compute<'a>(
        lots: impl IntoIterator<Item = &'a LotFacts>,
        lines: &[SaleLineFacts],
        splits: &[SplitEvent],
        as_of: NaiveDate,
    ) -> Self {
        let mut r = StatusBreakdown::default();
        for lot in lots {
            let current = positions::current_quantity(lot, splits);
            if !positions::is_vested(lot, as_of) {
                r.upcoming += current;
                continue;
            }
            let remaining =
                positions::remaining_current_quantity(lot, lines, splits, None).max(dec!(0));
            r.sold += current - remaining;
            if positions::is_sellable(lot, as_of) {
                r.sellable += remaining;
            } else {
                r.holding += remaining;
            }
        }
        r
    }
}
