//! Accès au réseau et au trousseau. La lecture des réponses est dans `vestora-core`.

use chrono::{Months, NaiveDate};
use rust_decimal::Decimal;
use std::io::Read;
use std::time::Duration;
use vestora_core::declaration_import::{self, Bareme, BAREME_URL};
use vestora_core::market::{self, IntradayPoint, PricePoint, Quote};
use vestora_core::verification::Prices;

/// Même entrée du trousseau que l'app Swift : la clé déjà saisie est reprise.
const SERVICE: &str = "io.github.aervorn.vestora";
const ACCOUNT: &str = "twelvedata-api-key";

pub fn api_key() -> Option<String> {
    keyring::Entry::new(SERVICE, ACCOUNT)
        .ok()?
        .get_password()
        .ok()
        .filter(|k| !k.is_empty())
}

pub fn save_api_key(key: &str) -> Result<(), String> {
    keyring::Entry::new(SERVICE, ACCOUNT)
        .and_then(|entry| entry.set_password(key.trim()))
        .map_err(|_| "La clé n'a pas pu être enregistrée dans le trousseau.".to_string())
}

/// Corps de la réponse, y compris d'erreur. Les messages ne contiennent jamais l'adresse,
/// qui porte la clé.
fn get(url: &str, query: &[(&str, &str)], service: &str) -> Result<Vec<u8>, String> {
    let mut request = ureq::get(url).timeout(Duration::from_secs(20));
    for (name, value) in query {
        request = request.query(name, value);
    }
    let response = match request.call() {
        Ok(response) | Err(ureq::Error::Status(_, response)) => response,
        Err(_) => return Err(format!("{service} est injoignable.")),
    };
    let mut body = Vec::new();
    response
        .into_reader()
        .take(10_000_000)
        .read_to_end(&mut body)
        .map_err(|_| format!("Réponse de {service} interrompue."))?;
    Ok(body)
}

const TWELVE_DATA: &str = "https://api.twelvedata.com";

pub fn quote(symbol: &str, key: &str) -> Result<Quote, String> {
    let url = format!("{TWELVE_DATA}/quote");
    let body = get(&url, &[("symbol", symbol), ("apikey", key)], "Twelve Data")?;
    market::twelve_data_quote(&body).map_err(|e| e.to_string())
}

/// Clôtures ajustées des splits, sur 19 ans au plus (limite de 5 000 séances).
pub fn history(symbol: &str, key: &str, today: NaiveDate) -> Result<Vec<PricePoint>, String> {
    let start = today
        .checked_sub_months(Months::new(19 * 12))
        .unwrap_or(today);
    let url = format!("{TWELVE_DATA}/time_series");
    let body = get(
        &url,
        &[
            ("symbol", symbol),
            ("interval", "1day"),
            ("start_date", &start.to_string()),
            ("outputsize", "5000"),
            ("adjust", "splits"),
            ("apikey", key),
        ],
        "Twelve Data",
    )?;
    market::twelve_data_history(&body).map_err(|e| e.to_string())
}

/// Les `count` derniers cours à l'intervalle donné (« 5min », « 30min »), en temps universel.
pub fn intraday(
    symbol: &str,
    key: &str,
    interval: &str,
    count: usize,
) -> Result<Vec<IntradayPoint>, String> {
    let url = format!("{TWELVE_DATA}/time_series");
    let body = get(
        &url,
        &[
            ("symbol", symbol),
            ("interval", interval),
            ("outputsize", &count.to_string()),
            ("timezone", "UTC"),
            ("apikey", key),
        ],
        "Twelve Data",
    )?;
    market::twelve_data_intraday(&body).map_err(|e| e.to_string())
}

/// Dernier taux BCE publié (€ pour 1 $), sans clé.
pub fn ecb_eur_per_usd() -> Result<Decimal, String> {
    ecb_rate("latest")
}

/// Taux BCE d'un jour ; un jour non ouvré donne le dernier taux publié avant.
pub fn ecb_eur_per_usd_on(day: NaiveDate) -> Result<Decimal, String> {
    ecb_rate(&day.format("%Y-%m-%d").to_string())
}

fn ecb_rate(day: &str) -> Result<Decimal, String> {
    let url = format!("https://api.frankfurter.dev/v1/{day}");
    let body = get(&url, &[("base", "USD"), ("symbols", "EUR")], "Frankfurter")?;
    market::frankfurter_eur_per_usd(&body).map_err(|e| e.to_string())
}

/// Séances complètes entre deux jours, pour vérifier les cours de vesting.
pub fn bars(symbol: &str, key: &str, start: NaiveDate, end: NaiveDate) -> Result<Prices, String> {
    let url = format!("{TWELVE_DATA}/time_series");
    let body = get(
        &url,
        &[
            ("symbol", symbol),
            ("interval", "1day"),
            ("start_date", &start.to_string()),
            ("end_date", &end.to_string()),
            ("outputsize", "5000"),
            ("adjust", "splits"),
            ("apikey", key),
        ],
        "Twelve Data",
    )?;
    market::twelve_data_bars(&body).map_err(|e| e.to_string())
}

/// Barème de l'impôt sur le revenu publié sur service-public.gouv.fr.
pub fn official_bareme() -> Result<Bareme, String> {
    let body = get(BAREME_URL, &[], "service-public.gouv.fr")?;
    declaration_import::bareme(&String::from_utf8_lossy(&body)).ok_or_else(|| {
        "Le barème n'a pas été reconnu sur la page : sa présentation a peut-être changé.".into()
    })
}
