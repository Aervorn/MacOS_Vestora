use chrono::FixedOffset;
use rust_decimal_macros::dec;
use vestora_core::backup::payload::SettingValue;
use vestora_core::backup::portfolio::{household_of, rules, Portfolio};
use vestora_core::backup::{self, BackupError};
use vestora_core::tax_year;

/// Archive fabriquée hors de Rust (LZFSE de référence d'Apple), données fictives, mot de passe « café ».
const REFERENCE: &[u8] = include_bytes!("fixtures/reference.vestora");
const FAST: u32 = 1_000;

#[test]
fn lecture_d_une_archive_de_reference() {
    // Le « é » décomposé doit donner la même clé.
    let payload = backup::open(REFERENCE, "cafe\u{301}").unwrap();
    assert_eq!(payload.grants[0].grant_number, "G-1");
    assert_eq!(
        payload.settings["market.refreshMinutes"],
        SettingValue::Int(5)
    );
    assert_eq!(
        payload.grants[0].lots[0]
            .eur_per_usd
            .unwrap()
            .0
            .round_dp(20),
        dec!(0.93123456789012345679)
    );

    let zone = FixedOffset::east_opt(3600).unwrap();
    let portfolio = Portfolio::new(&payload, &zone);
    assert_eq!(portfolio.lots[0].lot.vest_date.to_string(), "2023-03-15");
    assert_eq!(portfolio.lines.len(), 1);
    let preparation = tax_year::prepare(&portfolio.sales, 2025, &portfolio.splits);
    assert_eq!(preparation.shares.len(), 1);

    let r = rules(&payload, 2025);
    assert_eq!(r.brackets.len(), 2);
    assert_eq!(r.cdhr_rate, None, "absent de paramètres complets");
    assert_eq!(
        r.salary_deduction_max,
        dec!(14426),
        "valeur absente : celle de l'année"
    );

    let h = household_of(&payload, 2025).unwrap();
    assert_eq!(h.net_taxable_income, dec!(54000));
    assert_eq!(
        h.tax_reductions,
        dec!(0),
        "les cases remplacent les champs saisis"
    );
    let declaration = h.declaration.unwrap();
    assert_eq!(declaration.withholding, dec!(4200.5));
    assert_eq!(declaration.reductions, dec!(100));
}

#[test]
fn aller_retour() {
    let payload = backup::open(REFERENCE, "café").unwrap();
    let first = backup::seal(&payload, "pw", FAST).unwrap();
    assert_eq!(backup::open(&first, "pw").unwrap(), payload);
    assert_ne!(first, backup::seal(&payload, "pw", FAST).unwrap());
}

#[test]
fn refus() {
    let payload = backup::open(REFERENCE, "café").unwrap();
    let archive = backup::seal(&payload, "pw", FAST).unwrap();
    assert_eq!(
        backup::open(&archive, "autre"),
        Err(BackupError::WrongPasswordOrDamaged)
    );
    assert_eq!(backup::open(&archive, ""), Err(BackupError::EmptyPassword));
    assert_eq!(
        backup::open(b"bonjour, ceci n'est pas une archive", "pw"),
        Err(BackupError::NotAnArchive)
    );
    for index in [20, archive.len() - 20] {
        let mut altered = archive.clone();
        altered[index] ^= 1;
        assert_eq!(
            backup::open(&altered, "pw"),
            Err(BackupError::WrongPasswordOrDamaged)
        );
    }
    let mut future = payload;
    future.format_version = 2;
    let archive = backup::seal(&future, "pw", FAST).unwrap();
    assert_eq!(backup::open(&archive, "pw"), Err(BackupError::NewerFormat));
}
