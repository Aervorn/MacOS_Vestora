use chrono::{NaiveDate, Utc};
use rust_decimal_macros::dec;
use vestora_core::backup::payload::SettingValue;
use vestora_core::edition::{self, Change};
use vestora_core::{backup_files, demo, settings};

#[test]
fn reglages_et_splits() {
    let day = NaiveDate::from_ymd_opt(2026, 12, 13).unwrap();
    let mut payload = demo::payload(day);
    let before = backup_files::fingerprint(&payload);
    let mut apply = |change| edition::apply(&mut payload, change, &Utc);
    apply(Change::SetSetting {
        key: "stock.symbol".into(),
        value: SettingValue::String(" acme ".into()),
    })
    .unwrap();
    assert!(apply(Change::SetSetting {
        key: "autre".into(),
        value: SettingValue::Bool(true),
    })
    .is_err());
    apply(Change::SaveSplit {
        id: None,
        date: day,
        ratio: dec!(4),
        note: String::new(),
    })
    .unwrap();
    let read = settings::read(&payload, &Utc);
    assert_eq!(read.symbol, "ACME");
    assert_eq!(read.splits.last().unwrap().ratio, "4");
    assert!(read.menubar_visible);
    assert_ne!(before, backup_files::fingerprint(&payload));
}

#[test]
fn noms_des_sauvegardes() {
    let at = NaiveDate::from_ymd_opt(2026, 11, 3)
        .unwrap()
        .and_hms_opt(9, 8, 7)
        .unwrap();
    let name = backup_files::file_name(at);
    assert_eq!(name, "Vestora 2026-11-03 09-08-07.vestora");
    let files = [
        format!(".{name}.icloud"),
        "Vestora 2026-12-01 10-00-00 avant restauration.vestora".into(),
        "notes.txt".into(),
        "autre.vestora".into(),
    ];
    let found = backup_files::sorted(files);
    assert_eq!(found.len(), 2);
    assert_eq!(found[1].name, name);
    assert!(!found[1].downloaded);
}

#[test]
fn titre_de_la_barre_des_menus() {
    use vestora_core::menubar::title;
    let t = |content, value| {
        title(
            content,
            Some("ACME"),
            Some(dec!(1349.5)),
            Some(dec!(-0.0125)),
            value,
        )
    };
    assert_eq!(t("price", None), "ACME 1\u{202f}349,50 $ ▼1,25 %");
    assert_eq!(t("value", Some(dec!(125000.4))), "125\u{202f}000 €");
    // Verrouillé ou masqué : le cours, même si seule la valeur est demandée.
    assert_eq!(t("value", None), t("price", None));
}
