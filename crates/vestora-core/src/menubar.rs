//! Texte de la barre des menus.

use rust_decimal::{Decimal, RoundingStrategy};
use rust_decimal_macros::dec;

/// Nombre à la française : espaces entre les milliers, virgule.
fn number(value: Decimal, decimals: u32) -> String {
    let rounded = value.round_dp_with_strategy(decimals, RoundingStrategy::MidpointAwayFromZero);
    let text = format!("{:.*}", decimals as usize, rounded.abs());
    let (whole, fraction) = text.split_once('.').unwrap_or((&text, ""));
    let mut grouped = String::new();
    for (i, c) in whole.chars().enumerate() {
        if i > 0 && (whole.len() - i) % 3 == 0 {
            grouped.push('\u{202f}');
        }
        grouped.push(c);
    }
    let sign = if rounded < dec!(0) { "-" } else { "" };
    if fraction.is_empty() {
        format!("{sign}{grouped}")
    } else {
        format!("{sign}{grouped},{fraction}")
    }
}

pub fn usd(value: Decimal) -> String {
    format!("{} $", number(value, 2))
}

pub fn eur(value: Decimal) -> String {
    format!("{} €", number(value, 0))
}

pub fn change(ratio: Decimal) -> String {
    let arrow = if ratio >= dec!(0) { "▲" } else { "▼" };
    format!("{arrow}{} %", number(ratio.abs() * dec!(100), 2))
}

/// `content` : « price », « value » ou « both ». `value` est absente si verrouillé ou masqué :
/// seul le cours reste alors affiché.
pub fn title(
    content: &str,
    symbol: Option<&str>,
    price: Option<Decimal>,
    ratio: Option<Decimal>,
    value: Option<Decimal>,
) -> String {
    let content = if value.is_none() { "price" } else { content };
    let mut parts = Vec::new();
    if content != "value" {
        match (symbol, price) {
            (Some(symbol), Some(price)) => {
                let mut text = format!("{symbol} {}", usd(price));
                if let Some(ratio) = ratio {
                    text = format!("{text} {}", change(ratio));
                }
                parts.push(text);
            }
            _ => parts.push(symbol.unwrap_or("Vestora").to_string()),
        }
    }
    if content != "price" {
        parts.extend(value.map(eur));
    }
    parts.join(" · ")
}
