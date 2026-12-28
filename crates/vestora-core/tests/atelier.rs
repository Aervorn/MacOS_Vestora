use chrono::{NaiveDate, Utc};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::str::FromStr;
use vestora_core::atelier::{self, Order, Settings, Workshop};
use vestora_core::dashboard::Market;
use vestora_core::demo;
use vestora_core::market::Quote;

fn number(text: &str) -> Decimal {
    Decimal::from_str(text).unwrap()
}

fn market(price: Decimal) -> Market {
    Market {
        quote: Some(Quote {
            price,
            previous_close: None,
            market_open: None,
        }),
        eur_per_usd: Some(dec!(0.9)),
        history: Vec::new(),
    }
}

fn today() -> NaiveDate {
    NaiveDate::from_ymd_opt(2026, 12, 13).unwrap()
}

fn with(price: Decimal, settings: Settings) -> Workshop {
    atelier::build(
        &demo::payload(today()),
        &market(price),
        &Utc,
        today(),
        &settings,
    )
    .unwrap()
    .unwrap()
}

fn run(quantity: Option<u32>, price: Decimal, order: Order) -> Workshop {
    with(
        price,
        Settings {
            quantity,
            order,
            ..Settings::default()
        },
    )
}

fn hundred() -> Settings {
    Settings {
        quantity: Some(100),
        ..Settings::default()
    }
}

#[test]
fn du_brut_au_net() {
    let w = run(Some(100), dec!(300), Order::Old);
    assert_eq!(w.available, 205);
    assert_eq!(number(&w.gross), dec!(27000));
    let parts = number(&w.income_tax) + number(&w.social_charges) + number(&w.high_income);
    assert!((parts - number(&w.tax)).abs() <= dec!(0.02));
    assert!((number(&w.gross) - number(&w.tax) - number(&w.net)).abs() <= dec!(0.02));
    let sold: Decimal = w.lots.iter().map(|l| number(&l.sold)).sum();
    assert_eq!(sold, dec!(100));
    assert_eq!(w.split.unwrap().first, "50");
}

#[test]
fn courbe_et_bornes() {
    let w = run(Some(10_000), dec!(300), Order::Old);
    assert_eq!(w.quantity, "205");
    assert_eq!(w.curve.first().unwrap().quantity, 0);
    assert_eq!(w.curve.last().unwrap().quantity, 205);
    assert_eq!(w.curve.last().unwrap().net, w.net);
    assert!(w.curve.len() <= 201);
    assert_eq!(w.threshold_quantity, None);
    assert!(run(Some(1), dec!(300), Order::Old).split.is_none());
}

#[test]
fn seuil_et_ordre_des_lots() {
    // Cours élevé sans effet sur le seuil : il porte sur la valeur au vesting.
    let low = run(None, dec!(300), Order::Low);
    let high = run(None, dec!(300), Order::High);
    let first = |w: &Workshop| number(&w.lots[0].vest_value_eur);
    assert!(first(&low) <= first(&high));
    assert_eq!(low.net, high.net);
}

#[test]
fn sans_cours() {
    let build = |settings: &Settings| {
        atelier::build(
            &demo::payload(today()),
            &Market::default(),
            &Utc,
            today(),
            settings,
        )
        .unwrap()
    };
    assert!(build(&Settings::default()).is_none());
    // Un cours et un taux saisis suffisent.
    let typed = Settings {
        price_usd: Some(dec!(300)),
        eur_per_usd: Some(dec!(0.9)),
        ..hundred()
    };
    assert_eq!(number(&build(&typed).unwrap().gross), dec!(27000));
}

#[test]
fn net_vise() {
    let target = |net: Decimal| {
        with(
            dec!(300),
            Settings {
                target_net: Some(net),
                ..Settings::default()
            },
        )
    };
    let w = target(dec!(5000));
    assert!(number(&w.net) >= dec!(5000));
    let one_less = run(
        Some(w.quantity.parse::<u32>().unwrap() - 1),
        dec!(300),
        Order::Old,
    );
    assert!(number(&one_less.net) < dec!(5000));
    let too_much = target(dec!(10_000_000));
    assert_eq!(too_much.quantity, "0");
    assert!(too_much.warnings.iter().any(|m| m.contains("atteignable")));
}

#[test]
fn choix_manuel() {
    // Les identifiants des lots changent à chaque portefeuille de démonstration : un seul ici.
    let payload = demo::payload(today());
    let build = |settings: &Settings| {
        atelier::build(&payload, &market(dec!(300)), &Utc, today(), settings)
            .unwrap()
            .unwrap()
    };
    let lot = build(&Settings::default()).lots[1].id;
    let w = build(&Settings {
        order: Order::Manual,
        manual: [(lot, dec!(7))].into(),
        ..Settings::default()
    });
    assert_eq!(w.quantity, "7");
    assert_eq!(number(&w.gross), dec!(1890));
    assert_eq!(w.lots.iter().filter(|l| l.sold != "0").count(), 1);
    assert!(w.orders.is_empty());
}

#[test]
fn frais_et_rapatriement() {
    let base = with(dec!(300), hundred());
    let fees = with(
        dec!(300),
        Settings {
            fees_usd: Some(dec!(100)),
            other_fees_eur: Some(dec!(10)),
            ..hundred()
        },
    );
    assert_eq!(number(&fees.fees), dec!(100));
    assert!(number(&fees.net) < number(&base.net));
    let later = with(
        dec!(300),
        Settings {
            repatriation_rate: Some(dec!(0.95)),
            ..hundred()
        },
    );
    // 100 actions × 300 $ × (0,95 − 0,90)
    assert_eq!(number(&later.fx_gain), dec!(1500));
    assert_eq!(later.net, base.net);
    assert_eq!(number(&later.received), number(&base.net) + dec!(1500));
}

#[test]
fn date_de_vente() {
    let w = with(
        dec!(300),
        Settings {
            sale_date: NaiveDate::from_ymd_opt(2027, 1, 10),
            ..Settings::default()
        },
    );
    assert_eq!(w.year, 2027);
    // Le vesting du 15 décembre 2026 est passé à cette date, mais son cours n'est pas encore connu.
    assert_eq!(w.available, 205);
    assert!(w.warnings.iter().any(|m| m.contains("est exclu")));
    assert_eq!(w.orders.len(), 3);
}

#[test]
fn foyer_absent_repris_de_l_annee_precedente() {
    // 2027 n'a pas de fiche : le revenu vient des cases de 2026, et c'est dit.
    let w = with(
        dec!(300),
        Settings {
            sale_date: NaiveDate::from_ymd_opt(2027, 1, 10),
            ..hundred()
        },
    );
    assert!(w.warnings.iter().any(|m| m.contains("est repris")));
    assert!(!w.warnings.iter().any(|m| m.contains("sous-estimé")));
    assert!(number(&w.income_tax) > dec!(0));
}

#[test]
fn moins_values_reportees_une_seule_fois() {
    let mut payload = demo::payload(today());
    let profile = payload
        .tax_profiles
        .iter_mut()
        .find(|p| p.year == 2026)
        .unwrap();
    profile.carried_losses.0 = dec!(1000);
    let mut next = profile.clone();
    let split = |payload: &_| {
        atelier::build(payload, &market(dec!(300)), &Utc, today(), &hundred())
            .unwrap()
            .unwrap()
            .split
            .unwrap()
            .net
    };
    let borrowed = split(&payload);
    // Même foyer l'année suivante, mais les moins-values ont servi à la première vente.
    next.year = 2027;
    next.carried_losses.0 = dec!(0);
    payload.tax_profiles.push(next);
    assert_eq!(borrowed, split(&payload));
}

#[test]
fn messages_sans_nombre_d_actions() {
    let too_many = run(Some(10_000), dec!(300), Order::Old);
    assert!(too_many.warnings.iter().any(|m| m.contains("maximum")));
    assert!(too_many.warnings.iter().all(|m| !m.contains("205")));
}
