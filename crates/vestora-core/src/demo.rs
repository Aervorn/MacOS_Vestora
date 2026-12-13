//! Portefeuille de démonstration, entièrement fictif : les mêmes données que celui de l'app Swift.

use crate::backup::json::{AppleDate, Base64, ExactDecimal};
use crate::backup::payload::*;
use crate::vesting;
use chrono::NaiveDate;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::collections::BTreeMap;
use std::str::FromStr;
use uuid::Uuid;

/// Cours ($) et taux (€ pour 1 $) aux dates de vesting. Valeurs d'exemple.
const VEST_VALUES: [(i32, u32, &str, &str); 15] = [
    (2023, 3, "152.99", "0.9420"),
    (2023, 6, "186.01", "0.9150"),
    (2023, 9, "175.01", "0.9380"),
    (2023, 12, "197.57", "0.9100"),
    (2024, 3, "172.62", "0.9190"),
    (2024, 6, "212.49", "0.9340"),
    (2024, 9, "216.32", "0.8980"),
    (2024, 12, "248.13", "0.9530"),
    (2025, 3, "213.49", "0.9180"),
    (2025, 6, "196.45", "0.8670"),
    (2025, 9, "236.70", "0.8520"),
    (2025, 12, "274.11", "0.8540"),
    (2026, 3, "252.80", "0.8690"),
    (2026, 6, "268.40", "0.8610"),
    (2026, 9, "281.25", "0.8580"),
];

fn day(y: i32, m: u32, d: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(y, m, d).expect("date de démonstration valide")
}

/// Midi UTC : le même jour dans tous les fuseaux d'Europe et d'Amérique.
fn instant(date: NaiveDate) -> AppleDate {
    let origin = day(2001, 1, 1);
    AppleDate(((date - origin).num_days() * 86_400 + 43_200) as f64)
}

fn exact(text: &str) -> ExactDecimal {
    ExactDecimal(Decimal::from_str(text).expect("nombre de démonstration valide"))
}

fn grant(number: &str, date: NaiveDate, shares: Decimal, today: NaiveDate) -> GrantRecord {
    use chrono::Datelike;
    let first = date.with_year(date.year() + 1).expect("date valide");
    let lots = vesting::make(shares, first, dec!(0.25), 12)
        .into_iter()
        .map(|entry| {
            let values = VEST_VALUES
                .iter()
                .find(|v| v.0 == entry.date.year() && v.1 == entry.date.month())
                .filter(|_| entry.date <= today);
            LotRecord {
                uuid: Uuid::new_v4(),
                vest_date: instant(entry.date),
                raw_quantity: ExactDecimal(entry.quantity),
                fmv_usd: values.map(|v| exact(v.2)),
                eur_per_usd: values.map(|v| exact(v.3)),
                fx_source: if values.is_some() { "ecb" } else { "manual" }.into(),
            }
        })
        .collect();
    GrantRecord {
        uuid: Uuid::new_v4(),
        grant_number: number.into(),
        grant_date: instant(date),
        shares_granted: ExactDecimal(shares),
        note: String::new(),
        lots,
    }
}

fn sale(
    date: NaiveDate,
    values: [&str; 4],
    lots: &[(&LotRecord, Decimal)],
    repatriation: Option<&str>,
) -> SaleRecord {
    let [price, rate, fees, other] = values;
    SaleRecord {
        uuid: Uuid::new_v4(),
        sale_date: instant(date),
        price_usd: exact(price),
        eur_per_usd: exact(rate),
        fx_source: "manual".into(),
        fees_usd: exact(fees),
        other_fees_eur: exact(other),
        note: "Exemple".into(),
        broker: Some("Broker Démo".into()),
        repatriation_eur_per_usd: repatriation.map(exact),
        repatriation_date: None,
        lines: lots
            .iter()
            .map(|(lot, quantity)| SaleLineRecord {
                uuid: Uuid::new_v4(),
                raw_quantity: ExactDecimal(*quantity),
                lot_uuid: Some(lot.uuid),
            })
            .collect(),
    }
}

fn profile(year: i32, raise: Decimal) -> TaxProfileRecord {
    let amount = |base: Decimal| crate::amount::round(base * raise, 0);
    let boxes: Vec<String> = [
        ("1AJ", amount(dec!(58000))),
        ("1BJ", amount(dec!(41000))),
        ("2DC", dec!(650)),
        ("2TR", dec!(220)),
        ("7UF", dec!(250)),
        ("7GA", dec!(2600)),
        ("8HV", amount(dec!(6900))),
    ]
    .iter()
    .map(|(code, value)| format!("{{\"code\":\"{code}\",\"amount\":{value},\"note\":\"\"}}"))
    .collect();
    let zero = ExactDecimal(dec!(0));
    TaxProfileRecord {
        year,
        net_taxable_income: zero,
        parts: ExactDecimal(dec!(2.5)),
        is_couple: true,
        carried_losses: zero,
        tax_reductions: zero,
        tax_credits: zero,
        withholding_paid: zero,
        prior_income1: None,
        prior_income2: None,
        prior_income3: None,
        boxes_data: Base64(format!("[{}]", boxes.join(",")).into_bytes()),
        children: 1,
        advance_received: ExactDecimal(dec!(780)),
        prior_reference_income1: None,
        prior_reference_income2: None,
        notice_data: Base64::default(),
    }
}

pub fn payload(today: NaiveDate) -> BackupPayload {
    let first = grant("100231", day(2022, 3, 15), dec!(240), today);
    let second = grant("100587", day(2024, 3, 15), dec!(160), today);
    let lots = &first.lots;
    let spread: Vec<(&LotRecord, Decimal)> = lots[1..=5].iter().map(|l| (l, dec!(15))).collect();
    let sales = vec![
        sale(
            day(2024, 6, 12),
            ["214.29", "0.9290", "0", "15"],
            &[(&lots[0], dec!(60))],
            None,
        ),
        sale(
            day(2025, 9, 18),
            ["238.50", "0.8515", "4.95", "25"],
            &spread,
            Some("0.8560"),
        ),
    ];
    let settings = BTreeMap::from([
        (
            "stock.symbol".to_string(),
            SettingValue::String("AAPL".into()),
        ),
        (
            "stock.name".to_string(),
            SettingValue::String("Apple".into()),
        ),
    ]);
    BackupPayload {
        format_version: CURRENT_VERSION,
        created_at: instant(today),
        app_version: String::new(),
        grants: vec![first, second],
        sales,
        corporate_actions: Vec::new(),
        tax_profiles: vec![
            profile(2024, dec!(1)),
            profile(2025, dec!(1.03)),
            profile(2026, dec!(1.05)),
        ],
        tax_parameters: Vec::new(),
        settings,
    }
}

/// Courbe d'exemple sur 3 ans, qui passe par les cours des vestings et finit près du cours affiché.
pub fn history(today: NaiveDate) -> Vec<crate::market::PricePoint> {
    let mut anchors: Vec<(NaiveDate, Decimal)> = VEST_VALUES
        .iter()
        .map(|v| (day(v.0, v.1, 15), exact(v.2).0))
        .filter(|(date, _)| *date < today)
        .collect();
    anchors.push((today, dec!(349.54)));
    let mut points = Vec::new();
    for pair in anchors.windows(2) {
        let ((from, a), (to, b)) = (pair[0], pair[1]);
        let span = (to - from).num_days().max(1);
        let mut offset = 0;
        while offset < span {
            // Petites oscillations régulières, pour que la courbe ne soit pas une suite de segments.
            let wave = Decimal::from(((offset / 3 % 16) - 8).abs() - 4);
            points.push(crate::market::PricePoint {
                date: from + chrono::Days::new(offset as u64),
                close: crate::amount::round(
                    a + (b - a) * Decimal::from(offset) / Decimal::from(span) + wave,
                    2,
                ),
            });
            offset += 3;
        }
    }
    points.push(crate::market::PricePoint {
        date: today,
        close: dec!(349.54),
    });
    points
}

/// Séances d'exemple : `count` points espacés de `step` minutes, de 14 h 30 à 21 h (UTC),
/// sur les derniers jours ouvrés.
pub fn intraday(today: NaiveDate, step: u32, count: usize) -> Vec<crate::market::IntradayPoint> {
    use chrono::Datelike;
    let per_day = (390 / step) as usize;
    let mut points = Vec::new();
    let mut day = today;
    while points.len() < count {
        if day.weekday().number_from_monday() <= 5 {
            for slot in (0..per_day).rev() {
                let minutes = 14 * 60 + 30 + slot as u32 * step;
                let wave = ((points.len() % 14) as i64 - 7).abs() - 3;
                points.push(crate::market::IntradayPoint {
                    date: format!("{day}T{:02}:{:02}:00Z", minutes / 60, minutes % 60),
                    close: dec!(349.54) - Decimal::new(points.len() as i64 * 9 - wave * 60, 2),
                });
            }
        }
        day = day.pred_opt().unwrap_or(day);
    }
    points.truncate(count);
    points.reverse();
    points
}
