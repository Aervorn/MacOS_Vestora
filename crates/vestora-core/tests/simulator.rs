mod common;
use common::*;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use vestora_core::rules::{Household, TaxRules};
use vestora_core::simulator::*;
use vestora_core::tax_engine::SoldShares;

/// Deux lots cessibles (270 € et 450 € au vesting) et un lot encore conservé.
fn lots() -> Vec<SellableLot> {
    let g = Some(day(2022, 3, 15));
    let portfolio: Vec<PortfolioLot> = [
        lot(
            g,
            day(2023, 3, 15),
            dec!(100),
            Some(dec!(300)),
            Some(dec!(0.9)),
        ),
        lot(
            g,
            day(2024, 3, 15),
            dec!(50),
            Some(dec!(500)),
            Some(dec!(0.9)),
        ),
        lot(
            Some(day(2025, 3, 15)),
            day(2026, 3, 15),
            dec!(50),
            Some(dec!(400)),
            Some(dec!(0.9)),
        ),
    ]
    .into_iter()
    .map(|lot| PortfolioLot {
        lot,
        grant_label: "n° 1".into(),
    })
    .collect();
    sellable_lots(&portfolio, &[], &[], day(2026, 11, 4))
}

fn household() -> Household {
    Household::new(dec!(100000), dec!(2), true)
}

fn context<'a>(
    year_sales: &'a [SoldShares],
    household: &'a Household,
    rules: &'a TaxRules,
) -> SaleContext<'a> {
    SaleContext {
        price_usd: dec!(400),
        eur_per_usd: dec!(0.9),
        fees_usd: dec!(0),
        other_fees_eur: dec!(0),
        year_sales,
        household,
        rules,
    }
}

fn quantities(a: &[(SellableLot, Decimal)]) -> Vec<Decimal> {
    a.iter().map(|x| x.1).collect()
}

#[test]
fn lots_cessibles_seulement() {
    let l = lots();
    assert_eq!(l.len(), 2);
    assert_eq!(
        l.iter().map(|x| x.available).collect::<Vec<_>>(),
        [dec!(100), dec!(50)]
    );
}

#[test]
fn ordre_des_lots() {
    let l = lots();
    let oldest = allocate(dec!(120), &l, LotOrder::OldestFirst);
    assert_eq!(quantities(&oldest), [dec!(100), dec!(20)]);
    assert_eq!(oldest[0].0.vest_value_eur, Some(dec!(270)));
    let highest = allocate(dec!(120), &l, LotOrder::HighestVestValueFirst);
    assert_eq!(quantities(&highest), [dec!(50), dec!(70)]);
    assert_eq!(highest[0].0.vest_value_eur, Some(dec!(450)));
    let all = allocate(dec!(500), &l, LotOrder::OldestFirst);
    assert_eq!(all.iter().map(|x| x.1).sum::<Decimal>(), dec!(150));
}

#[test]
fn impot_marginal_de_la_vente() {
    let (h, rules) = (household(), TaxRules::defaults(2026));
    let allocation = allocate(dec!(100), &lots(), LotOrder::OldestFirst);
    let alone = simulate(&allocation, &context(&[], &h, &rules));
    assert_eq!(alone.gross_proceeds, dec!(36000));
    assert_eq!(alone.lines[0].acquisition_gain(), dec!(27000));
    assert_eq!(alone.lines[0].capital_gain(), dec!(9000));
    assert_eq!(alone.tax_for_sale(), alone.year_with.total_tax());
    assert_eq!(alone.net_proceeds(), dec!(36000) - alone.tax_for_sale());

    let earlier = [SoldShares {
        quantity: dec!(500),
        vest_value_eur: dec!(400),
        sale_price_eur: dec!(400),
        fees_eur: dec!(0),
    }];
    let after = simulate(&allocation, &context(&earlier, &h, &rules));
    assert_eq!(after.year_without.acquisition_gain, dec!(200000));
    assert!(after.tax_for_sale() >= alone.tax_for_sale());
    assert_eq!(after.threshold_left(&rules), dec!(100000));
}

#[test]
fn quantite_pour_un_net_vise() {
    let (h, rules, l) = (household(), TaxRules::defaults(2026), lots());
    let c = context(&[], &h, &rules);
    let q = quantity_for_net(dec!(20000), &l, LotOrder::OldestFirst, &c).unwrap();
    let net = |q| simulate(&allocate(q, &l, LotOrder::OldestFirst), &c).net_proceeds();
    assert!(net(q) >= dec!(20000));
    assert!(net(q - dec!(1)) < dec!(20000));
    assert_eq!(
        quantity_for_net(dec!(10000000), &l, LotOrder::OldestFirst, &c),
        None
    );
}
