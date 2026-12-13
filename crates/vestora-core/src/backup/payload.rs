//! Contenu d'une sauvegarde. Les noms des champs sont ceux de `BackupPayload.swift`.
//! Les champs facultatifs vides sont omis, comme le fait Swift.

use super::json::{AppleDate, Base64, ExactDecimal};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use uuid::Uuid;

pub const CURRENT_VERSION: i64 = 1;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupPayload {
    pub format_version: i64,
    pub created_at: AppleDate,
    pub app_version: String,
    pub grants: Vec<GrantRecord>,
    pub sales: Vec<SaleRecord>,
    pub corporate_actions: Vec<CorporateActionRecord>,
    pub tax_profiles: Vec<TaxProfileRecord>,
    pub tax_parameters: Vec<TaxParametersRecord>,
    pub settings: BTreeMap<String, SettingValue>,
}

impl BackupPayload {
    /// Portefeuille vide, pour commencer sans sauvegarde à importer.
    pub fn empty(app_version: &str) -> Self {
        BackupPayload {
            format_version: CURRENT_VERSION,
            created_at: AppleDate(0.0),
            app_version: app_version.to_string(),
            grants: Vec::new(),
            sales: Vec::new(),
            corporate_actions: Vec::new(),
            tax_profiles: Vec::new(),
            tax_parameters: Vec::new(),
            settings: BTreeMap::new(),
        }
    }
}

/// Réglage de l'app : `{"bool": true}`, `{"int": 5}` ou `{"string": "dark"}`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SettingValue {
    Bool(bool),
    Int(i64),
    String(String),
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GrantRecord {
    pub uuid: Uuid,
    /// Vide pour une archive 0.1.0, qui rangeait ce numéro sous un autre nom.
    #[serde(default)]
    pub grant_number: String,
    pub grant_date: AppleDate,
    pub shares_granted: ExactDecimal,
    pub note: String,
    pub lots: Vec<LotRecord>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LotRecord {
    pub uuid: Uuid,
    pub vest_date: AppleDate,
    pub raw_quantity: ExactDecimal,
    #[serde(rename = "fmvUSD", skip_serializing_if = "Option::is_none")]
    pub fmv_usd: Option<ExactDecimal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub eur_per_usd: Option<ExactDecimal>,
    pub fx_source: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleRecord {
    pub uuid: Uuid,
    pub sale_date: AppleDate,
    #[serde(rename = "priceUSD")]
    pub price_usd: ExactDecimal,
    pub eur_per_usd: ExactDecimal,
    pub fx_source: String,
    #[serde(rename = "feesUSD")]
    pub fees_usd: ExactDecimal,
    #[serde(rename = "otherFeesEUR")]
    pub other_fees_eur: ExactDecimal,
    pub note: String,
    /// Absent des archives 0.1.0.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub broker: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repatriation_eur_per_usd: Option<ExactDecimal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repatriation_date: Option<AppleDate>,
    pub lines: Vec<SaleLineRecord>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SaleLineRecord {
    pub uuid: Uuid,
    pub raw_quantity: ExactDecimal,
    /// Lot d'origine ; vide si le lot a été supprimé.
    #[serde(rename = "lotUUID", skip_serializing_if = "Option::is_none")]
    pub lot_uuid: Option<Uuid>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CorporateActionRecord {
    pub uuid: Uuid,
    pub date: AppleDate,
    pub ratio: ExactDecimal,
    pub note: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TaxProfileRecord {
    pub year: i32,
    pub net_taxable_income: ExactDecimal,
    pub parts: ExactDecimal,
    pub is_couple: bool,
    pub carried_losses: ExactDecimal,
    pub tax_reductions: ExactDecimal,
    pub tax_credits: ExactDecimal,
    pub withholding_paid: ExactDecimal,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prior_income1: Option<ExactDecimal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prior_income2: Option<ExactDecimal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prior_income3: Option<ExactDecimal>,
    /// Cases de la déclaration (JSON).
    pub boxes_data: Base64,
    pub children: i64,
    pub advance_received: ExactDecimal,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prior_reference_income1: Option<ExactDecimal>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prior_reference_income2: Option<ExactDecimal>,
    /// Avis d'imposition (JSON).
    pub notice_data: Base64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TaxParametersRecord {
    pub year: i32,
    /// Paramètres fiscaux modifiés (JSON).
    pub rules_data: Base64,
    pub updated_at: AppleDate,
}
