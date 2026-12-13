//! La frise en plein écran : chaque lot de chaque attribution, et ce que le portefeuille vaut à une
//! date observée, mois par mois. Les valeurs sont toujours au cours du moment : ce n'est pas une
//! prévision, et pour le passé ce n'est pas la valeur de l'époque.

use crate::amount::round;
use crate::backup::payload::BackupPayload;
use crate::backup::portfolio::Portfolio;
use crate::positions::{self, SaleLineFacts};
use crate::splits;
use chrono::{Datelike, Months, NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Serialize;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Frise {
    /// Premier jour du premier mois affiché.
    pub start: NaiveDate,
    pub months: usize,
    /// Mois en cours.
    pub current: usize,
    /// Début de chaque année, en mois depuis `start`.
    pub years: Vec<(f64, i32)>,
    pub lanes: Vec<Lane>,
    pub sales: Vec<SaleMark>,
    /// Une situation par mois.
    pub states: Vec<State>,
}

#[derive(Debug, Serialize)]
pub struct Lane {
    pub number: String,
    pub granted: NaiveDate,
    /// Positions en mois depuis `start`.
    pub from: f64,
    pub to: f64,
    pub lots: Vec<Dot>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Dot {
    pub date: NaiveDate,
    pub at: f64,
    pub shares: String,
    /// Sert à la taille du point.
    pub large: bool,
    pub sellable_from: NaiveDate,
}

#[derive(Debug, Serialize)]
pub struct SaleMark {
    pub date: NaiveDate,
    pub at: f64,
    pub shares: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum DotState {
    Sold,
    Sellable,
    Holding,
    Upcoming,
}

#[derive(Debug, Serialize)]
pub struct Amount {
    pub shares: String,
    pub value: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct State {
    pub date: NaiveDate,
    pub sellable: Amount,
    pub holding: Amount,
    pub upcoming: Amount,
    /// Dans l'ordre des lots de chaque ligne.
    pub lots: Vec<Vec<DotState>>,
}

fn month_index(start: NaiveDate, date: NaiveDate) -> i32 {
    (date.year() - start.year()) * 12 + date.month() as i32 - start.month() as i32
}

fn position(start: NaiveDate, date: NaiveDate) -> f64 {
    f64::from(month_index(start, date)) + f64::from(date.day0()) / 31.0
}

fn month_end(first: NaiveDate) -> NaiveDate {
    first
        .checked_add_months(Months::new(1))
        .and_then(|d| d.pred_opt())
        .unwrap_or(first)
}

/// Vide sans aucun lot.
pub fn build<Tz: TimeZone>(
    payload: &BackupPayload,
    share_eur: Option<Decimal>,
    zone: &Tz,
    today: NaiveDate,
) -> Option<Frise> {
    let portfolio = Portfolio::new(payload, zone);
    let splits = &portfolio.splits;
    if portfolio.lots.is_empty() {
        return None;
    }
    let first = portfolio
        .lots
        .iter()
        .map(|l| {
            l.lot
                .grant_date
                .unwrap_or(l.lot.vest_date)
                .min(l.lot.vest_date)
        })
        .min()?
        .min(today);
    let last = portfolio
        .lots
        .iter()
        .map(|l| positions::sellable_date(&l.lot))
        .max()?
        .max(today);
    let start = first.with_day(1)?;
    let months = usize::try_from(month_index(start, last)).ok()? + 1;

    let mut grants: Vec<_> = payload
        .grants
        .iter()
        .filter(|g| !g.lots.is_empty())
        .collect();
    grants.sort_by_key(|g| (g.grant_date.day(zone), g.grant_number.clone()));
    let lots_of: Vec<Vec<_>> = grants
        .iter()
        .map(|grant| {
            let mut lots: Vec<_> = grant
                .lots
                .iter()
                .filter_map(|r| portfolio.lots.iter().find(|l| l.lot.id == r.uuid))
                .map(|l| &l.lot)
                .collect();
            lots.sort_by_key(|l| l.vest_date);
            lots
        })
        .collect();

    let lanes = grants
        .iter()
        .zip(&lots_of)
        .map(|(grant, lots)| {
            let granted = grant.grant_date.day(zone);
            Lane {
                number: grant.grant_number.clone(),
                granted,
                from: position(start, granted),
                to: lots.last().map_or(0.0, |l| position(start, l.vest_date)),
                lots: lots
                    .iter()
                    .map(|lot| {
                        let shares = positions::current_quantity(lot, splits);
                        Dot {
                            date: lot.vest_date,
                            at: position(start, lot.vest_date),
                            shares: shares.normalize().to_string(),
                            large: shares >= dec!(30),
                            sellable_from: positions::sellable_date(lot),
                        }
                    })
                    .collect(),
            }
        })
        .collect();

    let mut sales: Vec<_> = portfolio
        .sales
        .iter()
        .map(|sale| {
            let shares: Decimal = sale.lines.iter().map(|l| l.raw_quantity).sum();
            SaleMark {
                date: sale.date,
                at: position(start, sale.date),
                shares: (shares * splits::factor(sale.date, splits))
                    .normalize()
                    .to_string(),
            }
        })
        .collect();
    sales.sort_by_key(|s| s.date);

    let current = usize::try_from(month_index(start, today)).ok()?;
    let amount = |shares: Decimal| Amount {
        shares: shares.normalize().to_string(),
        value: share_eur.map(|p| round(shares * p, 2).normalize().to_string()),
    };
    let states = (0..months)
        .filter_map(|index| {
            let month = start.checked_add_months(Months::new(u32::try_from(index).ok()?))?;
            let date = if index == current {
                today
            } else {
                month_end(month)
            };
            let lines: Vec<SaleLineFacts> = portfolio
                .lines
                .iter()
                .filter(|l| l.sale_date <= date)
                .cloned()
                .collect();
            let (mut sellable, mut holding, mut upcoming) = (dec!(0), dec!(0), dec!(0));
            let lots = lots_of
                .iter()
                .map(|lots| {
                    lots.iter()
                        .map(|lot| {
                            if !positions::is_vested(lot, date) {
                                upcoming += positions::current_quantity(lot, splits);
                                return DotState::Upcoming;
                            }
                            let left =
                                positions::remaining_current_quantity(lot, &lines, splits, None);
                            if left <= dec!(0) {
                                DotState::Sold
                            } else if positions::is_sellable(lot, date) {
                                sellable += left;
                                DotState::Sellable
                            } else {
                                holding += left;
                                DotState::Holding
                            }
                        })
                        .collect()
                })
                .collect();
            Some(State {
                date,
                sellable: amount(sellable),
                holding: amount(holding),
                upcoming: amount(upcoming),
                lots,
            })
        })
        .collect();

    Some(Frise {
        start,
        months,
        current,
        years: (start.year()..=last.year())
            .filter_map(|year| {
                let january = NaiveDate::from_ymd_opt(year, 1, 1)?;
                Some((position(start, january).max(0.0), year))
            })
            .collect(),
        lanes,
        sales,
        states,
    })
}
