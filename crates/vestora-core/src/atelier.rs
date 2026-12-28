//! Atelier de vente : ce qu'affiche le simulateur, calculé avec le moteur fiscal.

use crate::amount::round;
use crate::backup::payload::BackupPayload;
use crate::backup::portfolio::{household_of, rules, Portfolio};
use crate::backup::BackupError;
use crate::dashboard::Market;
use crate::rules::TaxRules;
use crate::simulator::{self, LotOrder, SaleContext, SellableLot, SimulationResult};
use crate::tax_year;
use chrono::{Datelike, NaiveDate, TimeZone};
use rust_decimal::prelude::ToPrimitive;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use uuid::Uuid;

/// Nombre maximal de points de la courbe.
const CURVE_POINTS: u32 = 200;

/// Réglages de l'écran ; tout champ vide prend la valeur du moment.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    pub sale_date: Option<NaiveDate>,
    /// Vide : tout le cessible. Ignoré pour un net visé ou un choix manuel.
    pub quantity: Option<u32>,
    pub target_net: Option<Decimal>,
    pub price_usd: Option<Decimal>,
    /// Nombre d'euros pour 1 $, le jour de la vente.
    pub eur_per_usd: Option<Decimal>,
    pub fees_usd: Option<Decimal>,
    pub other_fees_eur: Option<Decimal>,
    /// Taux auquel les dollars seront convertis plus tard.
    pub repatriation_rate: Option<Decimal>,
    pub order: Order,
    /// Quantités par lot du choix manuel.
    pub manual: HashMap<Uuid, Decimal>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Order {
    #[default]
    Old,
    High,
    Low,
    Manual,
}

impl Order {
    fn lots(self) -> LotOrder {
        match self {
            Order::Old => LotOrder::OldestFirst,
            Order::High => LotOrder::HighestVestValueFirst,
            Order::Low => LotOrder::LowestVestValueFirst,
            Order::Manual => LotOrder::Manual,
        }
    }
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Workshop {
    pub date: NaiveDate,
    pub year: i32,
    /// Actions entières cessibles à la date de vente.
    pub available: u32,
    pub quantity: String,
    pub price_usd: String,
    /// Cours et taux du moment, vides tant qu'ils n'ont pas été lus.
    pub market_price_usd: Option<String>,
    pub eur_per_usd: String,
    pub market_eur_per_usd: Option<String>,
    pub gross: String,
    pub fees: String,
    pub income_tax: String,
    pub social_charges: String,
    /// CEHR et CDHR.
    pub high_income: String,
    pub tax: String,
    pub net: String,
    /// Gain (ou perte) de change au rapatriement, hors impôt.
    pub fx_gain: String,
    /// Net après ce gain de change.
    pub received: String,
    pub acquisition_gain: String,
    pub capital_gain: String,
    /// Reste du seuil avant cette vente.
    pub threshold_left: String,
    /// Vide en choix manuel.
    pub orders: Vec<OrderResult>,
    /// Lots cessibles, dans l'ordre de vente.
    pub lots: Vec<WorkshopLot>,
    pub curve: Vec<CurvePoint>,
    /// Première quantité qui fait dépasser le seuil de gain d'acquisition.
    pub threshold_quantity: Option<u32>,
    /// Vente en deux fois, sur deux années ; vide pour moins de 2 actions.
    pub split: Option<Split>,
    pub warnings: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkshopLot {
    pub id: Uuid,
    pub vest_date: NaiveDate,
    pub grant: String,
    pub available: String,
    pub sold: String,
    pub vest_value_eur: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct CurvePoint {
    pub quantity: u32,
    pub net: String,
    pub tax: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Split {
    pub first: String,
    pub second: String,
    pub net: String,
    /// Écart avec la vente en une fois.
    pub gain: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct OrderResult {
    pub order: Order,
    pub tax: String,
    pub net: String,
}

fn money(value: Decimal) -> String {
    format!("{:.2}", round(value, 2))
}

fn whole(value: Decimal) -> u32 {
    value.trunc().to_u32().unwrap_or(0)
}

fn exchange(value: Decimal) -> String {
    round(value, 6).normalize().to_string()
}

fn shares(value: Decimal) -> String {
    round(value, 4).normalize().to_string()
}

/// Renvoie `None` tant qu'il manque un cours ou un taux de change.
pub fn build<Tz: TimeZone>(
    payload: &BackupPayload,
    market: &Market,
    zone: &Tz,
    today: NaiveDate,
    settings: &Settings,
) -> Result<Option<Workshop>, BackupError> {
    let positive = |v: Option<Decimal>| v.filter(|v| *v > dec!(0));
    let market_price = market.quote.as_ref().map(|q| q.price);
    let (Some(price), Some(rate)) = (
        positive(settings.price_usd).or(market_price),
        positive(settings.eur_per_usd).or(market.eur_per_usd),
    ) else {
        return Ok(None);
    };
    let fees_usd = positive(settings.fees_usd).unwrap_or_default();
    let other_fees_eur = positive(settings.other_fees_eur).unwrap_or_default();
    let date = settings.sale_date.unwrap_or(today);
    let order = settings.order.lots();
    let portfolio = Portfolio::new(payload, zone);
    let splits = &portfolio.splits;
    let lots: Vec<SellableLot> =
        simulator::sellable_lots(&portfolio.lots, &portfolio.lines, splits, date);
    let (valued, excluded): (Vec<_>, Vec<_>) =
        lots.into_iter().partition(|l| l.vest_value_eur.is_some());
    let available = whole(valued.iter().map(|l| l.available).sum());

    let year = date.year();
    let year_rules = rules(payload, year);
    let household = household_of(payload, year)?;
    let year_sales = tax_year::prepare(&portfolio.sales, year, splits).shares;
    let current = SaleContext {
        price_usd: price,
        eur_per_usd: rate,
        fees_usd,
        other_fees_eur,
        year_sales: &year_sales,
        household: &household,
        rules: &year_rules,
    };
    // Le choix manuel restreint les lots aux quantités saisies, lot par lot.
    let pool: Vec<SellableLot> = if settings.order == Order::Manual {
        valued
            .iter()
            .map(|lot| {
                let wanted = settings
                    .manual
                    .get(&lot.lot.id)
                    .copied()
                    .unwrap_or_default();
                SellableLot {
                    available: wanted.max(dec!(0)).min(lot.available),
                    ..lot.clone()
                }
            })
            .filter(|lot| lot.available > dec!(0))
            .collect()
    } else {
        valued.clone()
    };
    let pool_total: Decimal = pool.iter().map(|l| l.available).sum();
    let sell_in = |order: LotOrder, n: Decimal| {
        simulator::simulate(&simulator::allocate(n, &pool, order), &current)
    };
    let sell = |n: u32| sell_in(order, Decimal::from(n));

    let mut unreachable = false;
    let quantity: Decimal = if settings.order == Order::Manual {
        pool_total
    } else if let Some(target) = settings.target_net {
        let solved = simulator::quantity_for_net(target, &pool, order, &current);
        unreachable = solved.is_none() && target > dec!(0);
        solved.unwrap_or_default()
    } else {
        Decimal::from(settings.quantity.unwrap_or(available).min(available))
    };
    let result = sell_in(order, quantity);

    let curve_end = whole(pool_total);
    let step = curve_end.div_ceil(CURVE_POINTS).max(1);
    let mut curve: Vec<CurvePoint> = (0..curve_end)
        .step_by(step as usize)
        .chain([curve_end])
        .map(|n| {
            let r = sell(n);
            CurvePoint {
                quantity: n,
                net: money(r.net_proceeds()),
                tax: money(r.tax_for_sale()),
            }
        })
        .collect();
    curve.dedup_by_key(|p| p.quantity);

    // Gain de change si les dollars sont convertis plus tard à un autre taux (hors impôt).
    let fx_gain = positive(settings.repatriation_rate).map_or(dec!(0), |later| {
        if result.quantity > dec!(0) {
            (result.quantity * price - fees_usd) * (later - rate)
        } else {
            dec!(0)
        }
    });

    let filled = |year: i32| payload.tax_profiles.iter().any(|p| p.year == year);
    let mut warnings = Vec::new();
    if household.net_taxable_income <= dec!(0) {
        warnings.push(format!(
            "Le foyer {year} n'est pas renseigné : l'impôt sur le revenu est sous-estimé."
        ));
    } else if !filled(year) {
        warnings.push(format!(
            "Le foyer {year} n'est pas renseigné : celui de l'année précédente est repris."
        ));
    }
    if year_rules.is_provisional {
        warnings.push(format!(
            "Paramètres fiscaux {year} provisoires, repris de l'année précédente."
        ));
    }
    if unreachable {
        // Sans nombre d'actions : ce message reste affiché en mode masqué.
        warnings.push("Ce net n'est pas atteignable avec tes actions cessibles.".into());
    }
    if settings.target_net.is_none() && settings.quantity.is_some_and(|q| q > available) {
        warnings.push(
            "Tu n'as pas autant d'actions cessibles à cette date : la simulation s'arrête à ton maximum."
                .into(),
        );
    }
    match excluded.len() {
        0 => {}
        1 => warnings.push("1 lot sans cours ou taux au vesting est exclu.".into()),
        n => warnings.push(format!(
            "{n} lots sans cours ou taux au vesting sont exclus."
        )),
    }

    // Seconde moitié l'année suivante, au même cours et au même taux.
    let split = if quantity >= dec!(2) {
        let next = year + 1;
        let next_rules = rules(payload, next);
        let mut next_household = household_of(payload, next)?;
        let borrowed = !filled(next) || next_household.net_taxable_income <= dec!(0);
        if borrowed {
            next_household = household.clone();
            warnings.push(format!(
                "Vente en deux fois : le foyer {next} n'étant pas renseigné, celui de {year} est repris."
            ));
        }
        let next_sales = tax_year::prepare(&portfolio.sales, next, splits).shares;
        let mut parts = split_sale(
            quantity,
            &pool,
            order,
            &current,
            &SaleContext {
                year_sales: &next_sales,
                household: &next_household,
                rules: &next_rules,
                ..current.clone()
            },
            borrowed,
        );
        parts.net += fx_gain;
        Some(Split {
            first: shares(parts.first),
            second: shares(parts.second),
            gain: money(parts.net - fx_gain - result.net_proceeds()),
            net: money(parts.net),
        })
    } else {
        None
    };

    let orders = if settings.order == Order::Manual {
        Vec::new()
    } else {
        [Order::Old, Order::High, Order::Low]
            .into_iter()
            .map(|choice| {
                let r = sell_in(choice.lots(), quantity);
                OrderResult {
                    order: choice,
                    tax: money(r.tax_for_sale()),
                    net: money(r.net_proceeds() + fx_gain),
                }
            })
            .collect()
    };

    let sold = |lot: &SellableLot| {
        result
            .lines
            .iter()
            .find(|l| l.lot.lot.id == lot.lot.id)
            .map_or(dec!(0), |l| l.quantity)
    };
    Ok(Some(Workshop {
        date,
        year,
        available,
        quantity: shares(result.quantity),
        price_usd: money(price),
        market_price_usd: market_price.map(money),
        eur_per_usd: exchange(rate),
        market_eur_per_usd: market.eur_per_usd.map(exchange),
        gross: money(result.gross_proceeds),
        fees: money(result.fees),
        income_tax: money(result.income_tax()),
        social_charges: money(result.social_charges()),
        high_income: money(result.high_income()),
        tax: money(result.tax_for_sale()),
        net: money(result.net_proceeds()),
        fx_gain: money(fx_gain),
        received: money(result.net_proceeds() + fx_gain),
        acquisition_gain: money(
            result.year_with.acquisition_gain - result.year_without.acquisition_gain,
        ),
        capital_gain: money(result.lines.iter().map(|l| l.capital_gain()).sum()),
        threshold_left: money(result.threshold_left(&year_rules)),
        orders,
        lots: simulator::allocate(Decimal::from(u32::MAX), &valued, order)
            .iter()
            .map(|(lot, _)| WorkshopLot {
                id: lot.lot.id,
                vest_date: lot.lot.vest_date,
                grant: lot.grant_label.clone(),
                available: shares(lot.available),
                sold: shares(sold(lot)),
                vest_value_eur: money(lot.vest_value_eur.unwrap_or_default()),
            })
            .collect(),
        curve,
        threshold_quantity: threshold_quantity(curve_end, &sell, &year_rules),
        split,
        warnings,
    }))
}

struct Parts {
    first: Decimal,
    second: Decimal,
    net: Decimal,
}

/// Vend la moitié (arrondie au-dessus) maintenant, puis les actions suivantes l'année d'après.
/// Les frais saisis sont répartis entre les deux ventes selon les quantités. `borrowed` : le foyer de la
/// seconde année est celui de la première, dont les moins-values déjà imputées ne servent pas deux fois.
fn split_sale(
    quantity: Decimal,
    lots: &[SellableLot],
    order: LotOrder,
    now: &SaleContext,
    later: &SaleContext,
    borrowed: bool,
) -> Parts {
    let first = (quantity / dec!(2)).ceil().min(quantity);
    let second = quantity - first;
    let first_part = simulator::allocate(first, lots, order);
    // Ce qui reste après la première vente, dans le même ordre.
    let remaining: Vec<SellableLot> = lots
        .iter()
        .map(|lot| {
            let taken = first_part
                .iter()
                .find(|(l, _)| l.lot.id == lot.lot.id)
                .map_or(dec!(0), |(_, q)| *q);
            SellableLot {
                available: lot.available - taken,
                ..lot.clone()
            }
        })
        .filter(|lot| lot.available > dec!(0))
        .collect();
    let second_part = simulator::allocate(second, &remaining, order);
    let sold = simulator::simulate(&first_part, &with_share(now, first / quantity));
    let mut household = later.household.clone();
    if borrowed {
        household.carried_losses -= sold.year_with.carried_losses_used;
    }
    let later = SaleContext {
        household: &household,
        ..with_share(later, second / quantity)
    };
    let net = sold.net_proceeds() + simulator::simulate(&second_part, &later).net_proceeds();
    Parts { first, second, net }
}

/// Contexte portant la part des frais d'une des deux ventes.
fn with_share<'a>(context: &SaleContext<'a>, share: Decimal) -> SaleContext<'a> {
    SaleContext {
        fees_usd: context.fees_usd * share,
        other_fees_eur: context.other_fees_eur * share,
        ..context.clone()
    }
}

fn threshold_quantity(
    available: u32,
    sell: &impl Fn(u32) -> SimulationResult,
    rules: &TaxRules,
) -> Option<u32> {
    let above = |n: u32| sell(n).year_with.acquisition_gain > rules.acquisition_gain_threshold;
    if !above(available) {
        return None;
    }
    let (mut low, mut high) = (0, available);
    while low < high {
        let middle = (low + high) / 2;
        if above(middle) {
            high = middle;
        } else {
            low = middle + 1;
        }
    }
    Some(high)
}
