//! Tout ce qu'affichent le tableau de bord et la frise, calculé ici : l'interface ne fait que mettre en forme.
//! Les montants sont transmis en texte, pour ne jamais passer par un flottant avant l'affichage.

use crate::amount::round;
use crate::backup::payload::{BackupPayload, SettingValue};
use crate::backup::portfolio::{household_of, rules, Portfolio};
use crate::backup::BackupError;
use crate::market::{PricePoint, Quote};
use crate::positions::{self, LotFacts};
use crate::status::StatusBreakdown;
use crate::{tax_engine, tax_year};
use chrono::{Datelike, NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};

/// Données de marché du moment.
#[derive(Clone, Debug, Default)]
pub struct Market {
    pub quote: Option<Quote>,
    /// Nombre d'euros pour 1 $.
    pub eur_per_usd: Option<Decimal>,
    pub history: Vec<PricePoint>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Dashboard {
    pub today: NaiveDate,
    pub symbol: Option<String>,
    pub company: Option<String>,
    pub price_usd: Option<String>,
    pub change_ratio: Option<String>,
    pub share_eur: Option<String>,
    pub usd_per_eur: Option<String>,
    pub figures: Figures,
    pub grants: Vec<GrantSummary>,
    /// Nombre de lots saisis.
    pub lots: usize,
    pub sale_years: Vec<SaleYear>,
    pub timeline: Vec<TimelineEvent>,
    pub history: Vec<ChartPoint>,
    /// Cours au vesting des lots acquis, pour les repères du graphique.
    pub vests: Vec<ChartPoint>,
    pub warnings: Vec<String>,
}

impl Dashboard {
    pub fn owned_value(&self) -> Option<Decimal> {
        self.figures.owned_eur.as_ref()?.parse().ok()
    }

    pub fn sellable_value(&self) -> Option<Decimal> {
        self.figures.sellable_eur.as_ref()?.parse().ok()
    }
}

#[derive(Clone, Debug, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Figures {
    pub total_eur: Option<String>,
    pub total_shares: String,
    pub sold_eur: String,
    pub sold_shares: String,
    pub owned_eur: Option<String>,
    pub owned_shares: String,
    /// Hausse des actions détenues depuis leur vesting.
    pub since_vest_ratio: Option<String>,
    pub sellable_eur: Option<String>,
    pub sellable_shares: String,
    pub holding_eur: Option<String>,
    pub holding_shares: String,
    pub upcoming_eur: Option<String>,
    pub upcoming_shares: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GrantSummary {
    pub number: String,
    pub date: NaiveDate,
    pub value_eur: Option<String>,
    /// Parts entre 0 et 1, pour la barre.
    pub sold: String,
    pub sellable: String,
    pub holding: String,
    pub upcoming: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleYear {
    pub year: i32,
    pub net_eur: Option<String>,
    pub tax_eur: Option<String>,
    pub sales: Vec<SaleSummary>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleSummary {
    pub date: NaiveDate,
    pub shares: String,
    /// Vides tant que le cours ou le taux de la vente manque.
    pub price_usd: Option<String>,
    pub gross_eur: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum EventKind {
    Vest,
    BecomesSellable,
    Sale,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineEvent {
    pub date: NaiveDate,
    pub kind: EventKind,
    pub shares: String,
    /// Numéros d'attribution concernés (vide pour une vente).
    pub grants: Vec<String>,
    /// Produit brut d'une vente ; valeur au cours du moment pour un vesting.
    pub value_eur: Option<String>,
    /// Vesting passé ou futur encore soumis au délai de conservation à sa date.
    pub locked: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct ChartPoint {
    pub date: NaiveDate,
    pub close: String,
}

fn money(value: Decimal) -> String {
    format!("{:.2}", round(value, 2))
}

fn quantity(value: Decimal) -> String {
    round(value, 4).normalize().to_string()
}

fn ratio(value: Decimal) -> String {
    round(value, 6).normalize().to_string()
}

fn setting(payload: &BackupPayload, key: &str) -> Option<String> {
    match payload.settings.get(key) {
        Some(SettingValue::String(s)) if !s.is_empty() => Some(s.clone()),
        _ => None,
    }
}

/// Action suivie, d'après les réglages de la sauvegarde.
pub fn symbol(payload: &BackupPayload) -> Option<String> {
    setting(payload, "stock.symbol")
}

pub fn build<Tz: TimeZone>(
    payload: &BackupPayload,
    market: &Market,
    zone: &Tz,
    today: NaiveDate,
) -> Result<Dashboard, BackupError> {
    let portfolio = Portfolio::new(payload, zone);
    let splits = &portfolio.splits;
    let lines = &portfolio.lines;
    let share_eur = match (&market.quote, market.eur_per_usd) {
        (Some(q), Some(rate)) if rate > dec!(0) => Some(q.price * rate),
        _ => None,
    };
    let value = |shares: Decimal| share_eur.map(|p| money(shares * p));

    let all: Vec<&LotFacts> = portfolio.lots.iter().map(|l| &l.lot).collect();
    let breakdown = StatusBreakdown::compute(all.iter().copied(), lines, splits, today);
    let owned = breakdown.sellable + breakdown.holding;

    // Valeur au vesting des actions détenues dont le cours et le taux sont connus.
    let (mut vest_value, mut valued_shares) = (dec!(0), dec!(0));
    for lot in &all {
        if !positions::is_vested(lot, today) {
            continue;
        }
        let left = positions::remaining_current_quantity(lot, lines, splits, None).max(dec!(0));
        if let Some(per_share) = positions::vest_value_eur_per_current_share(lot, splits) {
            vest_value += left * per_share;
            valued_shares += left;
        }
    }

    // Ventes, avec leur montant brut en €.
    let gross = |sale: &tax_year::SaleFacts| {
        let shares: Decimal = sale.lines.iter().map(|l| l.raw_quantity).sum();
        sale.is_complete()
            .then(|| positions::gross_proceeds_eur(shares, sale.price_usd, sale.eur_per_usd))
    };
    let sold_eur: Decimal = portfolio.sales.iter().filter_map(gross).sum();

    let mut warnings = Vec::new();
    let years: BTreeSet<i32> = portfolio.sales.iter().map(|s| s.date.year()).collect();
    let mut sale_years = Vec::new();
    for year in years.into_iter().rev() {
        let preparation = tax_year::prepare(&portfolio.sales, year, splits);
        if !preparation.issues.is_empty() {
            warnings.push(match preparation.issues.len() {
                1 => format!("Ventes de {year} : 1 élément à compléter, exclu du calcul."),
                n => format!("Ventes de {year} : {n} éléments à compléter, exclus du calcul."),
            });
        }
        let rules = rules(payload, year);
        let result =
            tax_engine::compute(&preparation.shares, &household_of(payload, year)?, &rules);
        // Gain ou perte de change au rapatriement des dollars, hors impôt.
        let fx_gain: Decimal = payload
            .sales
            .iter()
            .filter(|s| s.sale_date.day(zone).year() == year)
            .filter_map(|s| {
                let rate = s.repatriation_eur_per_usd?.0;
                let (price, day_rate) = (s.price_usd.0, s.eur_per_usd.0);
                if rate <= dec!(0) || price <= dec!(0) || day_rate <= dec!(0) {
                    return None;
                }
                let shares: Decimal = s.lines.iter().map(|l| l.raw_quantity.0).sum();
                Some((shares * price - s.fees_usd.0) * (rate - day_rate))
            })
            .sum();
        let known = result.gross_proceeds > dec!(0);
        let mut sales: Vec<&tax_year::SaleFacts> = portfolio
            .sales
            .iter()
            .filter(|s| s.date.year() == year)
            .collect();
        sales.sort_by_key(|s| std::cmp::Reverse(s.date));
        sale_years.push(SaleYear {
            year,
            net_eur: known.then(|| money(result.net_proceeds() + fx_gain)),
            tax_eur: known.then(|| money(result.total_tax())),
            sales: sales
                .into_iter()
                .map(|s| SaleSummary {
                    date: s.date,
                    shares: quantity(s.lines.iter().map(|l| l.raw_quantity).sum()),
                    price_usd: (s.price_usd > dec!(0)).then(|| money(s.price_usd)),
                    gross_eur: gross(s).map(money),
                })
                .collect(),
        });
    }

    let mut grants: Vec<GrantSummary> = payload
        .grants
        .iter()
        .map(|grant| {
            let ids: BTreeSet<_> = grant.lots.iter().map(|l| l.uuid).collect();
            let lots = all.iter().copied().filter(|l| ids.contains(&l.id));
            let b = StatusBreakdown::compute(lots, lines, splits, today);
            GrantSummary {
                number: grant.grant_number.clone(),
                date: grant.grant_date.day(zone),
                value_eur: value(b.sellable + b.holding),
                sold: ratio(b.share(b.sold)),
                sellable: ratio(b.share(b.sellable)),
                holding: ratio(b.share(b.holding)),
                upcoming: ratio(b.share(b.upcoming)),
            }
        })
        .collect();
    grants.sort_by_key(|g| std::cmp::Reverse(g.date));

    let vests = vest_points(&all, splits, today);
    Ok(Dashboard {
        today,
        lots: payload.grants.iter().map(|g| g.lots.len()).sum(),
        symbol: symbol(payload),
        company: setting(payload, "stock.name"),
        price_usd: market.quote.as_ref().map(|q| money(q.price)),
        change_ratio: market
            .quote
            .as_ref()
            .and_then(Quote::change_ratio)
            .map(ratio),
        share_eur: share_eur.map(money),
        usd_per_eur: market
            .eur_per_usd
            .filter(|r| *r > dec!(0))
            .map(|r| round(dec!(1) / r, 4).to_string()),
        figures: Figures {
            total_eur: share_eur.map(|p| money(sold_eur + (owned + breakdown.upcoming) * p)),
            total_shares: quantity(breakdown.total()),
            sold_eur: money(sold_eur),
            sold_shares: quantity(breakdown.sold),
            owned_eur: value(owned),
            owned_shares: quantity(owned),
            since_vest_ratio: share_eur
                .filter(|_| vest_value > dec!(0))
                .map(|p| ratio((valued_shares * p - vest_value) / vest_value)),
            sellable_eur: value(breakdown.sellable),
            sellable_shares: quantity(breakdown.sellable),
            holding_eur: value(breakdown.holding),
            holding_shares: quantity(breakdown.holding),
            upcoming_eur: value(breakdown.upcoming),
            upcoming_shares: quantity(breakdown.upcoming),
        },
        grants,
        sale_years,
        timeline: timeline(&portfolio, share_eur, today),
        history: market
            .history
            .iter()
            .map(|p| ChartPoint {
                date: p.date,
                close: money(p.close),
            })
            .collect(),
        vests,
        warnings,
    })
}

fn vest_points(
    lots: &[&LotFacts],
    splits: &[crate::splits::SplitEvent],
    today: NaiveDate,
) -> Vec<ChartPoint> {
    let mut points: BTreeMap<NaiveDate, Decimal> = BTreeMap::new();
    for lot in lots.iter().filter(|l| l.vest_date <= today) {
        if let Some(price) = positions::vest_price_usd_per_current_share(lot, splits) {
            points.insert(lot.vest_date, price);
        }
    }
    points
        .into_iter()
        .map(|(date, close)| ChartPoint {
            date,
            close: money(close),
        })
        .collect()
}

/// Vestings, passages en cessible et ventes, du plus ancien au plus récent.
/// Les événements de même nature tombant le même jour sont regroupés.
fn timeline(
    portfolio: &Portfolio,
    share_eur: Option<Decimal>,
    today: NaiveDate,
) -> Vec<TimelineEvent> {
    #[derive(Default)]
    struct Group {
        shares: Decimal,
        grants: BTreeSet<String>,
        value: Option<Decimal>,
        locked: bool,
    }
    let splits = &portfolio.splits;
    let mut groups: BTreeMap<(NaiveDate, EventKind), Group> = BTreeMap::new();
    for item in &portfolio.lots {
        let lot = &item.lot;
        let shares = positions::current_quantity(lot, splits);
        let sellable = positions::sellable_date(lot);
        let group = groups.entry((lot.vest_date, EventKind::Vest)).or_default();
        group.shares += shares;
        group.grants.insert(item.grant_label.clone());
        group.locked |= sellable > lot.vest_date && sellable > today;
        // La fin de la conservation n'est annoncée que si elle est à venir et distincte du vesting.
        if sellable > today && sellable > lot.vest_date {
            let left = positions::remaining_current_quantity(lot, &portfolio.lines, splits, None)
                .max(dec!(0));
            if left > dec!(0) {
                let group = groups
                    .entry((sellable, EventKind::BecomesSellable))
                    .or_default();
                group.shares += left;
                group.grants.insert(item.grant_label.clone());
            }
        }
    }
    for sale in &portfolio.sales {
        let group = groups.entry((sale.date, EventKind::Sale)).or_default();
        let shares: Decimal = sale.lines.iter().map(|l| l.raw_quantity).sum();
        group.shares += shares * crate::splits::factor(sale.date, splits);
        if sale.is_complete() {
            *group.value.get_or_insert(dec!(0)) +=
                positions::gross_proceeds_eur(shares, sale.price_usd, sale.eur_per_usd);
        }
    }
    groups
        .into_iter()
        .map(|((date, kind), g)| {
            let value = match kind {
                EventKind::Sale => g.value,
                _ => share_eur.map(|p| g.shares * p),
            };
            TimelineEvent {
                date,
                kind,
                shares: quantity(g.shares),
                grants: g.grants.into_iter().filter(|n| !n.is_empty()).collect(),
                value_eur: value.map(money),
                locked: g.locked,
            }
        })
        .collect()
}
