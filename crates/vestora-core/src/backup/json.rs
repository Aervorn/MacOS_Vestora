//! Types JSON tels que les écrit le `JSONEncoder` de Swift.

use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, NaiveDate, TimeZone};
use rust_decimal::Decimal;
use serde::{de::Error, Deserialize, Deserializer, Serialize, Serializer};
use std::str::FromStr;

/// Secondes entre le 1er janvier 1970 et le 1er janvier 2001, origine des dates de Swift.
const APPLE_EPOCH: f64 = 978_307_200.0;

fn parse<E: Error>(text: &str) -> Result<Decimal, E> {
    // Au-delà de la précision de `rust_decimal` (28 chiffres), la valeur est arrondie.
    Decimal::from_str(text)
        .or_else(|_| Decimal::from_scientific(text))
        .map_err(|_| E::custom(format!("Nombre illisible : {text}")))
}

/// Un `Decimal` de Swift encodé comme nombre JSON, lu sans passer par un flottant.
pub fn number<'de, D: Deserializer<'de>>(deserializer: D) -> Result<Decimal, D::Error> {
    parse(&serde_json::Number::deserialize(deserializer)?.to_string())
}

/// Écrit un nombre JSON exact, comme Swift encode un `Decimal`.
pub fn as_number<S: Serializer>(value: &Decimal, serializer: S) -> Result<S::Ok, S::Error> {
    to_number(*value).serialize(serializer)
}

pub fn to_number(value: Decimal) -> serde_json::Number {
    serde_json::from_str(&value.normalize().to_string()).expect("un décimal est un nombre JSON")
}

/// Décimal enregistré en texte (`ExactDecimal`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ExactDecimal(pub Decimal);

impl Serialize for ExactDecimal {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&self.0.to_string())
    }
}

impl<'de> Deserialize<'de> for ExactDecimal {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        parse(&String::deserialize(deserializer)?).map(ExactDecimal)
    }
}

/// Instant enregistré par Swift : secondes depuis le 1er janvier 2001 (UTC).
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct AppleDate(pub f64);

impl AppleDate {
    /// Midi du jour donné dans le fuseau : le jour ne change pas d'un fuseau voisin à l'autre.
    pub fn noon<Tz: TimeZone>(day: NaiveDate, zone: &Tz) -> Self {
        let noon = day.and_hms_opt(12, 0, 0).expect("midi existe");
        let seconds = zone
            .from_local_datetime(&noon)
            .earliest()
            .map_or_else(|| noon.and_utc().timestamp(), |d| d.timestamp());
        AppleDate(seconds as f64 - APPLE_EPOCH)
    }

    /// Jour calendaire dans le fuseau donné (celui du Mac, comme dans l'app Swift).
    pub fn day<Tz: TimeZone>(self, zone: &Tz) -> NaiveDate {
        let seconds = (self.0 + APPLE_EPOCH).floor() as i64;
        DateTime::from_timestamp(seconds, 0)
            .unwrap_or_default()
            .with_timezone(zone)
            .date_naive()
    }
}

/// `Data` de Swift : texte en base64.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Base64(pub Vec<u8>);

impl Serialize for Base64 {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&STANDARD.encode(&self.0))
    }
}

impl<'de> Deserialize<'de> for Base64 {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        STANDARD
            .decode(String::deserialize(deserializer)?)
            .map(Base64)
            .map_err(D::Error::custom)
    }
}
