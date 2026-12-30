//! Montants fictifs, mise en page des documents d'impots.gouv.fr. Portés depuis l'app Swift.

use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use vestora_core::declaration::{BoxKind, DeclarationSummary};
use vestora_core::declaration_import::{self as import};
use vestora_core::rules::{Household, TaxRules};
use vestora_core::tax_engine::{self, SoldShares};

const DECLARATION: &str = "Déclaration des revenus 2024 (2042 / 2042 C / 2042 RICI)
Nombre d’enfants non mariés de moins de 18 ans (nés du 1.1.2006 au 31.12.2024) ou
handicapés quel que soit l’âge . . . . . . . . . . . F 2
Traitements, salaires
1AJ Salaires - Déclarant 1 : 80000
1BJ Salaires - Déclarant 2 : 10000
Salaires, gains d'actionnariat salarié
1TT Gains de levée d'option à compter du 28/09/2012 - Déclarant 1 : 20000
1TZ Gain d'acquisition d'actions gratuites à compter du 08/08/2015 : 150000
1WZ Abattement de 50% sur actions attribuées à compter du 01/01/2018 : 150000
2TS Autres revenus distribués et assimilés (12,8 % ou option) : 10000
2TR Produits de placement à revenu fixe sans abattement : 2000
2BH RCM déjà soumis aux prélèvements sociaux avec CSG déductible : 1000
2CK Crédit d'impôt prélèvement forfaitaire déjà versé : 100
3VG Plus-value sans application d'abattement : 50000
7UD Dons aux personnes en difficulté : 200
7GA Frais de garde - 1er enfant de moins de 6 ans : 4000
7GB Frais de garde - 2ème enfant de moins de 6 ans : 2000
8HV RAS sur salaires et pensions - Déclarant 1 : 9000
Avance de 60 % de réductions et crédits d'impôt versée en début d'année sur votre compte bancaire :
Déclarant 1 : 700 / Déclarant 2 : 650
Informations connues de l'administration avant modifications éventuelles par le déclarant
1AJ) Salaires - Déclarant 1
12345678900000 - EMPLOYEUR : 80000 euros
";

fn summary() -> DeclarationSummary {
    let boxes: Vec<_> = import::declaration(DECLARATION)
        .boxes
        .iter()
        .map(|b| (b.kind(), b.amount))
        .collect();
    DeclarationSummary::compute(&boxes, &TaxRules::defaults(2024))
}

#[test]
fn lecture_de_la_declaration() {
    let result = import::declaration(DECLARATION);
    let codes: Vec<_> = result.boxes.iter().map(|b| b.code.as_str()).collect();
    assert_eq!(
        codes,
        ["1AJ", "1BJ", "2TS", "2TR", "2BH", "2CK", "7UD", "7GA", "7GB", "8HV"]
    );
    let skipped: Vec<_> = result
        .skipped_share_boxes
        .iter()
        .map(|b| b.code.as_str())
        .collect();
    assert_eq!(skipped, ["1TT", "1TZ", "1WZ", "3VG"]);
    assert_eq!(result.boxes[0].amount, dec!(80000));
    assert_eq!(result.advance_received, Some(dec!(1350)));
    assert_eq!(result.children, Some(2));
    assert_eq!(import::year(DECLARATION), Some(2024));
}

/// Case créée pour les dons faits à partir du 14 octobre 2025.
#[test]
fn case_7uq_importee() {
    let text = "Déclaration des revenus 2025
7UD Dons aux personnes en difficulté : 600
7UQ Dons aux personnes en difficulté à compter du 14.10.2025 : 1000
";
    let boxes = import::declaration(text).boxes;
    assert_eq!(boxes.len(), 2);
    assert!(boxes[1].known());
    assert_eq!(boxes[1].kind(), BoxKind::DonationHardshipLate);
    assert_eq!(boxes[1].amount, dec!(1000));
}

#[test]
fn ce_que_donnent_les_cases() {
    let s = summary();
    let rules = TaxRules::defaults(2024);
    assert_eq!(
        (s.salary1_deduction, s.salary2_deduction),
        (dec!(8000), dec!(1000))
    );
    assert_eq!(s.net_taxable_income(), dec!(81000));
    assert_eq!((s.flat_income, s.social_base()), (dec!(12000), dec!(11000)));
    assert_eq!(s.childcare, [dec!(4000), dec!(2000)]);
    assert_eq!(s.withholding, dec!(9000));
    assert_eq!(
        DeclarationSummary::salary_deduction(dec!(3000), &rules),
        dec!(495)
    );
    assert_eq!(
        DeclarationSummary::salary_deduction(dec!(300), &rules),
        dec!(300)
    );
    assert_eq!(
        DeclarationSummary::salary_deduction(dec!(200000), &rules),
        dec!(14171)
    );
    assert_eq!(
        BoxKind::from_name("homeAdvance"),
        Some(BoxKind::HomeAdvance)
    );
}

#[test]
fn avis_estime_avec_les_cases() {
    let rules = TaxRules::defaults(2024);
    let s = summary();
    let mut household = Household::new(s.net_taxable_income(), dec!(3), true);
    household.declaration = Some(s);
    household.children = 2;
    household.advance_received = dec!(1350);
    let sales = [SoldShares {
        quantity: dec!(1000),
        vest_value_eur: dec!(320),
        sale_price_eur: dec!(370),
        ..Default::default()
    }];
    let result = tax_engine::compute(&sales, &household, &rules);
    assert_eq!(result.salary_deduction_on_gain, dec!(2000));
    assert_eq!(result.taxable_acquisition_gain(), dec!(168000));
    let notice = tax_engine::notice(&result, &household, &rules);
    assert_eq!(notice.taxable_income, dec!(249000));
    assert_eq!(notice.reductions_used, dec!(150));
    assert_eq!(notice.flat_tax, dec!(7936));
    assert_eq!(notice.credits, dec!(2850));
    assert_eq!(notice.withholding_paid, dec!(9000));
    assert_eq!(notice.advances, dec!(1350));
    assert_eq!(
        notice.social_charges,
        dec!(361000) * dec!(0.172) + dec!(20000) * dec!(0.197)
    );
    assert_eq!(notice.reference_income, dec!(461000));
}

#[test]
fn lecture_de_l_avis() {
    let text = "Impôt et prélèvements sociaux sur les revenus de 2024
Revenu imposable...............................................                 249000
Impôt sur les revenus soumis au barème 14                                *        58000
Total des réductions d'impôt 20..........................              -       150
Impôt proportionnel................................................     +        7936
Total de l'impôt sur le revenu net...........................                 62186
Total des prélèvements sociaux nets................                          66032
TOTAL DE VOTRE IMPOSITION NETTE RESTANT A PAYER                               120000
Revenu fiscal de référence 25..............................                 461000
";
    let n = import::notice(text);
    let values = [
        n.taxable_income,
        n.progressive_tax,
        n.reductions,
        n.flat_tax,
        n.net_income_tax,
        n.social_charges,
        n.total_due,
        n.reference_income,
    ];
    let expected = [249000, 58000, 150, 7936, 62186, 66032, 120000, 461000];
    assert_eq!(values.map(Option::unwrap), expected.map(Decimal::from));
    let json = serde_json::to_vec(&n).unwrap();
    assert_eq!(serde_json::from_slice::<import::Notice>(&json).unwrap(), n);
}

#[test]
fn lecture_du_bareme_officiel() {
    let html = r#"<p>Le barème est fixé par la loi de finances pour 2026.</p>
<table><caption><span>Tableau - Barème progressif applicable aux revenus de 2025</span></caption>
<tbody><tr><td><p>Jusqu'à <span class="sp-prix">11&nbsp;600&nbsp;€</span></p></td><td><span>0&nbsp;%</span></td></tr>
<tr><td><p>De <span>11&nbsp;601&nbsp;€</span> à&nbsp; <span>29&nbsp;579&nbsp;€</span></p></td><td><span>11&nbsp;%</span></td></tr>
<tr><td><p>De&nbsp;<span>29&nbsp;580&nbsp;€</span> à &nbsp;<span>84&nbsp;577&nbsp;€</span></p></td><td><span>30&nbsp;%</span></td></tr>
<tr><td><p>De&nbsp;<span>84&nbsp;578&nbsp;€</span> à <span>181&nbsp;917&nbsp;€</span></p></td><td><span>41&nbsp;%</span></td></tr>
<tr><td><p>Plus de <span>181&nbsp;917&nbsp;€</span></p></td><td><span>45&nbsp;%</span></td></tr></tbody></table>"#;
    let result = import::bareme(html).unwrap();
    assert_eq!(result.year, 2025);
    assert_eq!(result.brackets, TaxRules::defaults(2025).brackets);
}
