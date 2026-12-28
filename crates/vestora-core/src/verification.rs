//! Comparaison, date de vesting par date de vesting, des cours et taux saisis avec des références :
//! cours de l'action selon la règle choisie, taux BCE du jour de l'opération.

use crate::amount::round;
use crate::backup::json::ExactDecimal;
use crate::backup::payload::BackupPayload;
use chrono::{Datelike, Days, NaiveDate, TimeZone, Weekday};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

/// Écart sous lequel une référence est « la » valeur du broker : 0,05 %.
const MATCH_TOLERANCE: Decimal = dec!(0.0005);

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Bar {
    pub open: Decimal,
    pub high: Decimal,
    pub low: Decimal,
    pub close: Decimal,
}

pub type Prices = BTreeMap<NaiveDate, Bar>;
/// Taux BCE (€ pour 1 $) indexés par le jour demandé.
pub type Rates = BTreeMap<NaiveDate, Decimal>;

/// Valeur de marché qu'un broker peut retenir pour un vesting.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Reference {
    /// Clôture du jour de livraison, entre J et J+3 : la plus proche du cours saisi.
    #[default]
    Delivery,
    Close,
    PreviousClose,
    Open,
    Midpoint,
    NextClose,
}

impl Reference {
    pub const ALL: [Reference; 6] = [
        Reference::Delivery,
        Reference::Close,
        Reference::PreviousClose,
        Reference::Open,
        Reference::Midpoint,
        Reference::NextClose,
    ];

    pub fn value(
        self,
        prices: &Prices,
        operation: NaiveDate,
        entered: Option<Decimal>,
    ) -> Option<Decimal> {
        match self {
            Reference::Delivery => {
                let entered = entered?;
                // La première séance à partir de l'opération, puis les trois suivantes ; jamais une
                // séance lointaine si l'historique commence plus tard.
                let limit = operation.checked_add_days(Days::new(10))?;
                let mut best = None::<Decimal>;
                for (_, bar) in prices.range(operation..=limit).take(4) {
                    if best.is_none_or(|b| (bar.close - entered).abs() < (b - entered).abs()) {
                        best = Some(bar.close);
                    }
                }
                best
            }
            Reference::Close => session(prices, operation).map(|(_, b)| b.close),
            Reference::PreviousClose => prices
                .range(operation.checked_sub_days(Days::new(7))?..operation)
                .next_back()
                .map(|(_, b)| b.close),
            Reference::Open => session(prices, operation).map(|(_, b)| b.open),
            Reference::Midpoint => {
                session(prices, operation).map(|(_, b)| (b.high + b.low) / dec!(2))
            }
            Reference::NextClose => {
                let (day, _) = session(prices, operation)?;
                session(prices, day.succ_opt()?).map(|(_, b)| b.close)
            }
        }
    }
}

/// Séance du jour, ou la première qui suit dans la semaine.
fn session(prices: &Prices, day: NaiveDate) -> Option<(NaiveDate, Bar)> {
    let limit = day.checked_add_days(Days::new(7))?;
    prices.range(day..=limit).next().map(|(d, b)| (*d, *b))
}

/// Séance de J−3 à J+5 (en jours de bourse) dont la clôture égale le cours ; la plus proche de J.
pub fn close_offset(prices: &Prices, price: Decimal, operation: NaiveDate) -> Option<i32> {
    let days: Vec<_> = prices.iter().collect();
    let limit = operation.checked_add_days(Days::new(10))?;
    let index = days
        .iter()
        .position(|(d, _)| **d >= operation && **d <= limit)? as i32;
    [0, 1, -1, 2, -2, 3, -3, 4, 5].into_iter().find(|offset| {
        usize::try_from(index + offset)
            .ok()
            .and_then(|i| days.get(i))
            .is_some_and(|(_, bar)| {
                !bar.close.is_zero() && ((price - bar.close) / bar.close).abs() <= MATCH_TOLERANCE
            })
    })
}

/// La date elle-même en semaine, le lundi suivant pour un week-end. Jours fériés ignorés.
pub fn operation_date(day: NaiveDate) -> NaiveDate {
    let shift = match day.weekday() {
        Weekday::Sat => 2,
        Weekday::Sun => 1,
        _ => 0,
    };
    day.checked_add_days(Days::new(shift)).unwrap_or(day)
}

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Options {
    pub reference: Reference,
    /// Tolérances en pourcentage.
    pub price_tolerance: Decimal,
    pub rate_tolerance: Decimal,
}

#[derive(Clone, Copy, Debug, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Scope {
    Price,
    Rate,
    Both,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Check {
    pub date: NaiveDate,
    pub operation_date: NaiveDate,
    pub lot_count: usize,
    pub grants: Vec<String>,
    /// Les lots de cette date ont des valeurs différentes.
    pub inconsistent: bool,
    pub price: Option<String>,
    pub reference_price: Option<String>,
    pub price_gap: Option<String>,
    pub price_out: bool,
    pub close_offset: Option<i32>,
    pub rate: Option<String>,
    pub reference_rate: Option<String>,
    pub rate_gap: Option<String>,
    pub rate_out: bool,
    /// Ce qu'on peut remplacer par la référence.
    pub can_replace_price: bool,
    pub can_replace_rate: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct Verification {
    pub checks: Vec<Check>,
    /// Pour chaque règle, nombre de dates où elle correspond au cours saisi, la meilleure d'abord.
    pub matches: Vec<(Reference, usize)>,
    pub comparable: usize,
}

struct Day {
    lot_count: usize,
    grants: BTreeSet<String>,
    prices: Vec<Decimal>,
    rates: Vec<Decimal>,
}

fn days<Tz: TimeZone>(payload: &BackupPayload, zone: &Tz) -> BTreeMap<NaiveDate, Day> {
    let mut days: BTreeMap<NaiveDate, Day> = BTreeMap::new();
    for grant in &payload.grants {
        for lot in &grant.lots {
            if lot.fmv_usd.is_none() && lot.eur_per_usd.is_none() {
                continue;
            }
            let day = days.entry(lot.vest_date.day(zone)).or_insert_with(|| Day {
                lot_count: 0,
                grants: BTreeSet::new(),
                prices: Vec::new(),
                rates: Vec::new(),
            });
            day.lot_count += 1;
            if !grant.grant_number.is_empty() {
                day.grants.insert(grant.grant_number.clone());
            }
            if let Some(v) = lot.fmv_usd.map(|v| v.0).filter(|v| !day.prices.contains(v)) {
                day.prices.push(v);
            }
            if let Some(v) = lot
                .eur_per_usd
                .map(|v| v.0)
                .filter(|v| !day.rates.contains(v))
            {
                day.rates.push(v);
            }
        }
    }
    days
}

/// Dates à interroger : la première et la dernière, et les jours d'opération pour les taux.
pub fn operation_dates<Tz: TimeZone>(payload: &BackupPayload, zone: &Tz) -> Vec<NaiveDate> {
    let set: BTreeSet<NaiveDate> = days(payload, zone)
        .keys()
        .map(|d| operation_date(*d))
        .collect();
    set.into_iter().collect()
}

fn gap(entered: Option<Decimal>, reference: Option<Decimal>) -> Option<Decimal> {
    let (entered, reference) = (entered?, reference.filter(|r| !r.is_zero())?);
    Some((entered - reference) / reference)
}

fn text(value: Decimal) -> String {
    value.normalize().to_string()
}

struct Found {
    price: Option<Decimal>,
    rate: Option<Decimal>,
}

fn references(
    day: &Day,
    date: NaiveDate,
    prices: &Prices,
    rates: &Rates,
    reference: Reference,
) -> Found {
    let operation = operation_date(date);
    let entered = (day.prices.len() == 1).then(|| day.prices[0]);
    Found {
        price: reference.value(prices, operation, entered),
        rate: rates
            .range(
                operation
                    .checked_sub_days(Days::new(7))
                    .unwrap_or(operation)..=operation,
            )
            .next_back()
            .map(|(_, r)| *r),
    }
}

pub fn build<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    prices: &Prices,
    rates: &Rates,
    options: Options,
) -> Verification {
    let limit = |percent: Decimal| percent.max(dec!(0)) / dec!(100);
    let (price_limit, rate_limit) = (
        limit(options.price_tolerance),
        limit(options.rate_tolerance),
    );
    let mut matches: Vec<(Reference, usize)> = Reference::ALL.map(|r| (r, 0)).to_vec();
    let mut comparable = 0;
    let checks = days(payload, zone)
        .into_iter()
        .map(|(date, day)| {
            let operation = operation_date(date);
            let inconsistent = day.prices.len() > 1 || day.rates.len() > 1;
            let price = (day.prices.len() == 1).then(|| day.prices[0]);
            let rate = (day.rates.len() == 1).then(|| day.rates[0]);
            let found = references(&day, date, prices, rates, options.reference);
            if let Some(entered) = price {
                if Reference::ALL
                    .iter()
                    .any(|r| r.value(prices, operation, price).is_some())
                {
                    comparable += 1;
                }
                for (reference, count) in &mut matches {
                    let value = reference.value(prices, operation, price);
                    if gap(Some(entered), value).is_some_and(|g| g.abs() <= MATCH_TOLERANCE) {
                        *count += 1;
                    }
                }
            }
            let price_gap = gap(price, found.price);
            let rate_gap = gap(rate, found.rate);
            let price_out = price_gap.is_some_and(|g| g.abs() > price_limit);
            let rate_out = rate_gap.is_some_and(|g| g.abs() > rate_limit);
            Check {
                date,
                operation_date: operation,
                lot_count: day.lot_count,
                grants: day.grants.into_iter().collect(),
                inconsistent,
                price: price.map(text),
                reference_price: found.price.map(text),
                price_gap: price_gap.map(|g| text(round(g, 6))),
                price_out,
                close_offset: price.and_then(|p| close_offset(prices, p, operation)),
                rate: rate.map(text),
                reference_rate: found.rate.map(text),
                rate_gap: rate_gap.map(|g| text(round(g, 6))),
                rate_out,
                can_replace_price: found.price.is_some() && (inconsistent || price_out),
                can_replace_rate: found.rate.is_some() && (inconsistent || rate_out),
            }
        })
        .collect();
    matches.sort_by_key(|(_, count)| std::cmp::Reverse(*count));
    Verification {
        checks,
        matches,
        comparable,
    }
}

/// Remplace, pour tous les lots valorisés des dates choisies, le cours et/ou le taux par la référence.
/// Seules les valeurs hors tolérance sont touchées. Renvoie le nombre de lots modifiés.
pub fn replace<Tz: TimeZone>(
    payload: &mut BackupPayload,
    zone: &Tz,
    prices: &Prices,
    rates: &Rates,
    options: Options,
    dates: &[NaiveDate],
    scope: Scope,
) -> usize {
    let report = build(payload, zone, prices, rates, options);
    let grouped = days(payload, zone);
    let mut changed = 0;
    for check in report.checks.iter().filter(|c| dates.contains(&c.date)) {
        let found = references(
            &grouped[&check.date],
            check.date,
            prices,
            rates,
            options.reference,
        );
        let price = found
            .price
            .filter(|_| scope != Scope::Rate && check.can_replace_price);
        let rate = found
            .rate
            .filter(|_| scope != Scope::Price && check.can_replace_rate);
        for lot in payload.grants.iter_mut().flat_map(|g| &mut g.lots) {
            if lot.vest_date.day(zone) != check.date
                || (lot.fmv_usd.is_none() && lot.eur_per_usd.is_none())
            {
                continue;
            }
            let mut touched = false;
            if let Some(value) = price.filter(|v| lot.fmv_usd.map(|x| x.0) != Some(*v)) {
                lot.fmv_usd = Some(ExactDecimal(value));
                touched = true;
            }
            if let Some(value) = rate.filter(|v| lot.eur_per_usd.map(|x| x.0) != Some(*v)) {
                lot.eur_per_usd = Some(ExactDecimal(value));
                lot.fx_source = "ecb".into();
                touched = true;
            }
            changed += usize::from(touched);
        }
    }
    changed
}
