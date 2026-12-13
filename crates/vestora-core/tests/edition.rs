use chrono::{NaiveDate, Utc};
use rust_decimal_macros::dec;
use std::collections::HashMap;
use uuid::Uuid;
use vestora_core::backup;
use vestora_core::backup::payload::BackupPayload;
use vestora_core::demo;
use vestora_core::edition::{apply, Change};
use vestora_core::registers;

fn day(y: i32, m: u32, d: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(y, m, d).unwrap()
}

fn today() -> NaiveDate {
    day(2026, 12, 13)
}

fn sale(
    id: Option<Uuid>,
    date: NaiveDate,
    quantities: HashMap<Uuid, rust_decimal::Decimal>,
) -> Change {
    Change::SaveSale {
        id,
        date,
        price_usd: dec!(300),
        eur_per_usd: dec!(0.9),
        fees_usd: dec!(10),
        other_fees_eur: dec!(0),
        note: String::new(),
        broker: " broker ".into(),
        repatriation_rate: Some(dec!(0.95)),
        repatriation_date: None,
        quantities,
    }
}

fn new_grant(payload: &mut BackupPayload) -> Uuid {
    apply(
        payload,
        Change::SaveGrant {
            id: None,
            date: day(2023, 1, 10),
            number: " 42 ".into(),
            shares: dec!(160),
            note: String::new(),
        },
        &Utc,
    )
    .unwrap();
    payload.grants.last().unwrap().uuid
}

#[test]
fn attribution_calendrier_et_cours() {
    let mut p = demo::payload(today());
    let id = new_grant(&mut p);
    let schedule = Change::AddSchedule {
        grant_id: id,
        total: dec!(160),
        first_date: day(2024, 1, 15),
        first_percent: dec!(25),
        quarters: 12,
    };
    apply(&mut p, schedule.clone(), &Utc).unwrap();
    assert_eq!(p.grants.last().unwrap().lots.len(), 13);
    // Les dates déjà saisies ne sont pas doublées.
    assert!(apply(&mut p, schedule, &Utc).is_err());
    apply(
        &mut p,
        Change::VestEntry {
            date: day(2024, 1, 15),
            fmv_usd: None,
            amount_usd: Some(dec!(1000)),
            quantity: Some(dec!(10)),
            eur_per_usd: dec!(0.9),
            from_ecb: true,
        },
        &Utc,
    )
    .unwrap();
    let view = registers::build(&p, &Utc, today(), Some(dec!(300)));
    let row = view.grants.iter().find(|g| g.id == id).unwrap();
    assert_eq!(row.number, "42");
    assert!(!row.mismatch);
    assert_eq!(row.lots[0].share_value_eur.as_deref(), Some("90.00"));
    assert_eq!(row.lots[0].remaining_value_eur.as_deref(), Some("3600.00"));
    assert_eq!(row.lots[0].status, "sellable");
    let breakdown = row.breakdown.as_ref().unwrap();
    assert_eq!(breakdown.dominant, "sellable");
    assert_eq!(breakdown.parts[0].value_eur.as_deref(), Some("45000.00"));
    apply(&mut p, Change::DeleteGrant { id }, &Utc).unwrap();
    assert!(p.grants.iter().all(|g| g.uuid != id));
}

#[test]
fn cours_sans_taux_refuse() {
    let mut p = demo::payload(today());
    let grant_id = new_grant(&mut p);
    let before = p.clone();
    let result = apply(
        &mut p,
        Change::SaveLot {
            grant_id,
            id: None,
            date: day(2024, 1, 15),
            quantity: dec!(10),
            fmv_usd: Some(dec!(100)),
            eur_per_usd: None,
        },
        &Utc,
    );
    assert!(result.is_err());
    assert_eq!(p, before);
}

#[test]
fn vente_ajout_modification_suppression() {
    let mut p = demo::payload(today());
    let lot = registers::candidates(&p, &Utc, today(), None)[0].lot_id;
    let available: rust_decimal::Decimal = registers::candidates(&p, &Utc, today(), None)[0]
        .available
        .parse()
        .unwrap();
    // Trop d'actions : refusé.
    assert!(apply(
        &mut p,
        sale(None, today(), [(lot, available + dec!(1))].into()),
        &Utc
    )
    .is_err());
    let count = p.sales.len();
    apply(&mut p, sale(None, today(), [(lot, available)].into()), &Utc).unwrap();
    assert_eq!(p.sales.len(), count + 1);
    let id = p.sales.last().unwrap().uuid;
    assert_eq!(p.sales.last().unwrap().broker.as_deref(), Some("broker"));
    // Le lot est épuisé, mais reste proposé quand on modifie cette vente.
    assert!(registers::candidates(&p, &Utc, today(), None)
        .iter()
        .all(|c| c.lot_id != lot));
    assert!(registers::candidates(&p, &Utc, today(), Some(id))
        .iter()
        .any(|c| c.lot_id == lot));
    // Un lot vendu ne se supprime pas.
    assert!(apply(&mut p, Change::DeleteLot { id: lot }, &Utc).is_err());
    apply(
        &mut p,
        sale(Some(id), today(), [(lot, dec!(1))].into()),
        &Utc,
    )
    .unwrap();
    assert_eq!(p.sales.len(), count + 1);
    let row = registers::build(&p, &Utc, today(), Some(dec!(300))).sales;
    let row = row.iter().find(|s| s.id == id).unwrap();
    assert_eq!(row.gross_eur.as_deref(), Some("270.00"));
    // (300 − 10) × (0,95 − 0,90)
    assert_eq!(row.fx_gain_eur.as_deref(), Some("14.50"));
    apply(&mut p, Change::DeleteSale { id }, &Utc).unwrap();
    assert_eq!(p.sales.len(), count);
}

#[test]
fn les_changements_survivent_a_l_enregistrement() {
    let mut p = demo::payload(today());
    new_grant(&mut p);
    let data = backup::seal(&p, "secret", 1_000).unwrap();
    assert_eq!(backup::open(&data, "secret").unwrap(), p);
}

#[test]
fn lecture_des_commandes_de_l_interface() {
    let change: Change = serde_json::from_str(
        r#"{"kind":"saveLot","grantId":"00000000-0000-0000-0000-000000000001","id":null,
            "date":"2024-01-15","quantity":"10.5","fmvUsd":null,"eurPerUsd":null}"#,
    )
    .unwrap();
    assert!(matches!(change, Change::SaveLot { .. }));
}
