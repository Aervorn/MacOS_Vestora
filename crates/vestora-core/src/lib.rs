//! Calculs de Vestora, portés de `Vestora/Core` (Swift). Aucun accès au disque, au réseau ni à macOS.
//! Les montants sont des `Decimal`, jamais des flottants. Les dates sont des jours calendaires.

pub mod amount;
pub mod backup;
pub mod declaration;
pub mod household;
pub mod positions;
pub mod rules;
pub mod simulator;
pub mod splits;
pub mod tax_engine;
pub mod tax_year;
pub mod vesting;
