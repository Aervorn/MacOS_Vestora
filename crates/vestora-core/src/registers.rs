//! Contenu des écrans Lots et Ventes.

use crate::amount::round;
use crate::backup::payload::BackupPayload;
use crate::backup::portfolio::Portfolio;
use crate::positions::{self, LotFacts};
use crate::status::StatusBreakdown;
use chrono::{NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Serialize;
use std::collections::{HashMap, HashSet};
use uuid::Uuid;

#[derive(Clone, Debug, Serialize)]
pub struct Registers {
    /// De la plus récente à la plus ancienne.
    pub grants: Vec<GrantRow>,
    pub sales: Vec<SaleRow>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GrantRow {
    pub id: Uuid,
    pub date: NaiveDate,
    pub number: String,
    pub shares: String,
    pub note: String,
    /// Total des lots, à comparer au nombre d'actions attribuées.
    pub lots_total: String,
    pub mismatch: bool,
    pub has_sales: bool,
    /// Vide pour une attribution sans lot.
    pub breakdown: Option<Breakdown>,
    pub lots: Vec<LotRow>,
}

/// Répartition d'une attribution par statut, en actions d'aujourd'hui.
#[derive(Clone, Debug, Serialize)]
pub struct Breakdown {
    /// Statut majoritaire, qui donne la teinte de l'attribution.
    pub dominant: &'static str,
    /// Statuts non vides seulement.
    pub parts: Vec<Part>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Part {
    pub status: &'static str,
    pub shares: String,
    pub ratio: String,
    /// Valeur actuelle brute en € ; vide sans cours, et pour les actions vendues.
    pub value_eur: Option<String>,
}

fn breakdown(b: StatusBreakdown, share_eur: Option<Decimal>) -> Option<Breakdown> {
    if b.total() <= dec!(0) {
        return None;
    }
    let parts: Vec<(&str, Decimal)> = [
        ("sold", b.sold),
        ("sellable", b.sellable),
        ("holding", b.holding),
        ("upcoming", b.upcoming),
    ]
    .into_iter()
    .filter(|(_, q)| *q > dec!(0))
    .collect();
    let mut dominant = parts[0];
    for part in &parts {
        if part.1 > dominant.1 {
            dominant = *part;
        }
    }
    Some(Breakdown {
        dominant: dominant.0,
        parts: parts
            .into_iter()
            .map(|(status, q)| Part {
                status,
                shares: number(q),
                ratio: number(round(b.share(q), 4)),
                value_eur: share_eur.filter(|_| status != "sold").map(|p| money(q * p)),
            })
            .collect(),
    })
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LotRow {
    pub id: Uuid,
    pub date: NaiveDate,
    pub quantity: String,
    /// Quantité en actions d'aujourd'hui, si un split la change.
    pub current_quantity: Option<String>,
    /// Vide pour un vesting à venir.
    pub remaining: Option<String>,
    pub fmv_usd: Option<String>,
    pub eur_per_usd: Option<String>,
    /// Valeur au vesting en €, par action.
    pub share_value_eur: Option<String>,
    /// Actions restantes à leur valeur au vesting : base du gain d'acquisition.
    pub remaining_value_eur: Option<String>,
    /// « sold », « upcoming », « holding » ou « sellable ».
    pub status: &'static str,
    pub sellable_from: NaiveDate,
    pub has_sales: bool,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleRow {
    pub id: Uuid,
    pub date: NaiveDate,
    pub price_usd: String,
    pub eur_per_usd: String,
    pub fees_usd: String,
    pub other_fees_eur: String,
    pub note: String,
    pub broker: String,
    pub repatriation_rate: Option<String>,
    pub repatriation_date: Option<NaiveDate>,
    pub quantity: String,
    /// Vides tant que le cours ou le taux manque.
    pub gross_eur: Option<String>,
    pub fx_gain_eur: Option<String>,
    /// Lots vendus regroupés par attribution, de la plus ancienne à la plus récente.
    pub parts: Vec<SalePart>,
    pub lines: Vec<SaleLineRow>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleLineRow {
    pub lot_id: Uuid,
    pub vest_date: NaiveDate,
    pub grant: String,
    pub quantity: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct SalePart {
    pub number: String,
    pub date: NaiveDate,
    pub quantity: String,
    pub lots: usize,
}

/// Lot proposé dans le formulaire de vente.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Candidate {
    pub lot_id: Uuid,
    pub vest_date: NaiveDate,
    pub grant: String,
    pub available: String,
    pub missing_data: bool,
}

fn money(value: Decimal) -> String {
    format!("{:.2}", round(value, 2))
}

/// Valeur telle que saisie, sans zéros inutiles.
fn number(value: Decimal) -> String {
    value.normalize().to_string()
}

/// `share_eur` : valeur actuelle d'une action en €, si le cours et le taux sont connus.
pub fn build<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    today: NaiveDate,
    share_eur: Option<Decimal>,
) -> Registers {
    let portfolio = Portfolio::new(payload, zone);
    let (lines, splits) = (&portfolio.lines, &portfolio.splits);
    let facts: HashMap<Uuid, &LotFacts> =
        portfolio.lots.iter().map(|l| (l.lot.id, &l.lot)).collect();
    let sold: HashSet<Uuid> = lines.iter().map(|l| l.lot_id).collect();

    let mut grants: Vec<GrantRow> = payload
        .grants
        .iter()
        .map(|grant| {
            let mut lots: Vec<LotRow> = grant
                .lots
                .iter()
                .filter_map(|record| facts.get(&record.uuid))
                .map(|lot| {
                    let remaining = positions::remaining_current_quantity(lot, lines, splits, None);
                    let split =
                        StatusBreakdown::compute(std::iter::once(*lot), lines, splits, today);
                    let vested = positions::is_vested(lot, today);
                    let status = if !vested {
                        "upcoming"
                    } else if remaining <= dec!(0) {
                        "sold"
                    } else if split.holding > dec!(0) {
                        "holding"
                    } else {
                        "sellable"
                    };
                    let current = positions::current_quantity(lot, splits);
                    let share = positions::vest_value_eur_per_current_share(lot, splits);
                    LotRow {
                        id: lot.id,
                        date: lot.vest_date,
                        quantity: number(lot.raw_quantity),
                        current_quantity: (current != lot.raw_quantity).then(|| number(current)),
                        remaining: vested.then(|| number(remaining.max(dec!(0)))),
                        fmv_usd: lot.fmv_usd.map(number),
                        eur_per_usd: lot.eur_per_usd.map(number),
                        share_value_eur: share.map(money),
                        remaining_value_eur: share
                            .filter(|_| vested && remaining > dec!(0))
                            .map(|v| money(v * remaining)),
                        status,
                        sellable_from: positions::sellable_date(lot),
                        has_sales: sold.contains(&lot.id),
                    }
                })
                .collect();
            lots.sort_by_key(|l| l.date);
            let total: Decimal = grant.lots.iter().map(|l| l.raw_quantity.0).sum();
            GrantRow {
                id: grant.uuid,
                date: grant.grant_date.day(zone),
                number: grant.grant_number.clone(),
                shares: number(grant.shares_granted.0),
                note: grant.note.clone(),
                lots_total: number(total),
                mismatch: !grant.lots.is_empty() && total != grant.shares_granted.0,
                has_sales: lots.iter().any(|l| l.has_sales),
                breakdown: breakdown(
                    StatusBreakdown::compute(
                        grant
                            .lots
                            .iter()
                            .filter_map(|r| facts.get(&r.uuid).copied()),
                        lines,
                        splits,
                        today,
                    ),
                    share_eur,
                ),
                lots,
            }
        })
        .collect();
    grants.sort_by(|a, b| b.date.cmp(&a.date).then_with(|| a.number.cmp(&b.number)));

    let labels: HashMap<Uuid, &str> = portfolio
        .lots
        .iter()
        .map(|l| (l.lot.id, l.grant_label.as_str()))
        .collect();
    let mut sales: Vec<SaleRow> = payload
        .sales
        .iter()
        .map(|sale| {
            let quantity: Decimal = sale.lines.iter().map(|l| l.raw_quantity.0).sum();
            let (price, rate, fees) = (sale.price_usd.0, sale.eur_per_usd.0, sale.fees_usd.0);
            let complete = price > dec!(0) && rate > dec!(0);
            let repatriation = sale.repatriation_eur_per_usd.map(|v| v.0);
            let mut sold_lines: Vec<SaleLineRow> = sale
                .lines
                .iter()
                .filter_map(|line| {
                    let lot = facts.get(&line.lot_uuid?)?;
                    Some(SaleLineRow {
                        lot_id: lot.id,
                        vest_date: lot.vest_date,
                        grant: labels.get(&lot.id).copied().unwrap_or_default().into(),
                        quantity: number(line.raw_quantity.0),
                    })
                })
                .collect();
            sold_lines.sort_by_key(|l| l.vest_date);
            let mut parts: Vec<SalePart> = payload
                .grants
                .iter()
                .filter_map(|grant| {
                    let used: Vec<_> = sale
                        .lines
                        .iter()
                        .filter(|line| grant.lots.iter().any(|l| Some(l.uuid) == line.lot_uuid))
                        .collect();
                    (!used.is_empty()).then(|| SalePart {
                        number: grant.grant_number.clone(),
                        date: grant.grant_date.day(zone),
                        quantity: number(used.iter().map(|l| l.raw_quantity.0).sum()),
                        lots: used.len(),
                    })
                })
                .collect();
            parts.sort_by_key(|p| p.date);
            SaleRow {
                id: sale.uuid,
                date: sale.sale_date.day(zone),
                price_usd: number(price),
                eur_per_usd: number(rate),
                fees_usd: number(fees),
                other_fees_eur: number(sale.other_fees_eur.0),
                note: sale.note.clone(),
                broker: sale.broker.clone().unwrap_or_default(),
                repatriation_rate: repatriation.map(number),
                repatriation_date: sale.repatriation_date.map(|d| d.day(zone)),
                quantity: number(quantity),
                gross_eur: complete
                    .then(|| money(positions::gross_proceeds_eur(quantity, price, rate))),
                fx_gain_eur: repatriation
                    .filter(|r| complete && *r > dec!(0))
                    .map(|r| money((quantity * price - fees) * (r - rate))),
                parts,
                lines: sold_lines,
            }
        })
        .collect();
    sales.sort_by_key(|s| std::cmp::Reverse(s.date));
    Registers { grants, sales }
}

/// Lots cessibles et non épuisés à la date de vente, plus ceux déjà renseignés dans la vente modifiée.
pub fn candidates<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    date: NaiveDate,
    editing: Option<Uuid>,
) -> Vec<Candidate> {
    let portfolio = Portfolio::new(payload, zone);
    let (lines, splits) = (&portfolio.lines, &portfolio.splits);
    let mut result: Vec<Candidate> = portfolio
        .lots
        .iter()
        .filter_map(|item| {
            let lot = &item.lot;
            let available = positions::remaining_quantity(lot, date, lines, splits, editing);
            let in_sale = editing.is_some()
                && lines
                    .iter()
                    .any(|l| Some(l.sale_id) == editing && l.lot_id == lot.id);
            let offered = positions::is_vested(lot, date)
                && positions::is_sellable(lot, date)
                && available > dec!(0);
            (offered || in_sale).then(|| Candidate {
                lot_id: lot.id,
                vest_date: lot.vest_date,
                grant: item.grant_label.clone(),
                available: number(available.max(dec!(0))),
                missing_data: positions::vest_value_eur_per_current_share(lot, splits).is_none(),
            })
        })
        .collect();
    result.sort_by_key(|c| c.vest_date);
    result
}

/// Répartition d'une quantité sur les lots, du plus ancien au plus récent.
pub fn allocate<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    total: Decimal,
    date: NaiveDate,
    editing: Option<Uuid>,
) -> HashMap<Uuid, String> {
    let portfolio = Portfolio::new(payload, zone);
    let lots: Vec<_> = portfolio.lots.iter().map(|l| l.lot.clone()).collect();
    positions::allocate_oldest_first(
        total,
        date,
        &lots,
        &portfolio.lines,
        &portfolio.splits,
        editing,
    )
    .into_iter()
    .map(|(id, q)| (id, number(q)))
    .collect()
}
