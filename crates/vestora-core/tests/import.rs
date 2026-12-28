use chrono::{NaiveDate, Utc};
use rust_decimal_macros::dec;
use vestora_core::demo;
use vestora_core::import::*;
use vestora_core::verification::{self, Bar, Options, Prices, Rates, Reference, Scope};

fn day(y: i32, m: u32, d: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(y, m, d).unwrap()
}

/// Extrait fictif au format du classeur de suivi exporté en CSV.
const SAMPLE: &str = ";;;;;;;;;;
\"Date \nd'attribution\";Grant ID;\"Date \nd'acquisition\";Taux de change;Nombre d'actions;;Valeur d'acquisition;;\"Gain\nd'acquisition (€)\";Vendable;Date de vente
;;;;;;Dollar;Euro;;;
10/03/2021;111111;15/03/2022;0,9000 €;1 000;250;$60,00;54,00 €;13 500,00 €;Déjà vendues;22/08/2024
;;15/06/2022;0,9500 €;;250;$50,00;47,50 €;11 875,00 €;;
;;15/09/2022;1,0000 €;;250;$50,00;50,00 €;12 500,00 €;Déjà vendues;15/05/2025
;;15/12/2022;0,9400 €;;250;$56,00;52,64 €;13 160,00 €;Oui;
15/12/2024;222222;15/12/2025;0,8508 €;100;25;$339,81;289,13 €;7 228,25 €;15/12/2026;
;;15/03/2026;0,8712 €;;25;$324,92;283,07 €;7 076,75 €;;
;;15/06/2026;0,0000 €;;25;$0,00;0,00 €;0,00 €;;
;;15/09/2026;0,0000 €;;24;$0,00;0,00 €;0,00 €;;
;;;;;;;;;;
";

#[test]
fn nombres_dates_et_csv() {
    for (text, value) in [
        ("0,8247 €", dec!(0.8247)),
        ("$47,07", dec!(47.07)),
        ("2\u{202f}400", dec!(2400)),
        ("29 892,88 €", dec!(29892.88)),
        ("1,234.56", dec!(1234.56)),
        ("1.234,56", dec!(1234.56)),
    ] {
        assert_eq!(parse_number(text), Some(value), "{text}");
    }
    assert_eq!(parse_number("Oui"), None);
    assert_eq!(parse_date("15/03/2026"), Some(day(2026, 3, 15)));
    assert_eq!(parse_date("2026-03-15"), Some(day(2026, 3, 15)));
    assert_eq!(parse_date("31/02/2026"), None);
    assert_eq!(
        parse_rows("\"a\nb\";c\r\n\"d \"\"e\"\"\";f\n", ';'),
        [vec!["a\nb", "c"], vec!["d \"e\"", "f"]]
    );
    assert_eq!(read_text(b"D\xe9j\xe0 \x80"), "Déjà €");
}

#[test]
fn calendrier_lu_puis_importe_sans_doublon() {
    let plan = parse_calendar(SAMPLE).unwrap();
    assert_eq!(plan.grants.len(), 2);
    assert_eq!(plan.grants[0].lots[0].fmv_usd, Some(dec!(60)));
    assert_eq!(plan.grants[1].lots[2].fmv_usd, None);
    assert_eq!(
        plan.grants[0]
            .lots
            .iter()
            .map(|l| l.sold_on)
            .collect::<Vec<_>>(),
        [
            Some(day(2024, 8, 22)),
            Some(day(2024, 8, 22)),
            Some(day(2025, 5, 15)),
            None
        ]
    );
    assert_eq!(plan.sales().len(), 2);
    assert!(plan.warnings.iter().any(|w| w.contains("222222")));
    assert!(parse_calendar("a;b;c\n1;2;3\n").is_err());

    let mut payload = demo::payload(day(2026, 12, 13));
    let (grants, sales) = (payload.grants.len(), payload.sales.len());
    let report = apply_calendar(&mut payload, &plan, &Utc);
    assert_eq!(
        (
            report.grants_created,
            report.lots_created,
            report.sales_created
        ),
        (2, 8, 2)
    );
    assert_eq!(report.unmatched_sale_lines, 0);
    assert_eq!(payload.grants.len(), grants + 2);
    assert_eq!(payload.sales.len(), sales + 2);
    let again = apply_calendar(&mut payload, &plan, &Utc);
    assert_eq!((again.grants_created, again.sales_created), (0, 0));
    assert_eq!(again.skipped_grants, ["111111", "222222"]);
}

#[test]
fn cours_de_vesting() {
    let (prices, warnings) = parse_vest_prices(
        "Date de vesting;Cours ($)\n15/03/2025;123,45\n15/06/2025;n/a\n15/03/2025;125\n",
    );
    assert_eq!(prices.get(&day(2025, 3, 15)), Some(&dec!(125)));
    assert_eq!(warnings.len(), 2);
    let mut payload = demo::payload(day(2026, 12, 13));
    assert!(apply_vest_prices(&mut payload, &prices, &Utc) > 0);
    assert_eq!(apply_vest_prices(&mut payload, &prices, &Utc), 0);
}

fn bar(
    open: rust_decimal::Decimal,
    high: rust_decimal::Decimal,
    low: rust_decimal::Decimal,
    close: rust_decimal::Decimal,
) -> Bar {
    Bar {
        open,
        high,
        low,
        close,
    }
}

#[test]
fn references_de_cours() {
    // Vendredi 14 et lundi 17 mars 2025 : le 15 est un samedi.
    let prices: Prices = [
        (
            day(2025, 3, 14),
            bar(dec!(95), dec!(98), dec!(94.5), dec!(97.77)),
        ),
        (
            day(2025, 3, 17),
            bar(dec!(95.5), dec!(97.5), dec!(91.17), dec!(97.25)),
        ),
        (
            day(2025, 3, 18),
            bar(dec!(1), dec!(1), dec!(1), dec!(94.335)),
        ),
    ]
    .into();
    let operation = verification::operation_date(day(2025, 3, 15));
    assert_eq!(operation, day(2025, 3, 17));
    let value = |r: Reference| r.value(&prices, operation, Some(dec!(94)));
    assert_eq!(value(Reference::Close), Some(dec!(97.25)));
    assert_eq!(value(Reference::PreviousClose), Some(dec!(97.77)));
    assert_eq!(value(Reference::Open), Some(dec!(95.5)));
    assert_eq!(value(Reference::Midpoint), Some(dec!(94.335)));
    assert_eq!(value(Reference::NextClose), Some(dec!(94.335)));
    assert_eq!(value(Reference::Delivery), Some(dec!(94.335)));
    assert_eq!(
        verification::close_offset(&prices, dec!(94.335), operation),
        Some(1)
    );
    assert_eq!(
        verification::close_offset(&prices, dec!(97.77), operation),
        Some(-1)
    );
    assert_eq!(
        verification::close_offset(&prices, dec!(75), operation),
        None
    );
    // Historique qui commence des mois plus tard : aucune référence, plutôt qu'une séance sans rapport.
    let early = day(2024, 6, 14);
    let far = Reference::Delivery.value(&prices, early, Some(dec!(94)));
    assert_eq!(far, None);
    assert_eq!(
        verification::close_offset(&prices, dec!(97.25), early),
        None
    );
}

#[test]
fn ecarts_puis_remplacement() {
    let mut payload = demo::payload(day(2026, 12, 13));
    let date = day(2025, 3, 15);
    let prices: Prices = [(day(2025, 3, 17), bar(dec!(1), dec!(1), dec!(1), dec!(200)))].into();
    let rates: Rates = [(day(2025, 3, 17), dec!(0.9180))].into();
    let options = Options {
        reference: Reference::Close,
        price_tolerance: dec!(0.5),
        rate_tolerance: dec!(0.2),
    };
    let report = verification::build(&payload, &Utc, &prices, &rates, options);
    let check = report.checks.iter().find(|c| c.date == date).unwrap();
    assert!(check.price_out && !check.rate_out);
    // Le taux est dans la tolérance : seul le cours change.
    let changed = verification::replace(
        &mut payload,
        &Utc,
        &prices,
        &rates,
        options,
        &[date],
        Scope::Both,
    );
    assert_eq!(changed, 2);
    let after = verification::build(&payload, &Utc, &prices, &rates, options);
    let check = after.checks.iter().find(|c| c.date == date).unwrap();
    assert_eq!(check.price.as_deref(), Some("200"));
    assert!(!check.price_out && !check.can_replace_price);
}

#[test]
fn apercus_avant_import() {
    let mut payload = demo::payload(day(2026, 12, 13));
    let plan = parse_calendar(SAMPLE).unwrap();
    let preview = preview_calendar(&payload, &plan, &Utc);
    assert_eq!((preview.lot_count, preview.priced_count), (8, 6));
    assert!(preview.can_import);
    apply_calendar(&mut payload, &plan, &Utc);
    assert!(!preview_calendar(&payload, &plan, &Utc).can_import);
    // Sans numéro, une attribution est reconnue à sa date.
    let unnamed = parse_calendar(&SAMPLE.replace("111111", "")).unwrap();
    let mut payload = demo::payload(day(2026, 12, 13));
    apply_calendar(&mut payload, &unnamed, &Utc);
    let preview = preview_calendar(&payload, &unnamed, &Utc);
    assert!(preview.grants.iter().all(|g| g.existing));
    let prices = preview_vest_prices(&payload, "15/03/2025;1\n", &Utc).unwrap();
    assert_eq!(prices.changes, prices.rows[0].lots);
    assert!(preview_vest_prices(&payload, "rien", &Utc).is_err());
}
