//! Saisie : attributions, lots et ventes. Chaque changement est appliqué au contenu de la sauvegarde,
//! qui est le fichier de données de l'application. Mêmes règles que les formulaires de l'app Swift.

use crate::amount::round;
use crate::backup::json::{AppleDate, Base64, ExactDecimal};
use crate::backup::payload::{
    BackupPayload, CorporateActionRecord, GrantRecord, LotRecord, SaleLineRecord, SaleRecord,
    SettingValue, TaxParametersRecord, TaxProfileRecord,
};
use crate::backup::portfolio::{self, Portfolio};
use crate::backup::rules_json;
use crate::declaration::{self, BoxKind, DeclarationBox};
use crate::declaration_import::Notice;
use crate::positions::{self, SaleIssue};
use crate::rules::{TaxBracket, TaxRules};
use crate::vesting;
use crate::{fiscal, household};
use chrono::{NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use uuid::Uuid;

/// Origine « saisie à la main » d'un cours ou d'un taux.
const MANUAL: &str = "manual";

#[derive(Clone, Debug, Deserialize)]
#[serde(
    tag = "kind",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum Change {
    /// Réglage conservé dans la sauvegarde (action suivie, barre des menus, actualités…).
    SetSetting {
        key: String,
        value: SettingValue,
    },
    /// `id` vide : nouveau split. `ratio` : actions nouvelles pour une ancienne.
    SaveSplit {
        id: Option<Uuid>,
        date: NaiveDate,
        ratio: Decimal,
        note: String,
    },
    DeleteSplit {
        id: Uuid,
    },
    /// `id` vide : nouvelle attribution.
    SaveGrant {
        id: Option<Uuid>,
        date: NaiveDate,
        number: String,
        shares: Decimal,
        note: String,
    },
    DeleteGrant {
        id: Uuid,
    },
    /// Cours et taux vides ensemble pour un vesting à venir.
    SaveLot {
        grant_id: Uuid,
        id: Option<Uuid>,
        date: NaiveDate,
        quantity: Decimal,
        fmv_usd: Option<Decimal>,
        eur_per_usd: Option<Decimal>,
    },
    DeleteLot {
        id: Uuid,
    },
    /// Premier vesting renforcé puis vestings trimestriels ; les dates déjà saisies sont gardées.
    AddSchedule {
        grant_id: Uuid,
        total: Decimal,
        first_date: NaiveDate,
        first_percent: Decimal,
        quarters: u32,
    },
    /// Cours et taux du relevé, pour tous les lots d'une date.
    VestEntry {
        date: NaiveDate,
        /// Cours par action, ou bien montant et quantité d'une ligne du relevé.
        fmv_usd: Option<Decimal>,
        amount_usd: Option<Decimal>,
        quantity: Option<Decimal>,
        eur_per_usd: Decimal,
        /// Taux repris tel quel de la BCE.
        from_ecb: bool,
    },
    SaveSale {
        id: Option<Uuid>,
        date: NaiveDate,
        price_usd: Decimal,
        eur_per_usd: Decimal,
        fees_usd: Decimal,
        other_fees_eur: Decimal,
        note: String,
        broker: String,
        repatriation_rate: Option<Decimal>,
        repatriation_date: Option<NaiveDate>,
        /// Quantité vendue par lot.
        quantities: HashMap<Uuid, Decimal>,
    },
    DeleteSale {
        id: Uuid,
    },
    /// Un champ du foyer d'une année ; `None` vide un champ facultatif.
    SetProfile {
        year: i32,
        field: ProfileField,
        value: Option<Decimal>,
    },
    /// Ajoute une case de la déclaration, ou remplace celle du même code.
    SaveBox {
        year: i32,
        code: String,
        amount: Decimal,
        /// Rôle d'une case hors catalogue.
        custom_kind: Option<String>,
        note: String,
    },
    DeleteBox {
        year: i32,
        code: String,
    },
    /// Cases lues dans la déclaration en PDF.
    ApplyDeclaration {
        year: i32,
        boxes: Vec<DeclarationBox>,
        advance_received: Option<Decimal>,
        children: Option<u32>,
        replace: bool,
    },
    ApplyNotice {
        year: i32,
        notice: Notice,
    },
    SaveRules {
        year: i32,
        rules: RulesInput,
        today: NaiveDate,
    },
}

#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ProfileField {
    Parts,
    IsCouple,
    Children,
    AdvanceReceived,
    PriorReferenceIncome1,
    PriorReferenceIncome2,
    CarriedLosses,
    NetTaxableIncome,
    TaxReductions,
    TaxCredits,
    WithholdingPaid,
    PriorIncome1,
    PriorIncome2,
    PriorIncome3,
}

/// Paramètres saisis ; les taux sont en pourcentage.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RulesInput {
    pub brackets: Vec<BracketInput>,
    pub quotient_cap: Decimal,
    pub threshold: Decimal,
    pub allowance_percent: Decimal,
    pub social_patrimony_percent: Decimal,
    pub social_activity_percent: Decimal,
    pub salary_contribution_percent: Decimal,
    pub flat_tax_percent: Decimal,
    pub cdhr_percent: Option<Decimal>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BracketInput {
    pub up_to: Option<Decimal>,
    pub percent: Decimal,
}

const UNKNOWN: &str = "Cet élément n'existe plus.";

fn sold_lots(payload: &BackupPayload) -> HashSet<Uuid> {
    payload
        .sales
        .iter()
        .flat_map(|s| s.lines.iter().filter_map(|l| l.lot_uuid))
        .collect()
}

/// La date d'origine est gardée tant que le jour ne change pas.
pub(crate) fn date_for<Tz: TimeZone>(
    old: Option<AppleDate>,
    day: NaiveDate,
    zone: &Tz,
) -> AppleDate {
    match old {
        Some(date) if date.day(zone) == day => date,
        _ => AppleDate::noon(day, zone),
    }
}

/// Applique un changement ; en cas de refus, le contenu n'est pas modifié.
pub fn apply<Tz: TimeZone>(
    payload: &mut BackupPayload,
    change: Change,
    zone: &Tz,
) -> Result<(), String> {
    match change {
        Change::SetSetting { key, value } => {
            let value = match (key.as_str(), value) {
                ("stock.symbol", SettingValue::String(s)) => {
                    SettingValue::String(s.trim().to_uppercase())
                }
                ("stock.name", SettingValue::String(s)) => {
                    SettingValue::String(s.trim().to_string())
                }
                ("menubar.content", SettingValue::String(s))
                    if ["price", "value", "both"].contains(&s.as_str()) =>
                {
                    SettingValue::String(s)
                }
                ("menubar.visible", value @ SettingValue::Bool(_)) => value,
                ("news.maxAgeDays", SettingValue::Int(n)) if n >= 0 => SettingValue::Int(n),
                ("market.refreshMinutes", SettingValue::Int(n)) if n > 0 => SettingValue::Int(n),
                _ => return Err("Réglage inconnu.".into()),
            };
            payload.settings.insert(key, value);
        }
        Change::SaveSplit {
            id,
            date,
            ratio,
            note,
        } => {
            if ratio <= dec!(0) || ratio == dec!(1) {
                return Err("Indique le nombre d'actions nouvelles pour une ancienne.".into());
            }
            match id {
                Some(id) => {
                    let action = payload
                        .corporate_actions
                        .iter_mut()
                        .find(|a| a.uuid == id)
                        .ok_or(UNKNOWN)?;
                    action.date = date_for(Some(action.date), date, zone);
                    action.ratio = ExactDecimal(ratio);
                    action.note = note;
                }
                None => payload.corporate_actions.push(CorporateActionRecord {
                    uuid: Uuid::new_v4(),
                    date: date_for(None, date, zone),
                    ratio: ExactDecimal(ratio),
                    note,
                }),
            }
        }
        Change::DeleteSplit { id } => {
            payload.corporate_actions.retain(|a| a.uuid != id);
        }
        Change::SaveGrant {
            id,
            date,
            number,
            shares,
            note,
        } => {
            if shares <= dec!(0) {
                return Err("Indique le nombre d'actions attribuées.".into());
            }
            let number = number.trim().to_string();
            match id {
                Some(id) => {
                    let grant = payload
                        .grants
                        .iter_mut()
                        .find(|g| g.uuid == id)
                        .ok_or(UNKNOWN)?;
                    grant.grant_date = date_for(Some(grant.grant_date), date, zone);
                    grant.grant_number = number;
                    grant.shares_granted = ExactDecimal(shares);
                    grant.note = note;
                }
                None => payload.grants.push(GrantRecord {
                    uuid: Uuid::new_v4(),
                    grant_number: number,
                    grant_date: date_for(None, date, zone),
                    shares_granted: ExactDecimal(shares),
                    note,
                    lots: Vec::new(),
                }),
            }
        }
        Change::DeleteGrant { id } => {
            let sold = sold_lots(payload);
            let grant = payload
                .grants
                .iter()
                .find(|g| g.uuid == id)
                .ok_or(UNKNOWN)?;
            if grant.lots.iter().any(|l| sold.contains(&l.uuid)) {
                return Err(
                    "Des actions de cette attribution ont été vendues : supprime d'abord ces ventes."
                        .into(),
                );
            }
            payload.grants.retain(|g| g.uuid != id);
        }
        Change::SaveLot {
            grant_id,
            id,
            date,
            quantity,
            fmv_usd,
            eur_per_usd,
        } => {
            if quantity <= dec!(0) {
                return Err("Indique la quantité acquise.".into());
            }
            match (fmv_usd, eur_per_usd) {
                (None, None) => {}
                (Some(fmv), Some(rate)) if fmv > dec!(0) && rate > dec!(0) => {}
                _ => return Err("Saisis le cours et le taux ensemble, ou aucun des deux.".into()),
            }
            let grant = payload
                .grants
                .iter_mut()
                .find(|g| g.uuid == grant_id)
                .ok_or(UNKNOWN)?;
            let index = match id {
                Some(id) => grant
                    .lots
                    .iter()
                    .position(|l| l.uuid == id)
                    .ok_or(UNKNOWN)?,
                None => {
                    grant.lots.push(LotRecord {
                        uuid: Uuid::new_v4(),
                        vest_date: date_for(None, date, zone),
                        raw_quantity: ExactDecimal(quantity),
                        fmv_usd: None,
                        eur_per_usd: None,
                        fx_source: MANUAL.into(),
                    });
                    grant.lots.len() - 1
                }
            };
            let lot = &mut grant.lots[index];
            lot.vest_date = date_for(Some(lot.vest_date), date, zone);
            lot.raw_quantity = ExactDecimal(quantity);
            set_values(lot, fmv_usd, eur_per_usd);
        }
        Change::DeleteLot { id } => {
            if sold_lots(payload).contains(&id) {
                return Err("Ce lot a été vendu en partie : supprime d'abord la vente.".into());
            }
            for grant in &mut payload.grants {
                grant.lots.retain(|l| l.uuid != id);
            }
        }
        Change::AddSchedule {
            grant_id,
            total,
            first_date,
            first_percent,
            quarters,
        } => {
            let grant = payload
                .grants
                .iter_mut()
                .find(|g| g.uuid == grant_id)
                .ok_or(UNKNOWN)?;
            let existing: HashSet<NaiveDate> =
                grant.lots.iter().map(|l| l.vest_date.day(zone)).collect();
            let entries: Vec<_> = vesting::make(
                total,
                first_date,
                first_percent / dec!(100),
                quarters.min(40),
            )
            .into_iter()
            .filter(|e| !existing.contains(&e.date))
            .collect();
            if entries.is_empty() {
                return Err("Aucun vesting à ajouter.".into());
            }
            grant.lots.extend(entries.into_iter().map(|e| LotRecord {
                uuid: Uuid::new_v4(),
                vest_date: date_for(None, e.date, zone),
                raw_quantity: ExactDecimal(e.quantity),
                fmv_usd: None,
                eur_per_usd: None,
                fx_source: MANUAL.into(),
            }));
        }
        Change::VestEntry {
            date,
            fmv_usd,
            amount_usd,
            quantity,
            eur_per_usd,
            from_ecb,
        } => {
            let price = fmv_usd.or_else(|| match (amount_usd, quantity) {
                (Some(amount), Some(quantity)) if amount > dec!(0) && quantity > dec!(0) => {
                    Some(round(amount / quantity, 4))
                }
                _ => None,
            });
            let price = price
                .filter(|p| *p > dec!(0) && eur_per_usd > dec!(0))
                .ok_or("Indique le cours et le taux.")?;
            let mut found = false;
            for lot in payload.grants.iter_mut().flat_map(|g| &mut g.lots) {
                if lot.vest_date.day(zone) == date {
                    set_values(lot, Some(price), Some(eur_per_usd));
                    lot.fx_source = if from_ecb { "ecb" } else { MANUAL }.into();
                    found = true;
                }
            }
            if !found {
                return Err("Aucun lot à cette date.".into());
            }
        }
        Change::SaveSale {
            id,
            date,
            price_usd,
            eur_per_usd,
            fees_usd,
            other_fees_eur,
            note,
            broker,
            repatriation_rate,
            repatriation_date,
            quantities,
        } => {
            let portfolio = Portfolio::new(payload, zone);
            let lots: Vec<_> = portfolio.lots.iter().map(|l| l.lot.clone()).collect();
            let issues = positions::validate_sale(
                date,
                price_usd,
                eur_per_usd,
                &quantities,
                &lots,
                &portfolio.lines,
                &portfolio.splits,
                id,
            );
            if !issues.is_empty() {
                let mut messages: Vec<String> = issues.iter().map(message).collect();
                messages.sort();
                messages.dedup();
                return Err(messages.join(" "));
            }
            if fees_usd < dec!(0) || other_fees_eur < dec!(0) {
                return Err("Les frais ne peuvent pas être négatifs.".into());
            }
            let old = match id {
                Some(id) => Some(
                    payload
                        .sales
                        .iter()
                        .position(|s| s.uuid == id)
                        .ok_or(UNKNOWN)?,
                ),
                None => None,
            };
            let previous = old.map(|i| &payload.sales[i]);
            let rate = repatriation_rate.filter(|r| *r > dec!(0));
            let mut used: Vec<_> = quantities
                .into_iter()
                .filter(|(_, q)| *q > dec!(0))
                .collect();
            used.sort_by_key(|(id, _)| *id);
            let record = SaleRecord {
                uuid: id.unwrap_or_else(Uuid::new_v4),
                sale_date: date_for(previous.map(|s| s.sale_date), date, zone),
                price_usd: ExactDecimal(price_usd),
                eur_per_usd: ExactDecimal(eur_per_usd),
                fx_source: MANUAL.into(),
                fees_usd: ExactDecimal(fees_usd),
                other_fees_eur: ExactDecimal(other_fees_eur),
                note,
                broker: Some(broker.trim().to_string()),
                repatriation_eur_per_usd: rate.map(ExactDecimal),
                repatriation_date: rate.map(|_| {
                    date_for(
                        previous.and_then(|s| s.repatriation_date),
                        repatriation_date.unwrap_or(date),
                        zone,
                    )
                }),
                lines: used
                    .into_iter()
                    .map(|(lot, quantity)| SaleLineRecord {
                        uuid: Uuid::new_v4(),
                        raw_quantity: ExactDecimal(quantity),
                        lot_uuid: Some(lot),
                    })
                    .collect(),
            };
            match old {
                Some(index) => payload.sales[index] = record,
                None => payload.sales.push(record),
            }
        }
        Change::DeleteSale { id } => payload.sales.retain(|s| s.uuid != id),
        Change::SetProfile { year, field, value } => {
            let mut profile = fiscal::stored_profile(payload, year);
            set_field(&mut profile, field, value)?;
            store_profile(payload, profile);
        }
        Change::SaveBox {
            year,
            code,
            amount,
            custom_kind,
            note,
        } => {
            let code = code.trim().to_uppercase();
            if !declaration::is_valid_code(&code) {
                return Err("Un code de case a un chiffre puis deux lettres, comme 7UF.".into());
            }
            if BoxKind::of_code(&code) == Some(BoxKind::ShareSale) {
                return Err(
                    "Case de vente d'actions : l'app la calcule à partir de tes ventes.".into(),
                );
            }
            if amount < dec!(0) {
                return Err("Le montant ne peut pas être négatif.".into());
            }
            let mut profile = fiscal::stored_profile(payload, year);
            let mut boxes = household::boxes(&profile).map_err(|e| e.to_string())?;
            let known = BoxKind::of_code(&code).is_some();
            match boxes.iter_mut().find(|b| b.code == code) {
                // Montant corrigé : le rôle et l'intitulé d'une case hors catalogue sont gardés.
                Some(entry) => {
                    entry.amount = amount;
                    if custom_kind.is_some() {
                        entry.custom_kind = custom_kind.filter(|_| !known);
                        entry.note = if known { String::new() } else { note };
                    }
                }
                None => boxes.push(DeclarationBox {
                    custom_kind: custom_kind.filter(|_| !known),
                    note: if known { String::new() } else { note },
                    code,
                    amount,
                }),
            }
            set_boxes(&mut profile, &boxes);
            store_profile(payload, profile);
        }
        Change::DeleteBox { year, code } => {
            let mut profile = fiscal::stored_profile(payload, year);
            let mut boxes = household::boxes(&profile).map_err(|e| e.to_string())?;
            boxes.retain(|b| b.code != code);
            set_boxes(&mut profile, &boxes);
            store_profile(payload, profile);
        }
        Change::ApplyDeclaration {
            year,
            boxes: read,
            advance_received,
            children,
            replace,
        } => {
            let mut profile = fiscal::stored_profile(payload, year);
            let previous = household::boxes(&profile);
            // Une fiche illisible n'empêche pas de tout remplacer.
            let mut boxes = match (&previous, replace) {
                (_, true) => Vec::new(),
                (Ok(boxes), false) => boxes.clone(),
                (Err(e), false) => return Err(e.to_string()),
            };
            let previous = previous.unwrap_or_default();
            for mut entry in read {
                // Le rôle choisi à la main pour une case hors catalogue survit à un nouvel import.
                if !entry.known() && entry.custom_kind.is_none() {
                    entry.custom_kind = previous
                        .iter()
                        .find(|b| b.code == entry.code)
                        .and_then(|b| b.custom_kind.clone());
                }
                boxes.retain(|b| b.code != entry.code);
                boxes.push(entry);
            }
            set_boxes(&mut profile, &boxes);
            if let Some(advance) = advance_received {
                profile.advance_received = ExactDecimal(advance);
            }
            if let Some(children) = children {
                profile.children = i64::from(children);
            }
            store_profile(payload, profile);
        }
        Change::ApplyNotice { year, notice } => {
            let mut profile = fiscal::stored_profile(payload, year);
            if let Some(parts) = notice.parts {
                profile.parts = ExactDecimal(parts);
            }
            profile.notice_data = Base64(serde_json::to_vec(&notice).map_err(|e| e.to_string())?);
            store_profile(payload, profile);
        }
        Change::SaveRules { year, rules, today } => {
            let rules = checked_rules(portfolio::rules(payload, year), year, rules)?;
            payload.tax_parameters.retain(|p| p.year != year);
            payload.tax_parameters.push(TaxParametersRecord {
                year,
                rules_data: Base64(rules_json::write(&rules)),
                updated_at: AppleDate::noon(today, zone),
            });
        }
    }
    Ok(())
}

fn set_field(
    profile: &mut TaxProfileRecord,
    field: ProfileField,
    value: Option<Decimal>,
) -> Result<(), String> {
    use ProfileField as F;
    if value.is_some_and(|v| v < dec!(0)) {
        return Err("La valeur ne peut pas être négative.".into());
    }
    let optional = value.map(ExactDecimal);
    let required = ExactDecimal(value.unwrap_or_default());
    match field {
        F::Parts => profile.parts = ExactDecimal(value.unwrap_or(dec!(1)).max(dec!(1))),
        F::IsCouple => profile.is_couple = required.0 > dec!(0),
        F::Children => {
            profile.children = i64::try_from(required.0.trunc()).unwrap_or(0).clamp(0, 12)
        }
        F::AdvanceReceived => profile.advance_received = required,
        F::PriorReferenceIncome1 => profile.prior_reference_income1 = optional,
        F::PriorReferenceIncome2 => profile.prior_reference_income2 = optional,
        F::CarriedLosses => profile.carried_losses = required,
        F::NetTaxableIncome => profile.net_taxable_income = required,
        F::TaxReductions => profile.tax_reductions = required,
        F::TaxCredits => profile.tax_credits = required,
        F::WithholdingPaid => profile.withholding_paid = required,
        F::PriorIncome1 => profile.prior_income1 = optional,
        F::PriorIncome2 => profile.prior_income2 = optional,
        F::PriorIncome3 => profile.prior_income3 = optional,
    }
    Ok(())
}

fn set_boxes(profile: &mut TaxProfileRecord, boxes: &[DeclarationBox]) {
    profile.boxes_data = Base64(serde_json::to_vec(boxes).expect("JSON"));
}

fn store_profile(payload: &mut BackupPayload, profile: TaxProfileRecord) {
    match payload
        .tax_profiles
        .iter_mut()
        .find(|p| p.year == profile.year)
    {
        Some(stored) => *stored = profile,
        None => payload.tax_profiles.push(profile),
    }
}

fn checked_rules(mut rules: TaxRules, year: i32, input: RulesInput) -> Result<TaxRules, String> {
    let count = input.brackets.len();
    let caps: Vec<Decimal> = input
        .brackets
        .iter()
        .take(count.saturating_sub(1))
        .filter_map(|b| b.up_to)
        .collect();
    if count == 0 || caps.len() != count - 1 || !caps.windows(2).all(|w| w[0] < w[1]) {
        return Err("Les plafonds des tranches doivent être renseignés et croissants.".into());
    }
    let rate = |percent: Decimal| (percent / dec!(100)).normalize();
    rules.year = year;
    rules.brackets = input
        .brackets
        .iter()
        .enumerate()
        .map(|(index, b)| TaxBracket {
            up_to: b.up_to.filter(|_| index + 1 < count),
            rate: rate(b.percent),
        })
        .collect();
    rules.quotient_cap_per_half_part = input.quotient_cap;
    rules.acquisition_gain_threshold = input.threshold;
    rules.acquisition_gain_allowance = rate(input.allowance_percent);
    rules.social_rate_patrimony = rate(input.social_patrimony_percent);
    rules.social_rate_activity = rate(input.social_activity_percent);
    rules.salary_contribution_rate = rate(input.salary_contribution_percent);
    rules.flat_tax_income_rate = rate(input.flat_tax_percent);
    rules.cdhr_rate = input.cdhr_percent.map(rate);
    // Des paramètres revus à la main ne sont plus « provisoires ».
    rules.is_provisional = false;
    Ok(rules)
}

fn set_values(lot: &mut LotRecord, fmv_usd: Option<Decimal>, eur_per_usd: Option<Decimal>) {
    let same = lot.fmv_usd.map(|v| v.0) == fmv_usd && lot.eur_per_usd.map(|v| v.0) == eur_per_usd;
    if !same {
        lot.fx_source = MANUAL.into();
    }
    lot.fmv_usd = fmv_usd.map(ExactDecimal);
    lot.eur_per_usd = eur_per_usd.map(ExactDecimal);
}

fn message(issue: &SaleIssue) -> String {
    match issue {
        SaleIssue::NoLines => "Indique les lots vendus.".into(),
        SaleIssue::InvalidPrice => "Indique le cours de vente.".into(),
        SaleIssue::InvalidRate => "Indique le taux de change.".into(),
        SaleIssue::NonPositiveQuantity { .. } => "Une quantité est négative.".into(),
        SaleIssue::LotNotVested { .. } => "Un lot n'est pas encore acquis à cette date.".into(),
        SaleIssue::LotNotYetSellable { sellable_from, .. } => format!(
            "Un lot n'est cessible qu'à partir du {}.",
            sellable_from.format("%d/%m/%Y")
        ),
        SaleIssue::MissingVestData { .. } => {
            "Un lot n'a pas de cours ou de taux au vesting : complète-le d'abord.".into()
        }
        SaleIssue::ExceedsRemaining { available, .. } => format!(
            "Une quantité dépasse les {} actions restantes du lot.",
            available.normalize()
        ),
    }
}
