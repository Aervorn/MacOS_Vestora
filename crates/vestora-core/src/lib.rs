//! Calculs de Vestora, portés de `Vestora/Core` (Swift). Aucun accès au disque, au réseau ni à macOS.
//! Les montants sont des `Decimal`, jamais des flottants. Les dates sont des jours calendaires.

pub mod amount;
pub mod atelier;
pub mod backup;
pub mod dashboard;
pub mod declaration;
pub mod declaration_import;
pub mod demo;
pub mod edition;
pub mod fiscal;
pub mod household;
pub mod import;
pub mod market;
pub mod positions;
pub mod registers;
pub mod rules;
pub mod simulator;
pub mod splits;
pub mod status;
pub mod tax_engine;
pub mod tax_year;
pub mod verification;
pub mod vesting;
