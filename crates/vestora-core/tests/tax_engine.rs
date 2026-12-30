mod common;
use common::*;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use uuid::Uuid;
use vestora_core::declaration::{BoxKind, DeclarationSummary};
use vestora_core::rules::{Household, TaxRules};
use vestora_core::tax_engine::*;
use vestora_core::tax_year::{self, SaleFacts, SaleFactsLine};

fn rules2025() -> TaxRules {
    TaxRules::defaults(2025)
}

fn sold(quantity: Decimal, vest: Decimal, price: Decimal) -> SoldShares {
    SoldShares {
        quantity,
        vest_value_eur: vest,
        sale_price_eur: price,
        fees_eur: dec!(0),
    }
}

/// Exemple chiffré du document de cadrage.
#[test]
fn exemple_du_cadrage() {
    let rate = dec!(1) / dec!(1.15);
    let sales = [
        sold(dec!(100), dec!(180) / dec!(1.08), dec!(300) * rate),
        sold(dec!(100), dec!(320) / dec!(1.10), dec!(300) * rate),
    ];
    let r = compute(
        &sales,
        &Household::new(dec!(120000), dec!(2), true),
        &rules2025(),
    );
    assert!(approx(r.gross_proceeds, dec!(52173.91)));
    assert!(approx(r.losses_on_acquisition_gain, dec!(3003.95)));
    assert!(approx(r.acquisition_gain, dec!(42753.62)));
    assert!(approx(r.capital_gain, dec!(9420.29)));
    assert!(approx(r.progressive_tax, dec!(6413.04)));
    assert!(approx(r.social_patrimony, dec!(9704.35)));
    assert!(approx(r.flat_tax, dec!(1205.80)));
    assert_eq!(r.cehr, dec!(0));
    assert_eq!(r.cdhr, dec!(0));
    assert!(approx(r.total_tax(), dec!(17323.19)));
    assert!(approx(r.net_proceeds(), dec!(34850.72)));
    assert!(approx(r.declaration_gain_after_allowance(), dec!(21376.81)));
    assert!(approx(r.declaration_allowance(), dec!(21376.81)));
}

#[test]
fn seuil_de_300000_euros() {
    let r = compute(
        &[sold(dec!(1000), dec!(400), dec!(400))],
        &Household::new(dec!(50000), dec!(1), false),
        &rules2025(),
    );
    assert_eq!(r.acquisition_gain_under_threshold, dec!(300000));
    assert_eq!(r.acquisition_gain_over_threshold, dec!(100000));
    assert_eq!(r.allowance, dec!(150000));
    assert_eq!(r.capital_gain, dec!(0));
    assert!(approx(r.progressive_tax, dec!(103419.85)));
    assert!(approx(r.social_patrimony, dec!(300000) * dec!(0.186)));
    assert!(approx(r.social_activity, dec!(9700)));
    assert!(approx(r.salary_contribution, dec!(10000)));
    assert!(approx(r.cehr, dec!(6000)));
    assert_eq!(r.cdhr, dec!(0));
    assert_eq!(r.marginal_rate, dec!(0.45));
}

#[test]
fn vente_sous_la_valeur_au_vesting() {
    let mut line = sold(dec!(1), dec!(300), dec!(250));
    line.fees_eur = dec!(10);
    let r = compute(
        &[line],
        &Household::new(dec!(0), dec!(1), false),
        &rules2025(),
    );
    assert_eq!(r.losses_on_acquisition_gain, dec!(60));
    assert_eq!(r.acquisition_gain, dec!(240));
    assert_eq!(r.capital_gain, dec!(0));
}

#[test]
fn moins_values_reportees() {
    let mut h = Household::new(dec!(0), dec!(1), false);
    h.carried_losses = dec!(200);
    let r = compute(&[sold(dec!(10), dec!(100), dec!(150))], &h, &rules2025());
    assert_eq!(r.capital_gain_gross, dec!(500));
    assert_eq!(r.carried_losses_used, dec!(200));
    assert_eq!(r.capital_gain, dec!(300));
}

#[test]
fn plafonnement_du_quotient_familial() {
    let h = Household::new(dec!(0), dec!(3), true);
    let rules = rules2025();
    assert!(approx(
        progressive_tax(dec!(200000), &h, &rules),
        dec!(45987.04)
    ));
    assert!(approx(
        dec!(3) * bracket_tax(dec!(200000) / dec!(3), &rules.brackets),
        dec!(39311.97)
    ));
}

#[test]
fn cehr_seuils_personne_seule_et_couple() {
    let single = Household::new(dec!(0), dec!(1), false);
    let couple = Household::new(dec!(0), dec!(2), true);
    let rules = rules2025();
    assert_eq!(cehr(dec!(300000), &single, &rules), dec!(1500));
    assert_eq!(cehr(dec!(600000), &single, &rules), dec!(11500));
    assert_eq!(cehr(dec!(700000), &couple, &rules), dec!(6000));
}

#[test]
fn parametres_par_annee() {
    assert_eq!(TaxRules::defaults(2024).social_rate_patrimony, dec!(0.172));
    assert_eq!(TaxRules::defaults(2024).cdhr_rate, None);
    assert!(!TaxRules::defaults(2024).is_provisional);
    assert!(TaxRules::defaults(2023).is_provisional);
    assert!(!rules2025().is_provisional);
    assert_eq!(rules2025().quotient_cap_per_half_part, dec!(1807));
    let r = TaxRules::defaults(2026);
    assert!(r.is_provisional);
    assert_eq!(r.year, 2026);
    assert_eq!(r.brackets, rules2025().brackets);
}

#[test]
fn preparation_des_ventes_de_l_annee() {
    let a = lot(
        Some(day(2021, 3, 15)),
        day(2023, 3, 15),
        dec!(100),
        Some(dec!(80)),
        Some(dec!(0.9)),
    );
    let b = lot(
        Some(day(2021, 3, 15)),
        day(2023, 6, 15),
        dec!(100),
        None,
        None,
    );
    let sale = |date, price, rate, fees_usd, other, lines| SaleFacts {
        id: Uuid::new_v4(),
        date,
        price_usd: price,
        eur_per_usd: rate,
        fees_usd,
        other_fees_eur: other,
        lines,
    };
    let line = |l: &vestora_core::positions::LotFacts, q| SaleFactsLine {
        lot: l.clone(),
        raw_quantity: q,
    };
    let sales = [
        sale(
            day(2025, 5, 15),
            dec!(200),
            dec!(0.88),
            dec!(10),
            dec!(2),
            vec![line(&a, dec!(30)), line(&b, dec!(10))],
        ),
        sale(
            day(2025, 8, 1),
            dec!(0),
            dec!(0),
            dec!(0),
            dec!(0),
            vec![line(&a, dec!(5))],
        ),
        sale(
            day(2024, 8, 22),
            dec!(150),
            dec!(0.9),
            dec!(0),
            dec!(0),
            vec![line(&a, dec!(5))],
        ),
    ];
    let p = tax_year::prepare(&sales, 2025, &[]);
    assert_eq!(p.included_sales, 1);
    assert_eq!(p.shares.len(), 1);
    assert_eq!(p.issues.len(), 2);
    assert_eq!(p.shares[0].quantity, dec!(30));
    assert_eq!(p.shares[0].vest_value_eur, dec!(72));
    assert_eq!(p.shares[0].sale_price_eur, dec!(176));
    assert!(approx(p.shares[0].fees_eur, dec!(8.1)));
}

#[test]
fn avis_d_imposition_estime() {
    let mut h = Household::new(dec!(80000), dec!(2), true);
    h.tax_reductions = dec!(500);
    h.tax_credits = dec!(1750);
    h.withholding_paid = dec!(9000);
    let rules = rules2025();
    let r = compute(&[sold(dec!(100), dec!(200), dec!(250))], &h, &rules);
    let n = notice(&r, &h, &rules);
    let without = progressive_tax(dec!(80000), &h, &rules);
    assert!((n.gross_income_tax() - (without + r.progressive_tax + r.flat_tax)).abs() <= dec!(1));
    assert_eq!(n.reductions_used, dec!(500));
    assert!(!n.reductions_capped);
    assert!(approx(
        n.net_income_tax(),
        n.gross_income_tax() - dec!(2250)
    ));
    assert!(approx(n.total(), n.net_income_tax() + r.social_charges()));
    assert!(approx(n.balance(), n.total() - dec!(9000)));
}

#[test]
fn reductions_limitees_a_l_impot() {
    let mut h = Household::new(dec!(10000), dec!(1), false);
    h.tax_reductions = dec!(300);
    h.tax_credits = dec!(100);
    let rules = rules2025();
    let n = notice(&compute(&[], &h, &rules), &h, &rules);
    assert_eq!(n.gross_income_tax(), dec!(0));
    assert_eq!(n.reductions_used, dec!(0));
    assert!(n.reductions_capped);
    assert_eq!(n.balance(), dec!(-100));
}

#[test]
fn systeme_du_quotient() {
    let h = Household::new(dec!(0), dec!(1), false);
    let rules = rules2025();
    let r = compute(&[sold(dec!(1000), dec!(80), dec!(80))], &h, &rules);
    let e = quotient(
        &r,
        &h,
        &rules,
        &[Some(dec!(30000)), Some(dec!(35000)), None],
    );
    assert_eq!(e.exceptional_income, dec!(40000));
    assert!(approx(e.tax_without, dec!(5103.99)));
    assert_eq!(e.tax_with, dec!(0));
    assert!(approx(e.savings(), dec!(5103.99)));
    assert_eq!(e.average_prior_income, None);
    let c = quotient(
        &r,
        &h,
        &rules,
        &[Some(dec!(30000)), Some(dec!(36000)), Some(dec!(39000))],
    );
    assert_eq!(c.average_prior_income, Some(dec!(35000)));
    assert_eq!(c.exceeds_average(), Some(true));
}

/// Nouveau : non couvert par les tests Swift du moteur.
#[test]
fn cases_de_la_declaration() {
    let rules = rules2025();
    let s = DeclarationSummary::compute(
        &[
            (BoxKind::Salary1, dec!(60000)),
            (BoxKind::Salary2, dec!(3000)),
            (BoxKind::Deduction, dec!(1000)),
            (BoxKind::FlatIncome, dec!(500)),
            (BoxKind::AlreadySocial, dec!(800)),
        ],
        &rules,
    );
    assert_eq!(s.salary1_deduction, dec!(6000));
    assert_eq!(s.salary2_deduction, dec!(509));
    assert_eq!(s.net_taxable_income(), dec!(55491));
    assert_eq!(s.social_base(), dec!(0));
}

/// Réductions retenues pour des dons aux personnes en difficulté (cases 7UD et 7UQ), avec un impôt et un
/// revenu suffisants.
fn hardship_reduction(year: i32, early: Decimal, late: Decimal) -> Decimal {
    let rules = TaxRules::defaults(year);
    let kind = |code| BoxKind::of_code(code).unwrap();
    let s = DeclarationSummary::compute(
        &[
            (BoxKind::Salary1, dec!(80000)),
            (kind("7UD"), early),
            (kind("7UQ"), late),
        ],
        &rules,
    );
    let mut h = Household::new(s.net_taxable_income(), dec!(1), false);
    h.declaration = Some(s);
    notice(&compute(&[], &h, &rules), &h, &rules).reductions_used
}

/// BOI-IR-RICI-250-30 : 75 % jusqu'au plafond, 66 % au-delà.
#[test]
fn plafond_des_dons_a_75_pour_cent() {
    let none = dec!(0);
    assert_eq!(hardship_reduction(2024, dec!(2000), none), dec!(1410));
    assert_eq!(hardship_reduction(2026, dec!(1000), none), dec!(750));
    assert_eq!(hardship_reduction(2026, dec!(2000), none), dec!(1500));
    assert_eq!(hardship_reduction(2026, dec!(2500), none), dec!(1830));
}

/// 2025 : 2 000 € sur l'année, dont 1 000 € au plus jusqu'au 13 octobre.
#[test]
fn double_plafond_des_dons_de_2025() {
    let none = dec!(0);
    assert_eq!(hardship_reduction(2025, dec!(2000), none), dec!(1410));
    assert_eq!(hardship_reduction(2025, none, dec!(2000)), dec!(1500));
    assert_eq!(hardship_reduction(2025, dec!(600), dec!(1000)), dec!(1200));
    // 1 000 + 1 000 à 75 %, le reste (500 + 500) à 66 %.
    assert_eq!(hardship_reduction(2025, dec!(1500), dec!(1500)), dec!(2160));
}
