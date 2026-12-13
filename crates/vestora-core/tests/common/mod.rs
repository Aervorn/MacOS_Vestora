#![allow(dead_code)]
use chrono::NaiveDate;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use uuid::Uuid;
use vestora_core::positions::LotFacts;

pub fn day(y: i32, m: u32, d: u32) -> NaiveDate {
    NaiveDate::from_ymd_opt(y, m, d).unwrap()
}

pub fn approx(a: Decimal, b: Decimal) -> bool {
    (a - b).abs() <= dec!(0.01)
}

pub fn lot(
    grant: Option<NaiveDate>,
    vest: NaiveDate,
    quantity: Decimal,
    fmv: Option<Decimal>,
    rate: Option<Decimal>,
) -> LotFacts {
    LotFacts {
        id: Uuid::new_v4(),
        grant_date: grant,
        vest_date: vest,
        raw_quantity: quantity,
        fmv_usd: fmv,
        eur_per_usd: rate,
    }
}
