use chrono::{NaiveDate, Utc};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::str::FromStr;
use vestora_core::backup::portfolio::household_of;
use vestora_core::declaration_import::{self as import, Notice};
use vestora_core::edition::{self, BracketInput, Change, ProfileField, RulesInput};
use vestora_core::{demo, fiscal};

fn today() -> NaiveDate {
    NaiveDate::from_ymd_opt(2026, 12, 13).unwrap()
}

fn d(value: &str) -> Decimal {
    Decimal::from_str(value).unwrap()
}

#[test]
fn ecrans_de_la_demonstration() {
    let payload = demo::payload(today());
    let tax = fiscal::tax(&payload, &Utc, today(), None).unwrap();
    assert_eq!(tax.year, 2025);
    assert_eq!(tax.years, [2024, 2025]);
    assert!(tax.issues.is_empty());
    let sum: Decimal = tax.composition.iter().map(|s| d(&s.value)).sum();
    assert!((sum - d(&tax.figures.gross)).abs() <= dec!(0.05));
    let income = fiscal::income(&payload, &Utc, today(), None).unwrap();
    assert_eq!(income.year, 2025);
    assert!(income.box_count == 7 && income.comparison.is_none());
}

#[test]
fn saisie_du_foyer_des_cases_et_de_l_avis() {
    let mut payload = demo::payload(today());
    let mut apply = |change| edition::apply(&mut payload, change, &Utc);
    apply(Change::SaveBox {
        year: 2027,
        code: " 9zz ".into(),
        amount: dec!(10),
        custom_kind: Some("otherIncome".into()),
        note: "Divers".into(),
    })
    .unwrap();
    // Corriger le montant garde le rôle et l'intitulé.
    apply(Change::SaveBox {
        year: 2027,
        code: "9ZZ".into(),
        amount: dec!(20),
        custom_kind: None,
        note: String::new(),
    })
    .unwrap();
    assert!(apply(Change::SaveBox {
        year: 2027,
        code: "3VG".into(),
        amount: dec!(1),
        custom_kind: None,
        note: String::new(),
    })
    .is_err());
    apply(Change::ApplyNotice {
        year: 2026,
        notice: Notice {
            reference_income: Some(dec!(123456)),
            ..Default::default()
        },
    })
    .unwrap();
    apply(Change::SetProfile {
        year: 2027,
        field: ProfileField::Parts,
        value: Some(dec!(3)),
    })
    .unwrap();

    let screen = fiscal::income(&payload, &Utc, today(), Some(2027)).unwrap();
    let entry = &screen.sections[0].boxes[0];
    assert_eq!(
        (entry.label.as_str(), entry.amount.as_str()),
        ("Divers", "20")
    );
    assert_eq!(screen.household.parts, "3");
    assert_eq!(screen.household.children, 1);
    assert_eq!(
        screen.household.prior_reference_income1.as_deref(),
        Some("123456")
    );
    assert!(screen.years.contains(&2027));
    let compared = fiscal::income(&payload, &Utc, today(), Some(2026)).unwrap();
    assert_eq!(
        compared.comparison.unwrap()[7].notice.as_deref(),
        Some("123456")
    );

    let read = import::declaration("1AJ Salaires : 50000\n3VG Plus-value : 100\n");
    let preview = fiscal::preview_declaration(&payload, &read, 2025);
    assert!(preview.boxes[0].previous.is_some() && !preview.boxes[0].new);
    assert_eq!(preview.skipped.len(), 1);
}

#[test]
fn parametres_modifies_puis_relus() {
    let mut payload = demo::payload(today());
    let rules = |cap: Option<Decimal>| RulesInput {
        brackets: vec![
            BracketInput {
                up_to: cap,
                percent: dec!(0),
            },
            BracketInput {
                up_to: None,
                percent: dec!(30),
            },
        ],
        quotient_cap: dec!(1807),
        threshold: dec!(300000),
        allowance_percent: dec!(50),
        social_patrimony_percent: dec!(18.6),
        social_activity_percent: dec!(9.7),
        salary_contribution_percent: dec!(10),
        flat_tax_percent: dec!(12.8),
        cdhr_percent: None,
    };
    let change = |input| Change::SaveRules {
        year: 2025,
        rules: input,
        today: today(),
    };
    assert!(edition::apply(&mut payload, change(rules(None)), &Utc).is_err());
    edition::apply(&mut payload, change(rules(Some(dec!(10000)))), &Utc).unwrap();
    let screen = fiscal::tax(&payload, &Utc, today(), Some(2025)).unwrap();
    assert_eq!(screen.rules.brackets.len(), 2);
    assert_eq!(screen.rules.social_patrimony_percent, "18.6");
    assert_eq!(screen.rules.cdhr_percent, None);
    assert_eq!(screen.rules.updated, Some(today()));
    assert_eq!(screen.default_rules.brackets.len(), 5);
}

/// L'interface envoie les changements en JSON : les nombres doivent survivre à la lecture de l'enum.
#[test]
fn changements_recus_en_json() {
    let mut payload = demo::payload(today());
    for json in [
        r#"{"kind":"setProfile","year":2025,"field":"parts","value":"3"}"#,
        r#"{"kind":"applyDeclaration","year":2025,"boxes":[{"code":"1AJ","amount":50000,"note":""}],"advanceReceived":"700","children":2,"replace":false}"#,
        r#"{"kind":"applyNotice","year":2025,"notice":{"referenceIncome":123456,"totalDue":12.5}}"#,
        r#"{"kind":"addSchedule","grantId":"00000000-0000-0000-0000-000000000000","total":"10","firstDate":"2027-01-15","firstPercent":"25","quarters":12}"#,
    ] {
        let value: serde_json::Value = serde_json::from_str(json).unwrap();
        let change: Change =
            serde_json::from_value(value).unwrap_or_else(|e| panic!("{json} : {e}"));
        let result = edition::apply(&mut payload, change, &Utc);
        assert!(result.is_ok() || json.contains("addSchedule"), "{result:?}");
    }
}

#[test]
fn revenu_de_reference_relu_dans_l_avis() {
    let mut payload = demo::payload(today());
    let mut notice = |income| {
        edition::apply(
            &mut payload,
            Change::ApplyNotice {
                year: 2024,
                notice: Notice {
                    reference_income: Some(income),
                    ..Default::default()
                },
            },
            &Utc,
        )
        .unwrap();
        // Une modification de l'année suivante ne fige pas la valeur de l'avis.
        edition::apply(
            &mut payload,
            Change::SetProfile {
                year: 2025,
                field: ProfileField::Parts,
                value: Some(dec!(3)),
            },
            &Utc,
        )
        .unwrap();
        payload.clone()
    };
    notice(dec!(90000));
    let payload = notice(dec!(95000));
    let screen = fiscal::income(&payload, &Utc, today(), Some(2025)).unwrap();
    assert_eq!(
        screen.household.prior_reference_income1.as_deref(),
        Some("95000")
    );
    // Le simulateur et le tableau de bord partent du même foyer que l'écran Fiscalité.
    let household = household_of(&payload, 2025).unwrap();
    assert_eq!(household.prior_reference_incomes, [dec!(95000)]);
}

#[test]
fn annee_sans_fiche_reprend_le_foyer_precedent() {
    let payload = demo::payload(today());
    let previous = household_of(&payload, 2026).unwrap();
    let next = household_of(&payload, 2027).unwrap();
    assert!(next.net_taxable_income > dec!(0));
    assert_eq!(next.net_taxable_income, previous.net_taxable_income);
    assert_eq!(
        (next.parts, next.is_couple, next.children),
        (previous.parts, true, 1)
    );
    assert_eq!(next.withholding_paid, dec!(0));
}

#[test]
fn role_d_une_case_garde_apres_un_nouvel_import() {
    let mut payload = demo::payload(today());
    edition::apply(
        &mut payload,
        Change::SaveBox {
            year: 2025,
            code: "9ZZ".into(),
            amount: dec!(10),
            custom_kind: Some("otherIncome".into()),
            note: "Divers".into(),
        },
        &Utc,
    )
    .unwrap();
    for replace in [false, true] {
        let read = import::declaration("1AJ Salaires : 50000\n9ZZ Divers : 30\n");
        edition::apply(
            &mut payload,
            Change::ApplyDeclaration {
                year: 2025,
                boxes: read.boxes,
                advance_received: None,
                children: None,
                replace,
            },
            &Utc,
        )
        .unwrap();
        let screen = fiscal::income(&payload, &Utc, today(), Some(2025)).unwrap();
        assert_eq!(screen.summary.other_income.as_deref(), Some("30"));
    }
}
