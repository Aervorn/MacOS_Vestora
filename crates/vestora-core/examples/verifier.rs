//! Ouvre une sauvegarde et affiche les montants à comparer avec l'écran Fiscalité de l'app.
//! Lecture seule. Le mot de passe est demandé sans être affiché ni enregistré.
//!
//! cargo run --release -p vestora-core --example verifier -- "chemin/Vestora ….vestora"

use chrono::{Datelike, Local};
use rust_decimal::Decimal;
use std::collections::BTreeSet;
use std::error::Error;
use vestora_core::backup::portfolio::{household_of, rules, Portfolio};
use vestora_core::{amount, backup, positions, tax_engine, tax_year};

fn line(label: &str, value: Decimal) {
    println!("  {label:<36}{:>16.2} €", amount::round(value, 2));
}

fn main() -> Result<(), Box<dyn Error>> {
    let path = std::env::args()
        .nth(1)
        .ok_or("Indique le chemin d'un fichier .vestora")?;
    let data = std::fs::read(path)?;
    let password = rpassword::prompt_password("Mot de passe de la sauvegarde : ")?;
    let payload = backup::open(&data, &password)?;
    let portfolio = Portfolio::new(&payload, &Local);
    let today = Local::now().date_naive();

    let (mut owned, mut sellable) = (Decimal::ZERO, Decimal::ZERO);
    for item in &portfolio.lots {
        if positions::is_vested(&item.lot, today) {
            let left = positions::remaining_current_quantity(
                &item.lot,
                &portfolio.lines,
                &portfolio.splits,
                None,
            )
            .max(Decimal::ZERO);
            owned += left;
            if positions::is_sellable(&item.lot, today) {
                sellable += left;
            }
        }
    }
    println!(
        "{} attributions, {} lots, {} ventes\nActions détenues : {}  (cessibles : {})",
        payload.grants.len(),
        portfolio.lots.len(),
        portfolio.sales.len(),
        owned.normalize(),
        sellable.normalize()
    );

    let years: BTreeSet<i32> = portfolio.sales.iter().map(|s| s.date.year()).collect();
    for year in years {
        let preparation = tax_year::prepare(&portfolio.sales, year, &portfolio.splits);
        let rules = rules(&payload, year);
        let household = household_of(&payload, year)?;
        let r = tax_engine::compute(&preparation.shares, &household, &rules);
        let notice = tax_engine::notice(&r, &household, &rules);
        println!("\nVentes de {year}");
        line("Produit brut des ventes", r.gross_proceeds);
        line("Gain d'acquisition imposable", r.acquisition_gain);
        line("Plus-value imposable", r.capital_gain);
        line("Impôt sur le revenu", r.income_tax());
        line("Prélèvements sociaux", r.social_charges());
        line("CEHR et CDHR", r.cehr + r.cdhr);
        line("Total des impôts à payer", r.total_tax());
        line("Net après frais et impôts", r.net_proceeds());
        line("Avis estimé : solde", notice.balance());
        for issue in &preparation.issues {
            println!("  Attention : {issue:?}");
        }
    }
    Ok(())
}
