//! Arrondis, à l'identique de `NSDecimalRound`.

use rust_decimal::{Decimal, RoundingStrategy};

/// Arrondi au plus proche, la moitié s'éloignant de zéro (`NSDecimalRound` en mode `.plain`).
pub fn round(value: Decimal, scale: u32) -> Decimal {
    value.round_dp_with_strategy(scale, RoundingStrategy::MidpointAwayFromZero)
}
