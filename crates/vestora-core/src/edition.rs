//! Saisie : attributions, lots et ventes. Chaque changement est appliqué au contenu de la sauvegarde,
//! qui est le fichier de données de l'application. Mêmes règles que les formulaires de l'app Swift.

use crate::amount::round;
use crate::backup::json::{AppleDate, ExactDecimal};
use crate::backup::payload::{BackupPayload, GrantRecord, LotRecord, SaleLineRecord, SaleRecord};
use crate::backup::portfolio::Portfolio;
use crate::positions::{self, SaleIssue};
use crate::vesting;
use chrono::{NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use uuid::Uuid;

/// Origine « saisie à la main » d'un cours ou d'un taux.
const MANUAL: &str = "manual";

#[derive(Clone, Debug, Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum Change {
    /// `id` vide : nouvelle attribution.
    SaveGrant {
        id: Option<Uuid>,
        date: NaiveDate,
        number: String,
        shares: Decimal,
        note: String,
    },
    DeleteGrant {
        id: Uuid,
    },
    /// Cours et taux vides ensemble pour un vesting à venir.
    SaveLot {
        grant_id: Uuid,
        id: Option<Uuid>,
        date: NaiveDate,
        quantity: Decimal,
        fmv_usd: Option<Decimal>,
        eur_per_usd: Option<Decimal>,
    },
    DeleteLot {
        id: Uuid,
    },
    /// Premier vesting renforcé puis vestings trimestriels ; les dates déjà saisies sont gardées.
    AddSchedule {
        grant_id: Uuid,
        total: Decimal,
        first_date: NaiveDate,
        first_percent: Decimal,
        quarters: u32,
    },
    /// Cours et taux du relevé, pour tous les lots d'une date.
    VestEntry {
        date: NaiveDate,
        /// Cours par action, ou bien montant et quantité d'une ligne du relevé.
        fmv_usd: Option<Decimal>,
        amount_usd: Option<Decimal>,
        quantity: Option<Decimal>,
        eur_per_usd: Decimal,
        /// Taux repris tel quel de la BCE.
        from_ecb: bool,
    },
    SaveSale {
        id: Option<Uuid>,
        date: NaiveDate,
        price_usd: Decimal,
        eur_per_usd: Decimal,
        fees_usd: Decimal,
        other_fees_eur: Decimal,
        note: String,
        broker: String,
        repatriation_rate: Option<Decimal>,
        repatriation_date: Option<NaiveDate>,
        /// Quantité vendue par lot.
        quantities: HashMap<Uuid, Decimal>,
    },
    DeleteSale {
        id: Uuid,
    },
}

const UNKNOWN: &str = "Cet élément n'existe plus.";

fn sold_lots(payload: &BackupPayload) -> HashSet<Uuid> {
    payload
        .sales
        .iter()
        .flat_map(|s| s.lines.iter().filter_map(|l| l.lot_uuid))
        .collect()
}

/// La date d'origine est gardée tant que le jour ne change pas.
pub(crate) fn date_for<Tz: TimeZone>(
    old: Option<AppleDate>,
    day: NaiveDate,
    zone: &Tz,
) -> AppleDate {
    match old {
        Some(date) if date.day(zone) == day => date,
        _ => AppleDate::noon(day, zone),
    }
}

/// Applique un changement ; en cas de refus, le contenu n'est pas modifié.
pub fn apply<Tz: TimeZone>(
    payload: &mut BackupPayload,
    change: Change,
    zone: &Tz,
) -> Result<(), String> {
    match change {
        Change::SaveGrant {
            id,
            date,
            number,
            shares,
            note,
        } => {
            if shares <= dec!(0) {
                return Err("Indique le nombre d'actions attribuées.".into());
            }
            let number = number.trim().to_string();
            match id {
                Some(id) => {
                    let grant = payload
                        .grants
                        .iter_mut()
                        .find(|g| g.uuid == id)
                        .ok_or(UNKNOWN)?;
                    grant.grant_date = date_for(Some(grant.grant_date), date, zone);
                    grant.grant_number = number;
                    grant.shares_granted = ExactDecimal(shares);
                    grant.note = note;
                }
                None => payload.grants.push(GrantRecord {
                    uuid: Uuid::new_v4(),
                    grant_number: number,
                    grant_date: date_for(None, date, zone),
                    shares_granted: ExactDecimal(shares),
                    note,
                    lots: Vec::new(),
                }),
            }
        }
        Change::DeleteGrant { id } => {
            let sold = sold_lots(payload);
            let grant = payload
                .grants
                .iter()
                .find(|g| g.uuid == id)
                .ok_or(UNKNOWN)?;
            if grant.lots.iter().any(|l| sold.contains(&l.uuid)) {
                return Err(
                    "Des actions de cette attribution ont été vendues : supprime d'abord ces ventes."
                        .into(),
                );
            }
            payload.grants.retain(|g| g.uuid != id);
        }
        Change::SaveLot {
            grant_id,
            id,
            date,
            quantity,
            fmv_usd,
            eur_per_usd,
        } => {
            if quantity <= dec!(0) {
                return Err("Indique la quantité acquise.".into());
            }
            match (fmv_usd, eur_per_usd) {
                (None, None) => {}
                (Some(fmv), Some(rate)) if fmv > dec!(0) && rate > dec!(0) => {}
                _ => return Err("Saisis le cours et le taux ensemble, ou aucun des deux.".into()),
            }
            let grant = payload
                .grants
                .iter_mut()
                .find(|g| g.uuid == grant_id)
                .ok_or(UNKNOWN)?;
            let index = match id {
                Some(id) => grant
                    .lots
                    .iter()
                    .position(|l| l.uuid == id)
                    .ok_or(UNKNOWN)?,
                None => {
                    grant.lots.push(LotRecord {
                        uuid: Uuid::new_v4(),
                        vest_date: date_for(None, date, zone),
                        raw_quantity: ExactDecimal(quantity),
                        fmv_usd: None,
                        eur_per_usd: None,
                        fx_source: MANUAL.into(),
                    });
                    grant.lots.len() - 1
                }
            };
            let lot = &mut grant.lots[index];
            lot.vest_date = date_for(Some(lot.vest_date), date, zone);
            lot.raw_quantity = ExactDecimal(quantity);
            set_values(lot, fmv_usd, eur_per_usd);
        }
        Change::DeleteLot { id } => {
            if sold_lots(payload).contains(&id) {
                return Err("Ce lot a été vendu en partie : supprime d'abord la vente.".into());
            }
            for grant in &mut payload.grants {
                grant.lots.retain(|l| l.uuid != id);
            }
        }
        Change::AddSchedule {
            grant_id,
            total,
            first_date,
            first_percent,
            quarters,
        } => {
            let grant = payload
                .grants
                .iter_mut()
                .find(|g| g.uuid == grant_id)
                .ok_or(UNKNOWN)?;
            let existing: HashSet<NaiveDate> =
                grant.lots.iter().map(|l| l.vest_date.day(zone)).collect();
            let entries: Vec<_> = vesting::make(
                total,
                first_date,
                first_percent / dec!(100),
                quarters.min(40),
            )
            .into_iter()
            .filter(|e| !existing.contains(&e.date))
            .collect();
            if entries.is_empty() {
                return Err("Aucun vesting à ajouter.".into());
            }
            grant.lots.extend(entries.into_iter().map(|e| LotRecord {
                uuid: Uuid::new_v4(),
                vest_date: date_for(None, e.date, zone),
                raw_quantity: ExactDecimal(e.quantity),
                fmv_usd: None,
                eur_per_usd: None,
                fx_source: MANUAL.into(),
            }));
        }
        Change::VestEntry {
            date,
            fmv_usd,
            amount_usd,
            quantity,
            eur_per_usd,
            from_ecb,
        } => {
            let price = fmv_usd.or_else(|| match (amount_usd, quantity) {
                (Some(amount), Some(quantity)) if amount > dec!(0) && quantity > dec!(0) => {
                    Some(round(amount / quantity, 4))
                }
                _ => None,
            });
            let price = price
                .filter(|p| *p > dec!(0) && eur_per_usd > dec!(0))
                .ok_or("Indique le cours et le taux.")?;
            let mut found = false;
            for lot in payload.grants.iter_mut().flat_map(|g| &mut g.lots) {
                if lot.vest_date.day(zone) == date {
                    set_values(lot, Some(price), Some(eur_per_usd));
                    lot.fx_source = if from_ecb { "ecb" } else { MANUAL }.into();
                    found = true;
                }
            }
            if !found {
                return Err("Aucun lot à cette date.".into());
            }
        }
        Change::SaveSale {
            id,
            date,
            price_usd,
            eur_per_usd,
            fees_usd,
            other_fees_eur,
            note,
            broker,
            repatriation_rate,
            repatriation_date,
            quantities,
        } => {
            let portfolio = Portfolio::new(payload, zone);
            let lots: Vec<_> = portfolio.lots.iter().map(|l| l.lot.clone()).collect();
            let issues = positions::validate_sale(
                date,
                price_usd,
                eur_per_usd,
                &quantities,
                &lots,
                &portfolio.lines,
                &portfolio.splits,
                id,
            );
            if !issues.is_empty() {
                let mut messages: Vec<String> = issues.iter().map(message).collect();
                messages.sort();
                messages.dedup();
                return Err(messages.join(" "));
            }
            if fees_usd < dec!(0) || other_fees_eur < dec!(0) {
                return Err("Les frais ne peuvent pas être négatifs.".into());
            }
            let old = match id {
                Some(id) => Some(
                    payload
                        .sales
                        .iter()
                        .position(|s| s.uuid == id)
                        .ok_or(UNKNOWN)?,
                ),
                None => None,
            };
            let previous = old.map(|i| &payload.sales[i]);
            let rate = repatriation_rate.filter(|r| *r > dec!(0));
            let mut used: Vec<_> = quantities
                .into_iter()
                .filter(|(_, q)| *q > dec!(0))
                .collect();
            used.sort_by_key(|(id, _)| *id);
            let record = SaleRecord {
                uuid: id.unwrap_or_else(Uuid::new_v4),
                sale_date: date_for(previous.map(|s| s.sale_date), date, zone),
                price_usd: ExactDecimal(price_usd),
                eur_per_usd: ExactDecimal(eur_per_usd),
                fx_source: MANUAL.into(),
                fees_usd: ExactDecimal(fees_usd),
                other_fees_eur: ExactDecimal(other_fees_eur),
                note,
                broker: Some(broker.trim().to_string()),
                repatriation_eur_per_usd: rate.map(ExactDecimal),
                repatriation_date: rate.map(|_| {
                    date_for(
                        previous.and_then(|s| s.repatriation_date),
                        repatriation_date.unwrap_or(date),
                        zone,
                    )
                }),
                lines: used
                    .into_iter()
                    .map(|(lot, quantity)| SaleLineRecord {
                        uuid: Uuid::new_v4(),
                        raw_quantity: ExactDecimal(quantity),
                        lot_uuid: Some(lot),
                    })
                    .collect(),
            };
            match old {
                Some(index) => payload.sales[index] = record,
                None => payload.sales.push(record),
            }
        }
        Change::DeleteSale { id } => payload.sales.retain(|s| s.uuid != id),
    }
    Ok(())
}

fn set_values(lot: &mut LotRecord, fmv_usd: Option<Decimal>, eur_per_usd: Option<Decimal>) {
    let same = lot.fmv_usd.map(|v| v.0) == fmv_usd && lot.eur_per_usd.map(|v| v.0) == eur_per_usd;
    if !same {
        lot.fx_source = MANUAL.into();
    }
    lot.fmv_usd = fmv_usd.map(ExactDecimal);
    lot.eur_per_usd = eur_per_usd.map(ExactDecimal);
}

fn message(issue: &SaleIssue) -> String {
    match issue {
        SaleIssue::NoLines => "Indique les lots vendus.".into(),
        SaleIssue::InvalidPrice => "Indique le cours de vente.".into(),
        SaleIssue::InvalidRate => "Indique le taux de change.".into(),
        SaleIssue::NonPositiveQuantity { .. } => "Une quantité est négative.".into(),
        SaleIssue::LotNotVested { .. } => "Un lot n'est pas encore acquis à cette date.".into(),
        SaleIssue::LotNotYetSellable { sellable_from, .. } => format!(
            "Un lot n'est cessible qu'à partir du {}.",
            sellable_from.format("%d/%m/%Y")
        ),
        SaleIssue::MissingVestData { .. } => {
            "Un lot n'a pas de cours ou de taux au vesting : complète-le d'abord.".into()
        }
        SaleIssue::ExceedsRemaining { available, .. } => format!(
            "Une quantité dépasse les {} actions restantes du lot.",
            available.normalize()
        ),
    }
}
