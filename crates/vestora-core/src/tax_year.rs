//! Préparation des ventes d'une année pour le moteur fiscal.

use crate::positions::{self, LotFacts};
use crate::splits::{self, SplitEvent};
use crate::tax_engine::SoldShares;
use chrono::{Datelike, NaiveDate};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use uuid::Uuid;

#[derive(Clone, Debug)]
pub struct SaleFactsLine {
    pub lot: LotFacts,
    pub raw_quantity: Decimal,
}

#[derive(Clone, Debug)]
pub struct SaleFacts {
    pub id: Uuid,
    pub date: NaiveDate,
    pub price_usd: Decimal,
    pub eur_per_usd: Decimal,
    pub fees_usd: Decimal,
    pub other_fees_eur: Decimal,
    pub lines: Vec<SaleFactsLine>,
}

impl SaleFacts {
    pub fn is_complete(&self) -> bool {
        self.price_usd > dec!(0) && self.eur_per_usd > dec!(0)
    }
}

/// Vente ou lot exclu du calcul. Le message est composé par l'interface.
#[derive(Clone, Debug, PartialEq)]
pub enum PreparationIssue {
    IncompleteSale {
        sale_date: NaiveDate,
    },
    MissingVestData {
        sale_date: NaiveDate,
        vest_date: NaiveDate,
    },
}

#[derive(Clone, Debug, Default)]
pub struct Preparation {
    pub shares: Vec<SoldShares>,
    pub issues: Vec<PreparationIssue>,
    pub included_sales: usize,
}

/// Convertit les ventes de l'année en lignes de cession en €.
/// Les frais d'une vente sont répartis entre ses lignes au prorata des quantités.
pub fn prepare(sales: &[SaleFacts], year: i32, splits: &[SplitEvent]) -> Preparation {
    let mut p = Preparation::default();
    for sale in sales.iter().filter(|s| s.date.year() == year) {
        if !sale.is_complete() {
            p.issues.push(PreparationIssue::IncompleteSale {
                sale_date: sale.date,
            });
            continue;
        }
        let factor = splits::factor(sale.date, splits);
        let total_raw: Decimal = sale.lines.iter().map(|l| l.raw_quantity).sum();
        if total_raw <= dec!(0) {
            continue;
        }
        let fees = sale.fees_usd * sale.eur_per_usd + sale.other_fees_eur;
        p.included_sales += 1;
        for line in &sale.lines {
            let Some(vest_value) = positions::vest_value_eur_per_current_share(&line.lot, splits)
            else {
                p.issues.push(PreparationIssue::MissingVestData {
                    sale_date: sale.date,
                    vest_date: line.lot.vest_date,
                });
                continue;
            };
            p.shares.push(SoldShares {
                quantity: line.raw_quantity * factor,
                vest_value_eur: vest_value,
                sale_price_eur: sale.price_usd / factor * sale.eur_per_usd,
                fees_eur: fees * line.raw_quantity / total_raw,
            });
        }
    }
    p
}
