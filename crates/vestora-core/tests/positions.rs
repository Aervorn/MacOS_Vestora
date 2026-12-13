mod common;
use common::*;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::collections::HashMap;
use uuid::Uuid;
use vestora_core::positions::*;
use vestora_core::splits::{self, SplitEvent};
use vestora_core::vesting;

fn split() -> Vec<SplitEvent> {
    vec![SplitEvent {
        date: day(2024, 7, 15),
        ratio: dec!(10),
    }]
}
fn ancien() -> LotFacts {
    lot(
        Some(day(2021, 3, 15)),
        day(2022, 3, 15),
        dec!(100),
        Some(dec!(60)),
        Some(dec!(0.9)),
    )
}
fn recent() -> LotFacts {
    lot(
        Some(day(2024, 12, 15)),
        day(2025, 12, 15),
        dec!(50),
        Some(dec!(300)),
        Some(dec!(0.85)),
    )
}
fn futur() -> LotFacts {
    lot(
        Some(day(2025, 3, 15)),
        day(2027, 3, 15),
        dec!(30),
        None,
        None,
    )
}
fn check(
    date: chrono::NaiveDate,
    allocations: &[(Uuid, Decimal)],
    lots: &[LotFacts],
) -> Vec<SaleIssue> {
    validate_sale(
        date,
        dec!(350),
        dec!(0.86),
        &allocations.iter().copied().collect(),
        lots,
        &[],
        &[],
        None,
    )
}

#[test]
fn facteurs_de_split() {
    assert_eq!(splits::factor(day(2024, 6, 15), &split()), dec!(10));
    assert_eq!(splits::factor(day(2024, 7, 15), &split()), dec!(1));
    assert_eq!(splits::factor(day(2021, 6, 15), &[]), dec!(1));
    assert_eq!(
        splits::factor_between(day(2024, 3, 15), day(2025, 3, 15), &split()),
        dec!(10)
    );
    assert_eq!(
        splits::factor_between(day(2024, 9, 15), day(2025, 3, 15), &split()),
        dec!(1)
    );
}

#[test]
fn valeur_au_vesting_en_euros() {
    assert_eq!(
        vest_value_eur_per_current_share(&ancien(), &[]),
        Some(dec!(54))
    );
    assert_eq!(
        vest_value_eur_per_current_share(&recent(), &[]),
        Some(dec!(255))
    );
    assert_eq!(vest_value_eur_per_current_share(&futur(), &[]), None);
}

#[test]
fn valeur_saisie_avant_un_split_enregistre() {
    let l = lot(
        None,
        day(2024, 3, 15),
        dec!(10),
        Some(dec!(1300)),
        Some(dec!(0.9)),
    );
    assert_eq!(current_quantity(&l, &split()), dec!(100));
    assert_eq!(
        vest_value_eur_per_current_share(&l, &split()),
        Some(dec!(117))
    );
}

#[test]
fn cessible_deux_ans_apres_l_attribution() {
    let r = recent();
    assert_eq!(sellable_date(&r), day(2026, 12, 15));
    assert!(!is_sellable(&r, day(2026, 11, 3)));
    assert!(is_sellable(&r, day(2026, 12, 15)));
    assert_eq!(sellable_date(&ancien()), day(2023, 3, 15));
    let tardif = lot(
        Some(day(2021, 3, 15)),
        day(2024, 3, 15),
        dec!(10),
        Some(dec!(120)),
        Some(dec!(0.92)),
    );
    assert_eq!(sellable_date(&tardif), day(2024, 3, 15));
}

#[test]
fn quantite_restante_apres_vente() {
    let (l, sale) = (ancien(), Uuid::new_v4());
    let lines = [SaleLineFacts {
        sale_id: sale,
        lot_id: l.id,
        sale_date: day(2024, 8, 22),
        raw_quantity: dec!(40),
    }];
    assert_eq!(remaining_current_quantity(&l, &lines, &[], None), dec!(60));
    assert_eq!(
        remaining_current_quantity(&l, &lines, &[], Some(sale)),
        dec!(100)
    );
}

#[test]
fn controles_d_une_vente() {
    let (a, r, f) = (ancien(), recent(), futur());
    let all = [a.clone(), r.clone(), f.clone()];
    assert!(check(
        day(2027, 1, 10),
        &[(a.id, dec!(100)), (r.id, dec!(20))],
        &all
    )
    .is_empty());
    assert_eq!(
        check(
            day(2026, 11, 3),
            &[(r.id, dec!(10))],
            std::slice::from_ref(&r)
        ),
        [SaleIssue::LotNotYetSellable {
            lot_id: r.id,
            sellable_from: day(2026, 12, 15)
        }]
    );
    assert_eq!(
        check(
            day(2027, 1, 10),
            &[(r.id, dec!(51))],
            std::slice::from_ref(&r)
        ),
        [SaleIssue::ExceedsRemaining {
            lot_id: r.id,
            available: dec!(50)
        }]
    );
    assert_eq!(
        check(
            day(2027, 1, 10),
            &[(f.id, dec!(1))],
            std::slice::from_ref(&f)
        ),
        [SaleIssue::LotNotVested { lot_id: f.id }]
    );
    assert_eq!(
        validate_sale(
            day(2027, 1, 10),
            dec!(0),
            dec!(0),
            &HashMap::new(),
            &[],
            &[],
            &[],
            None
        ),
        [
            SaleIssue::InvalidPrice,
            SaleIssue::InvalidRate,
            SaleIssue::NoLines
        ]
    );
}

#[test]
fn repartition_du_plus_ancien_au_plus_recent() {
    let (a, r, f) = (ancien(), recent(), futur());
    let result = allocate_oldest_first(
        dec!(120),
        day(2027, 1, 10),
        &[r.clone(), a.clone(), f],
        &[],
        &[],
        None,
    );
    assert_eq!(result, HashMap::from([(a.id, dec!(100)), (r.id, dec!(20))]));
    let early = allocate_oldest_first(dec!(120), day(2026, 11, 3), &[r, a.clone()], &[], &[], None);
    assert_eq!(early, HashMap::from([(a.id, dec!(100))]));
}

#[test]
fn produit_brut_en_euros() {
    assert_eq!(
        gross_proceeds_eur(dec!(200), dec!(300), dec!(0.8)),
        dec!(48000)
    );
}

#[test]
fn calendrier_premier_vesting_puis_trimestriel() {
    let e = vesting::make(dec!(2000), day(2021, 6, 15), dec!(0.25), 12);
    assert_eq!(e.len(), 13);
    assert_eq!(e[0].quantity, dec!(500));
    assert_eq!(e[12].date, day(2024, 6, 15));
    assert_eq!(e.iter().map(|x| x.quantity).sum::<Decimal>(), dec!(2000));
    let egaux = vesting::make(dec!(520), day(2026, 6, 15), dec!(0.0625), 15);
    assert_eq!(egaux.len(), 16);
    assert_eq!(egaux.iter().map(|x| x.quantity).sum::<Decimal>(), dec!(520));
    assert!(egaux
        .iter()
        .all(|x| x.quantity == dec!(32) || x.quantity == dec!(33)));
}
