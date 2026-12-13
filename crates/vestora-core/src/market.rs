//! Lecture des réponses de Twelve Data et de Frankfurter. Aucun accès au réseau ici.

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

fn api_error(status: Option<&str>, message: Option<String>) -> Result<(), MarketError> {
    if status == Some("error") {
        let message = message.unwrap_or_else(|| "erreur inconnue".into());
        return Err(MarketError::Api(format!("Twelve Data : {message}")));
    }
    Ok(())
}

pub fn twelve_data_quote(data: &[u8]) -> Result<Quote, MarketError> {
    #[derive(Deserialize)]
    struct Response {
        status: Option<String>,
        message: Option<String>,
        close: Option<String>,
        previous_close: Option<String>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.message)?;
    let price = r
        .close
        .and_then(|t| Decimal::from_str(&t).ok())
        .filter(|p| *p > dec!(0))
        .ok_or(MarketError::InvalidResponse)?;
    let previous_close = r.previous_close.and_then(|t| Decimal::from_str(&t).ok());
    Ok(Quote {
        price,
        previous_close,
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
        message: Option<String>,
        values: Option<Vec<Bar>>,
    }
    let r: Response = serde_json::from_slice(data).map_err(|_| MarketError::InvalidResponse)?;
    api_error(r.status.as_deref(), r.message)?;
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
