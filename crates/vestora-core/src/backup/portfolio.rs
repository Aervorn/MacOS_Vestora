//! Passage du contenu d'une sauvegarde aux données de calcul.

use super::payload::BackupPayload;
use super::{rules_json, BackupError};
use crate::positions::{LotFacts, SaleLineFacts};
use crate::rules::{Household, TaxRules};
use crate::simulator::PortfolioLot;
use crate::splits::SplitEvent;
use crate::tax_year::{SaleFacts, SaleFactsLine};
use crate::{fiscal, household};
use chrono::TimeZone;
use std::collections::HashMap;

/// Tout ce dont les calculs ont besoin, avec des jours calendaires.
#[derive(Clone, Debug, Default)]
pub struct Portfolio {
    pub lots: Vec<PortfolioLot>,
    pub sales: Vec<SaleFacts>,
    pub lines: Vec<SaleLineFacts>,
    pub splits: Vec<SplitEvent>,
}

impl Portfolio {
    pub fn new<Tz: TimeZone>(payload: &BackupPayload, zone: &Tz) -> Self {
        let mut portfolio = Portfolio::default();
        let mut by_id: HashMap<uuid::Uuid, LotFacts> = HashMap::new();
        for grant in &payload.grants {
            for record in &grant.lots {
                let lot = LotFacts {
                    id: record.uuid,
                    grant_date: Some(grant.grant_date.day(zone)),
                    vest_date: record.vest_date.day(zone),
                    raw_quantity: record.raw_quantity.0,
                    fmv_usd: record.fmv_usd.map(|d| d.0),
                    eur_per_usd: record.eur_per_usd.map(|d| d.0),
                };
                by_id.insert(lot.id, lot.clone());
                portfolio.lots.push(PortfolioLot {
                    lot,
                    grant_label: grant.grant_number.clone(),
                });
            }
        }
        for sale in &payload.sales {
            let date = sale.sale_date.day(zone);
            let mut lines = Vec::new();
            for line in &sale.lines {
                // Une ligne dont le lot a été supprimé est ignorée, comme dans l'app Swift.
                let Some(lot) = line.lot_uuid.and_then(|id| by_id.get(&id)) else {
                    continue;
                };
                lines.push(SaleFactsLine {
                    lot: lot.clone(),
                    raw_quantity: line.raw_quantity.0,
                });
                portfolio.lines.push(SaleLineFacts {
                    sale_id: sale.uuid,
                    lot_id: lot.id,
                    sale_date: date,
                    raw_quantity: line.raw_quantity.0,
                });
            }
            portfolio.sales.push(SaleFacts {
                id: sale.uuid,
                date,
                price_usd: sale.price_usd.0,
                eur_per_usd: sale.eur_per_usd.0,
                fees_usd: sale.fees_usd.0,
                other_fees_eur: sale.other_fees_eur.0,
                lines,
            });
        }
        portfolio.splits = payload
            .corporate_actions
            .iter()
            .map(|a| SplitEvent {
                date: a.date.day(zone),
                ratio: a.ratio.0,
            })
            .collect();
        portfolio
    }
}

/// Paramètres de l'année : ceux enregistrés, sinon les valeurs par défaut.
pub fn rules(payload: &BackupPayload, year: i32) -> TaxRules {
    payload
        .tax_parameters
        .iter()
        .find(|p| p.year == year)
        .map_or_else(
            || TaxRules::defaults(year),
            |p| rules_json::read(&p.rules_data.0, year),
        )
}

/// Foyer de l'année, le même que dans l'écran Fiscalité : fiche enregistrée, sinon foyer de l'année
/// précédente, avec les revenus fiscaux de référence des avis importés.
pub fn household_of(payload: &BackupPayload, year: i32) -> Result<Household, BackupError> {
    household::from_profile(&fiscal::profile(payload, year), &rules(payload, year))
}
