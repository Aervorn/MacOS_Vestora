//! Réglages conservés dans la sauvegarde, avec les mêmes clés que l'app Swift, et l'écran Réglages.

use crate::backup::payload::{BackupPayload, SettingValue};
use chrono::{NaiveDate, TimeZone};
use serde::Serialize;
use uuid::Uuid;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Preferences {
    pub symbol: String,
    pub name: String,
    pub menubar_visible: bool,
    /// « price », « value » ou « both ».
    pub menubar_content: String,
    /// 0 : sans limite.
    pub news_max_age_days: i64,
    /// Minutes entre deux actualisations pendant la séance.
    pub refresh_minutes: i64,
    pub splits: Vec<Split>,
}

#[derive(Debug, Serialize)]
pub struct Split {
    pub id: Uuid,
    pub date: NaiveDate,
    pub ratio: String,
    pub note: String,
}

fn text(payload: &BackupPayload, key: &str) -> Option<String> {
    match payload.settings.get(key) {
        Some(SettingValue::String(s)) if !s.is_empty() => Some(s.clone()),
        _ => None,
    }
}

fn int(payload: &BackupPayload, key: &str) -> Option<i64> {
    match payload.settings.get(key) {
        Some(SettingValue::Int(n)) => Some(*n),
        _ => None,
    }
}

pub fn read<Tz: TimeZone>(payload: &BackupPayload, zone: &Tz) -> Preferences {
    let mut splits: Vec<Split> = payload
        .corporate_actions
        .iter()
        .map(|a| Split {
            id: a.uuid,
            date: a.date.day(zone),
            ratio: a.ratio.0.normalize().to_string(),
            note: a.note.clone(),
        })
        .collect();
    splits.sort_by_key(|s| s.date);
    Preferences {
        symbol: text(payload, "stock.symbol").unwrap_or_default(),
        name: text(payload, "stock.name").unwrap_or_default(),
        menubar_visible: !matches!(
            payload.settings.get("menubar.visible"),
            Some(SettingValue::Bool(false))
        ),
        menubar_content: text(payload, "menubar.content").unwrap_or_else(|| "price".into()),
        news_max_age_days: int(payload, "news.maxAgeDays").unwrap_or(30),
        refresh_minutes: int(payload, "market.refreshMinutes")
            .filter(|n| *n > 0)
            .unwrap_or(5),
        splits,
    }
}
