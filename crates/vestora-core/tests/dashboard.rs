mod common;
use chrono::Utc;
use common::*;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::str::FromStr;
use uuid::Uuid;
use vestora_core::dashboard::{self, EventKind, Market};
use vestora_core::demo;
use vestora_core::market::{self, MarketError, Quote};
use vestora_core::positions::SaleLineFacts;
use vestora_core::status::StatusBreakdown;

fn number(text: &str) -> Decimal {
    Decimal::from_str(text).unwrap()
}

/// Reprise du test Swift « Répartition par statut ».
#[test]
fn quatre_statuts() {
    let grant = Some(day(2024, 12, 15));
    let old = Some(day(2021, 3, 15));
    let vendu = lot(
        old,
        day(2022, 3, 15),
        dec!(100),
        Some(dec!(60)),
        Some(dec!(1)),
    );
    let partie = lot(
        old,
        day(2022, 6, 15),
        dec!(100),
        Some(dec!(50)),
        Some(dec!(1)),
    );
    let garde = lot(
        grant,
        day(2025, 12, 15),
        dec!(187),
        Some(dec!(340)),
        Some(dec!(1)),
    );
    let futur = lot(grant, day(2026, 12, 15), dec!(47), None, None);
    let sale = Uuid::new_v4();
    let line = |lot_id, raw_quantity| SaleLineFacts {
        sale_id: sale,
        lot_id,
        sale_date: day(2024, 8, 22),
        raw_quantity,
    };
    let lines = [line(vendu.id, dec!(100)), line(partie.id, dec!(30))];
    let r = StatusBreakdown::compute(
        [&vendu, &partie, &garde, &futur],
        &lines,
        &[],
        day(2026, 11, 3),
    );
    assert_eq!(
        (r.sold, r.sellable, r.holding, r.upcoming),
        (dec!(130), dec!(70), dec!(187), dec!(47))
    );
    assert_eq!(r.total(), dec!(434));
    assert_eq!(StatusBreakdown::default().share(dec!(0)), dec!(0));
}

#[test]
fn tableau_de_la_demonstration() {
    let today = day(2026, 12, 13);
    let payload = demo::payload(today);
    let market = Market {
        quote: Some(Quote {
            price: dec!(300),
            previous_close: Some(dec!(250)),
            market_open: None,
        }),
        eur_per_usd: Some(dec!(0.8)),
        history: Vec::new(),
    };
    let d = dashboard::build(&payload, &market, &Utc, today).unwrap();
    let f = &d.figures;
    assert_eq!(f.total_shares, "400");
    assert_eq!(f.sold_shares, "135");
    let parts = [&f.sold_shares, &f.owned_shares, &f.upcoming_shares];
    assert_eq!(parts.iter().map(|s| number(s)).sum::<Decimal>(), dec!(400));
    assert_eq!(
        number(&f.owned_shares),
        number(&f.sellable_shares) + number(&f.holding_shares)
    );
    assert_eq!(d.share_eur.as_deref(), Some("240.00"));
    assert_eq!(d.change_ratio.as_deref(), Some("0.2"));
    // 60 × 214,29 × 0,929 + 75 × 238,50 × 0,8515
    assert_eq!(f.sold_eur, "27175.73");
    assert_eq!(
        number(f.total_eur.as_ref().unwrap()),
        number(&f.sold_eur) + dec!(265) * dec!(240)
    );
    assert_eq!(
        d.sale_years.iter().map(|y| y.year).collect::<Vec<_>>(),
        [2025, 2024]
    );
    assert!(d.warnings.is_empty());
    assert_eq!(d.grants[0].number, "100587");
    assert!(d.timeline.windows(2).all(|w| w[0].date <= w[1].date));
    assert_eq!(
        d.timeline
            .iter()
            .filter(|e| e.kind == EventKind::Sale)
            .count(),
        2
    );
    // Sans marché, les valeurs au cours sont vides, les ventes restent.
    let empty = dashboard::build(&payload, &Market::default(), &Utc, today).unwrap();
    assert_eq!(empty.figures.total_eur, None);
    assert_eq!(empty.figures.sold_eur, "27175.73");
}

#[test]
fn reponses_des_services() {
    let quote =
        market::twelve_data_quote(br#"{"close":"345.12","previous_close":"340.00"}"#).unwrap();
    assert_eq!(quote.price, dec!(345.12));
    assert_eq!(
        market::twelve_data_quote(r#"{"status":"error","message":"clé refusée"}"#.as_bytes()),
        Err(MarketError::Api("Twelve Data : clé refusée".into()))
    );
    let history = market::twelve_data_history(
        br#"{"values":[{"datetime":"2026-11-03","close":"10"},{"datetime":"2026-11-02","close":"9"}]}"#,
    )
    .unwrap();
    assert_eq!(history[0].date, day(2026, 11, 2));
    let rate = market::frankfurter_eur_per_usd(br#"{"date":"2026-11-03","rates":{"EUR":0.8712}}"#)
        .unwrap();
    assert_eq!(rate, dec!(0.8712));
}

#[test]
fn cours_intrajournaliers() {
    let points = market::twelve_data_intraday(
        br#"{"values":[{"datetime":"2026-11-03 15:35:00","close":"10.5"},{"datetime":"2026-11-03 15:30:00","close":"10"}]}"#,
    )
    .unwrap();
    assert_eq!(points[0].date, "2026-11-03T15:30:00Z");
    assert_eq!(points[1].close, dec!(10.5));

    // Démonstration : le bon nombre de points, dans l'ordre, sans week-end (ici un dimanche).
    let demo = vestora_core::demo::intraday(day(2026, 12, 13), 30, 65);
    assert_eq!(demo.len(), 65);
    assert!(demo.windows(2).all(|p| p[0].date < p[1].date));
    assert_eq!(demo[64].date, "2026-12-11T20:30:00Z");
}

#[test]
fn portefeuille_vide() {
    let payload = vestora_core::backup::payload::BackupPayload::empty("0.2.0");
    let d = dashboard::build(&payload, &Market::default(), &Utc, day(2026, 12, 13)).unwrap();
    assert_eq!(d.lots, 0);
    assert!(d.grants.is_empty());
}
