//! Simulateur de vente : lots cessibles, ordre de vente, impôt marginal, quantité pour un net visé.

use crate::positions::{self, LotFacts, SaleLineFacts};
use crate::rules::{Household, TaxRules};
use crate::splits::SplitEvent;
use crate::tax_engine::{self, SoldShares, TaxResult};
use chrono::NaiveDate;
use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;

/// Un lot et l'attribution dont il provient.
#[derive(Clone, Debug, PartialEq)]
pub struct PortfolioLot {
    pub lot: LotFacts,
    pub grant_label: String,
}

#[derive(Clone, Debug, PartialEq)]
pub struct SellableLot {
    pub lot: LotFacts,
    pub grant_label: String,
    /// Actions détenues et cessibles, en actions d'aujourd'hui.
    pub available: Decimal,
    pub vest_value_eur: Option<Decimal>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LotOrder {
    OldestFirst,
    HighestVestValueFirst,
    LowestVestValueFirst,
    Manual,
}

#[derive(Clone, Debug, PartialEq)]
pub struct SimulatedLine {
    pub lot: SellableLot,
    pub quantity: Decimal,
    pub vest_value_eur: Decimal,
    pub sale_price_eur: Decimal,
    pub fees_eur: Decimal,
}

impl SimulatedLine {
    pub fn proceeds(&self) -> Decimal {
        self.quantity * self.sale_price_eur
    }
    pub fn acquisition_gain(&self) -> Decimal {
        self.quantity * self.vest_value_eur
    }
    pub fn capital_gain(&self) -> Decimal {
        self.proceeds() - self.fees_eur - self.acquisition_gain()
    }
}

#[derive(Clone, Debug, Default)]
pub struct SimulationResult {
    pub lines: Vec<SimulatedLine>,
    pub quantity: Decimal,
    pub gross_proceeds: Decimal,
    pub fees: Decimal,
    pub year_without: TaxResult,
    pub year_with: TaxResult,
    pub excluded_lots: Vec<SellableLot>,
}

impl SimulationResult {
    /// Impôts supplémentaires dus du fait de la vente simulée.
    pub fn tax_for_sale(&self) -> Decimal {
        self.year_with.total_tax() - self.year_without.total_tax()
    }
    pub fn net_proceeds(&self) -> Decimal {
        self.gross_proceeds - self.fees - self.tax_for_sale()
    }
    pub fn effective_rate(&self) -> Decimal {
        if self.gross_proceeds > dec!(0) {
            self.tax_for_sale() / self.gross_proceeds
        } else {
            dec!(0)
        }
    }
    pub fn income_tax(&self) -> Decimal {
        self.year_with.income_tax() - self.year_without.income_tax()
    }
    pub fn social_charges(&self) -> Decimal {
        self.year_with.social_charges() - self.year_without.social_charges()
    }
    pub fn high_income(&self) -> Decimal {
        (self.year_with.cehr + self.year_with.cdhr)
            - (self.year_without.cehr + self.year_without.cdhr)
    }
    pub fn threshold_left(&self, rules: &TaxRules) -> Decimal {
        (rules.acquisition_gain_threshold - self.year_without.acquisition_gain).max(dec!(0))
    }
}

/// Tout ce qui ne change pas d'une quantité simulée à l'autre.
#[derive(Clone, Debug)]
pub struct SaleContext<'a> {
    pub price_usd: Decimal,
    pub eur_per_usd: Decimal,
    pub fees_usd: Decimal,
    pub other_fees_eur: Decimal,
    /// Ventes déjà faites dans l'année.
    pub year_sales: &'a [SoldShares],
    pub household: &'a Household,
    pub rules: &'a TaxRules,
}

/// Lots cessibles à `date`, avec les actions restantes.
pub fn sellable_lots(
    lots: &[PortfolioLot],
    lines: &[SaleLineFacts],
    splits: &[SplitEvent],
    date: NaiveDate,
) -> Vec<SellableLot> {
    let mut result: Vec<SellableLot> = lots
        .iter()
        .filter_map(|item| {
            let lot = &item.lot;
            if !positions::is_vested(lot, date) || !positions::is_sellable(lot, date) {
                return None;
            }
            let remaining = positions::remaining_current_quantity(lot, lines, splits, None);
            (remaining > dec!(0)).then(|| SellableLot {
                lot: lot.clone(),
                grant_label: item.grant_label.clone(),
                available: remaining,
                vest_value_eur: positions::vest_value_eur_per_current_share(lot, splits),
            })
        })
        .collect();
    result.sort_by_key(|l| l.lot.vest_date);
    result
}

/// Répartit `quantity` actions entre les lots, dans l'ordre demandé.
pub fn allocate(
    quantity: Decimal,
    lots: &[SellableLot],
    order: LotOrder,
) -> Vec<(SellableLot, Decimal)> {
    let mut ordered: Vec<&SellableLot> =
        lots.iter().filter(|l| l.vest_value_eur.is_some()).collect();
    ordered.sort_by(|a, b| {
        let by_date = a.lot.vest_date.cmp(&b.lot.vest_date);
        match order {
            LotOrder::OldestFirst | LotOrder::Manual => by_date,
            LotOrder::HighestVestValueFirst => {
                b.vest_value_eur.cmp(&a.vest_value_eur).then(by_date)
            }
            LotOrder::LowestVestValueFirst => a.vest_value_eur.cmp(&b.vest_value_eur).then(by_date),
        }
    });
    let mut left = quantity.max(dec!(0));
    let mut result = Vec::new();
    for lot in ordered {
        if left <= dec!(0) {
            break;
        }
        let take = left.min(lot.available);
        result.push((lot.clone(), take));
        left -= take;
    }
    result
}

/// Simule la vente des quantités données.
pub fn simulate(allocations: &[(SellableLot, Decimal)], context: &SaleContext) -> SimulationResult {
    let mut r = SimulationResult::default();
    let sale_price_eur = context.price_usd * context.eur_per_usd;
    let used: Vec<_> = allocations.iter().filter(|(_, q)| *q > dec!(0)).collect();
    let total: Decimal = used.iter().map(|(_, q)| *q).sum();
    let fees = context.fees_usd * context.eur_per_usd + context.other_fees_eur;
    for (lot, quantity) in used {
        let Some(vest_value) = lot.vest_value_eur else {
            r.excluded_lots.push(lot.clone());
            continue;
        };
        r.lines.push(SimulatedLine {
            lot: lot.clone(),
            quantity: *quantity,
            vest_value_eur: vest_value,
            sale_price_eur,
            fees_eur: if total > dec!(0) {
                fees * *quantity / total
            } else {
                dec!(0)
            },
        });
    }
    r.quantity = r.lines.iter().map(|l| l.quantity).sum();
    r.gross_proceeds = r.lines.iter().map(SimulatedLine::proceeds).sum();
    r.fees = r.lines.iter().map(|l| l.fees_eur).sum();
    let mut all = context.year_sales.to_vec();
    r.year_without = tax_engine::compute(&all, context.household, context.rules);
    all.extend(r.lines.iter().map(|l| SoldShares {
        quantity: l.quantity,
        vest_value_eur: l.vest_value_eur,
        sale_price_eur: l.sale_price_eur,
        fees_eur: l.fees_eur,
    }));
    r.year_with = tax_engine::compute(&all, context.household, context.rules);
    r
}

/// Plus petit nombre entier d'actions dont le net atteint `target_net` (vide si inatteignable).
pub fn quantity_for_net(
    target_net: Decimal,
    lots: &[SellableLot],
    order: LotOrder,
    context: &SaleContext,
) -> Option<Decimal> {
    let net = |q: i64| simulate(&allocate(Decimal::from(q), lots, order), context).net_proceeds();
    let maximum: Decimal = lots
        .iter()
        .filter(|l| l.vest_value_eur.is_some())
        .map(|l| l.available)
        .sum();
    let mut high = maximum.trunc().to_i64().unwrap_or(0);
    if target_net <= dec!(0) || high <= 0 || net(high) < target_net {
        return None;
    }
    let mut low = 0;
    while low < high {
        let mid = (low + high) / 2;
        if net(mid) >= target_net {
            high = mid;
        } else {
            low = mid + 1;
        }
    }
    Some(Decimal::from(high))
}
