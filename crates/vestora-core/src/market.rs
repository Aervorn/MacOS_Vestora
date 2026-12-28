//! Lecture des réponses de Twelve Data et de Frankfurter. Aucun accès au réseau ici.

use crate::verification::{Bar, Prices};
use chrono::NaiveDate;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};
use std::str::FromStr;

#[derive(Debug, PartialEq, thiserror::Error)]
pub enum MarketError {
    #[error("Réponse illisible.")]
    InvalidResponse,
    #[error("{0}")]
    Api(String),
}

/// Dernier cours d'un instrument (action : $ par action ; EUR/USD : $ pour 1 €).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Quote {
    pub price: Decimal,
    pub previous_close: Option<Decimal>,
    /// D'après la source, au moment de la lecture.
    #[serde(default)]
    pub market_open: Option<bool>,
}

impl Quote {
    /// Variation sur la séance précédente.
    pub fn change_ratio(&self) -> Option<Decimal> {
        let previous = self.previous_close.filter(|p| *p > dec!(0))?;
        Some((self.price - previous) / previous)
    }
}

/// Clôture d'une séance.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PricePoint {
    pub date: NaiveDate,
    pub close: Decimal,
}

/// Erreur renvoyée par Twelve Data. Ses messages sont en anglais : les cas courants sont traduits
/// d'après leur code.
fn api_error(
    status: Option<&str>,
    code: Option<i64>,
    message: Option<String>,
) -> Result<(), MarketError> {
    if status != Some("error") {
        return Ok(());
    }
    let text = match code {
        Some(401) => "clé refusée. Vérifie-la dans les Réglages.".into(),
        Some(403) => "cette donnée n'est pas comprise dans ton abonnement.".into(),
        Some(404) => "action introuvable. Vérifie son symbole dans les Réglages.".into(),
        Some(429) => {
            "limite de lectures atteinte (par minute ou par jour). Réessaie un peu plus tard."
                .into()
        }
        Some(500..=599) => "le service a un problème en ce moment.".into(),
        _ => message.unwrap_or_else(|| "erreur inconnue.".into()),
    };
    Err(MarketError::Api(format!("Twelve Data : {text}")))
}

pub fn twelve_data_quote(data: &[u8]) -> Result<Quote, MarketError> {
    #[derive(Deserialize)]
    struct Response {
        status: Option<String>,
        code: Option<i64>,
        message: Option<String>,
        close: Option<String>,
        previous_close: Option<String>,
        is_market_open: Option<bool>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.code, r.message)?;
    let price = r
        .close
        .and_then(|t| Decimal::from_str(&t).ok())
        .filter(|p| *p > dec!(0))
        .ok_or(MarketError::InvalidResponse)?;
    let previous_close = r.previous_close.and_then(|t| Decimal::from_str(&t).ok());
    Ok(Quote {
        price,
        previous_close,
        market_open: r.is_market_open,
    })
}

/// Clôtures, de la plus ancienne à la plus récente.
pub fn twelve_data_history(data: &[u8]) -> Result<Vec<PricePoint>, MarketError> {
    #[derive(Deserialize)]
    struct Bar {
        datetime: String,
        close: String,
    }
    #[derive(Deserialize)]
    struct Response {
        status: Option<String>,
        code: Option<i64>,
        message: Option<String>,
        values: Option<Vec<Bar>>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.code, r.message)?;
    let mut points: Vec<PricePoint> = r
        .values
        .unwrap_or_default()
        .iter()
        .filter_map(|bar| {
            let date = NaiveDate::parse_from_str(bar.datetime.get(..10)?, "%Y-%m-%d").ok()?;
            let close = Decimal::from_str(&bar.close).ok()?;
            Some(PricePoint { date, close })
        })
        .collect();
    points.sort_by_key(|p| p.date);
    Ok(points)
}

/// Cours pendant la séance ; `date` est l'instant en temps universel (« 2026-11-03T15:30:00Z »).
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
pub struct IntradayPoint {
    pub date: String,
    pub close: Decimal,
}

/// Réponse intrajournalière de Twelve Data, demandée en UTC, du plus ancien au plus récent.
pub fn twelve_data_intraday(data: &[u8]) -> Result<Vec<IntradayPoint>, MarketError> {
    #[derive(Deserialize)]
    struct Bar {
        datetime: String,
        close: String,
    }
    #[derive(Deserialize)]
    struct Response {
        status: Option<String>,
        code: Option<i64>,
        message: Option<String>,
        values: Option<Vec<Bar>>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.code, r.message)?;
    let mut points: Vec<IntradayPoint> = r
        .values
        .unwrap_or_default()
        .iter()
        .filter_map(|bar| {
            let at =
                chrono::NaiveDateTime::parse_from_str(&bar.datetime, "%Y-%m-%d %H:%M:%S").ok()?;
            Some(IntradayPoint {
                date: at.format("%Y-%m-%dT%H:%M:%SZ").to_string(),
                close: Decimal::from_str(&bar.close).ok()?,
            })
        })
        .collect();
    points.sort_by(|a, b| a.date.cmp(&b.date));
    Ok(points)
}

/// Séances complètes (ouverture, plus haut, plus bas, clôture), pour la vérification.
pub fn twelve_data_bars(data: &[u8]) -> Result<Prices, MarketError> {
    #[derive(Deserialize)]
    struct Row {
        datetime: String,
        open: Decimal,
        high: Decimal,
        low: Decimal,
        close: Decimal,
    }
    #[derive(Deserialize)]
    struct Response {
        status: Option<String>,
        code: Option<i64>,
        message: Option<String>,
        values: Option<Vec<Row>>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.code, r.message)?;
    Ok(r.values
        .unwrap_or_default()
        .into_iter()
        .filter_map(|row| {
            let date = NaiveDate::parse_from_str(row.datetime.get(..10)?, "%Y-%m-%d").ok()?;
            let bar = Bar {
                open: row.open,
                high: row.high,
                low: row.low,
                close: row.close,
            };
            Some((date, bar))
        })
        .collect())
}

/// Taux BCE de Frankfurter : nombre d'euros pour 1 $.
pub fn frankfurter_eur_per_usd(data: &[u8]) -> Result<Decimal, MarketError> {
    #[derive(Deserialize)]
    struct Response {
        rates: std::collections::HashMap<String, serde_json::Number>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    r.rates
        .get("EUR")
        .and_then(|n| Decimal::from_str(&n.to_string()).ok())
        .ok_or(MarketError::InvalidResponse)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn seances_completes() {
        let json = br#"{"values":[{"datetime":"2021-06-15","open":"52.5","high":"52.9","low":"51.8","close":"52.07"}],"status":"ok"}"#;
        let bars = twelve_data_bars(json).unwrap();
        let day = NaiveDate::from_ymd_opt(2021, 6, 15).unwrap();
        assert_eq!(bars[&day].close, dec!(52.07));
        assert!(twelve_data_bars(br#"{"status":"error","message":"x"}"#).is_err());
    }

    #[test]
    fn erreurs_en_francais() {
        let error = |json: &str| twelve_data_quote(json.as_bytes()).unwrap_err().to_string();
        let limit = r#"{"code":429,"message":"You have run out of API credits","status":"error"}"#;
        assert!(error(limit).contains("limite de lectures"));
        let key = r#"{"code":401,"message":"apikey parameter is incorrect","status":"error"}"#;
        assert!(error(key).contains("clé refusée"));
        // Un cas inconnu garde le message d'origine.
        let other = r#"{"code":400,"message":"Bad request","status":"error"}"#;
        assert_eq!(error(other), "Twelve Data : Bad request");
    }
}
