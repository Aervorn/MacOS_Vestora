//! Données des écrans Revenus du foyer et Fiscalité. Tous les montants sont calculés ici.

use crate::amount::round;
use crate::backup::json::{Base64, ExactDecimal};
use crate::backup::payload::{BackupPayload, TaxProfileRecord};
use crate::backup::portfolio::{self, Portfolio};
use crate::declaration::{self, BoxKind, DeclarationBox, DeclarationSummary};
use crate::declaration_import::{Declaration, Notice};
use crate::household;
use crate::registers;
use crate::rules::{Household, TaxBracket, TaxRules};
use crate::tax_engine::{self, TaxResult};
use crate::tax_year::{self, Preparation, PreparationIssue};
use chrono::{Datelike, NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Serialize;
use std::collections::BTreeSet;
use std::str::FromStr;

fn m(value: Decimal) -> String {
    round(value, 2).normalize().to_string()
}

fn n(value: Decimal) -> String {
    value.normalize().to_string()
}

fn percent(rate: Decimal) -> String {
    n(rate * dec!(100))
}

fn zero() -> ExactDecimal {
    ExactDecimal(dec!(0))
}

pub fn notice_of(profile: &TaxProfileRecord) -> Option<Notice> {
    serde_json::from_slice(&profile.notice_data.0).ok()
}

/// Revenu fiscal de référence d'une année, d'après l'avis importé.
fn notice_reference(payload: &BackupPayload, year: i32) -> Option<Decimal> {
    payload
        .tax_profiles
        .iter()
        .find(|p| p.year == year)
        .and_then(notice_of)
        .and_then(|n| n.reference_income)
}

/// Revenu imposable d'une fiche, d'après ses cases si elle en a, sinon d'après le champ saisi.
fn income_of(payload: &BackupPayload, profile: &TaxProfileRecord) -> ExactDecimal {
    household::from_profile(profile, &portfolio::rules(payload, profile.year))
        .map_or(profile.net_taxable_income, |h| {
            ExactDecimal(h.net_taxable_income)
        })
}

/// La fiche de l'année telle qu'elle est enregistrée ; si elle n'existe pas encore, une fiche
/// reprenant le foyer de l'année précédente. C'est elle qu'on modifie : rien n'y vient des avis.
pub fn stored_profile(payload: &BackupPayload, year: i32) -> TaxProfileRecord {
    payload
        .tax_profiles
        .iter()
        .find(|p| p.year == year)
        .cloned()
        .unwrap_or_else(|| {
            let previous = payload
                .tax_profiles
                .iter()
                .filter(|p| p.year < year)
                .max_by_key(|p| p.year);
            TaxProfileRecord {
                year,
                net_taxable_income: previous.map_or_else(zero, |p| income_of(payload, p)),
                parts: previous.map_or(ExactDecimal(dec!(1)), |p| p.parts),
                is_couple: previous.is_some_and(|p| p.is_couple),
                carried_losses: zero(),
                tax_reductions: zero(),
                tax_credits: zero(),
                withholding_paid: zero(),
                prior_income1: None,
                prior_income2: None,
                prior_income3: None,
                boxes_data: Base64::default(),
                children: previous.map_or(0, |p| p.children),
                advance_received: zero(),
                prior_reference_income1: None,
                prior_reference_income2: None,
                notice_data: Base64::default(),
            }
        })
}

/// La fiche de l'année pour le calcul et l'affichage : les revenus fiscaux de référence manquants
/// viennent des avis importés, relus à chaque fois.
pub fn profile(payload: &BackupPayload, year: i32) -> TaxProfileRecord {
    let mut profile = stored_profile(payload, year);
    profile.prior_reference_income1 = profile
        .prior_reference_income1
        .or_else(|| notice_reference(payload, year - 1).map(ExactDecimal));
    profile.prior_reference_income2 = profile
        .prior_reference_income2
        .or_else(|| notice_reference(payload, year - 2).map(ExactDecimal));
    profile
}

struct Computed {
    profile: TaxProfileRecord,
    rules: TaxRules,
    household: Household,
    preparation: Preparation,
    result: TaxResult,
}

fn compute<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    year: i32,
) -> Result<Computed, String> {
    let profile = profile(payload, year);
    let rules = portfolio::rules(payload, year);
    let household = household::from_profile(&profile, &rules).map_err(|e| e.to_string())?;
    let portfolio = Portfolio::new(payload, zone);
    let preparation = tax_year::prepare(&portfolio.sales, year, &portfolio.splits);
    let result = tax_engine::compute(&preparation.shares, &household, &rules);
    Ok(Computed {
        profile,
        rules,
        household,
        preparation,
        result,
    })
}

fn sale_years<Tz: TimeZone>(payload: &BackupPayload, zone: &Tz) -> BTreeSet<i32> {
    payload
        .sales
        .iter()
        .map(|s| s.sale_date.day(zone).year())
        .collect()
}

/* Revenus du foyer. */

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IncomeScreen {
    pub year: i32,
    pub years: Vec<i32>,
    pub household: IncomeHousehold,
    pub summary: Summary,
    /// Vide tant qu'aucun avis n'est importé.
    pub comparison: Option<Vec<Comparison>>,
    pub has_sales: bool,
    pub sections: Vec<Section>,
    pub box_count: usize,
    pub catalog: Vec<CatalogEntry>,
    pub kinds: Vec<KindEntry>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IncomeHousehold {
    pub parts: String,
    pub is_couple: bool,
    pub children: i64,
    pub advance_received: String,
    pub prior_reference_income1: Option<String>,
    pub prior_reference_income2: Option<String>,
    /// Estimations de l'app, proposées quand le revenu fiscal de référence manque.
    pub estimate1: Option<String>,
    pub estimate2: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Summary {
    pub salary1_gross: Option<String>,
    pub salary1_deduction: String,
    pub salary2_gross: Option<String>,
    pub salary2_deduction: String,
    pub other_income: Option<String>,
    pub deductions: Option<String>,
    pub net_taxable_income: String,
    pub flat_income: Option<String>,
    pub social_base: String,
    pub donations: Option<String>,
    pub childcare: Option<String>,
    pub childcare_retained: String,
    pub childcare_cap: String,
    pub home_employment: Option<String>,
    pub reductions_used: String,
    pub credits: String,
    pub withholding: String,
}

#[derive(Debug, Serialize)]
pub struct Comparison {
    pub label: &'static str,
    pub app: String,
    pub notice: Option<String>,
    pub gap: Option<String>,
    /// Écart d'au plus 2 € (arrondis).
    pub ok: bool,
    pub bold: bool,
}

#[derive(Debug, Serialize)]
pub struct Section {
    pub title: &'static str,
    pub boxes: Vec<BoxRow>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BoxRow {
    pub code: String,
    pub label: String,
    /// Rôle affiché pour une case hors catalogue.
    pub kind_label: Option<&'static str>,
    pub amount: String,
}

#[derive(Debug, Serialize)]
pub struct CatalogEntry {
    pub code: &'static str,
    pub label: &'static str,
    /// Case de vente d'actions : jamais saisie.
    pub computed: bool,
}

#[derive(Debug, Serialize)]
pub struct KindEntry {
    pub id: &'static str,
    pub label: &'static str,
}

fn sections(boxes: &[DeclarationBox]) -> Vec<Section> {
    let mut titles: Vec<&'static str> = Vec::new();
    for (_, _, _, section) in declaration::KINDS {
        if !titles.contains(&section) {
            titles.push(section);
        }
    }
    titles
        .into_iter()
        .filter_map(|title| {
            let mut rows: Vec<BoxRow> = boxes
                .iter()
                .filter(|b| b.kind().section() == title)
                .map(|b| BoxRow {
                    code: b.code.clone(),
                    label: b.label(),
                    kind_label: (!b.known()).then(|| b.kind().label()),
                    amount: n(b.amount),
                })
                .collect();
            rows.sort_by(|a, b| a.code.cmp(&b.code));
            (!rows.is_empty()).then_some(Section { title, boxes: rows })
        })
        .collect()
}

fn comparisons(c: &Computed, reference: &Notice) -> Vec<Comparison> {
    let e = tax_engine::notice(&c.result, &c.household, &c.rules);
    [
        (
            "Revenu imposable",
            e.taxable_income,
            reference.taxable_income,
            false,
        ),
        (
            "Impôt au barème",
            e.progressive_tax,
            reference.progressive_tax,
            false,
        ),
        ("Réductions", e.reductions_used, reference.reductions, false),
        ("Impôt proportionnel", e.flat_tax, reference.flat_tax, false),
        (
            "Impôt sur le revenu net",
            e.net_income_tax(),
            reference.net_income_tax,
            false,
        ),
        (
            "Prélèvements sociaux",
            e.social_charges,
            reference.social_charges,
            false,
        ),
        ("Reste à payer", e.balance(), reference.total_due, true),
        (
            "Revenu fiscal de référence",
            e.reference_income,
            reference.reference_income,
            false,
        ),
    ]
    .into_iter()
    .map(|(label, app, notice, bold)| {
        let app = round(app, 0);
        let gap = notice.map(|v| app - v);
        Comparison {
            label,
            app: n(app),
            notice: notice.map(n),
            gap: gap.map(n),
            ok: gap.is_some_and(|g| g.abs() <= dec!(2)),
            bold,
        }
    })
    .collect()
}

pub fn income<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    today: NaiveDate,
    year: Option<i32>,
) -> Result<IncomeScreen, String> {
    let current = today.year();
    let year = year.unwrap_or(current - 1);
    let mut years = sale_years(payload, zone);
    // Années futures : seulement si la fiche contient déjà des cases.
    for p in &payload.tax_profiles {
        if p.year <= current || household::boxes(p).is_ok_and(|b| !b.is_empty()) {
            years.insert(p.year);
        }
    }
    years.extend([current - 1, current, year]);

    let c = compute(payload, zone, year)?;
    let boxes = household::boxes(&c.profile).map_err(|e| e.to_string())?;
    let kinds: Vec<_> = boxes.iter().map(|b| (b.kind(), b.amount)).collect();
    let s = DeclarationSummary::compute(&kinds, &c.rules);
    let estimate = tax_engine::notice(&c.result, &c.household, &c.rules);
    let positive = |v: Decimal| (v > dec!(0)).then(|| m(v));
    // Revenu fiscal de référence calculé par l'app, pour une année dont les cases sont saisies.
    let estimated = |y: i32| -> Option<String> {
        let stored = payload.tax_profiles.iter().find(|p| p.year == y)?;
        if household::boxes(stored).ok()?.is_empty() {
            return None;
        }
        Some(n(round(
            compute(payload, zone, y).ok()?.result.estimated_rfr,
            0,
        )))
    };
    let p = &c.profile;
    Ok(IncomeScreen {
        year,
        years: years.into_iter().collect(),
        household: IncomeHousehold {
            parts: n(p.parts.0),
            is_couple: p.is_couple,
            children: p.children,
            advance_received: n(p.advance_received.0),
            prior_reference_income1: p.prior_reference_income1.map(|d| n(d.0)),
            prior_reference_income2: p.prior_reference_income2.map(|d| n(d.0)),
            estimate1: p
                .prior_reference_income1
                .is_none()
                .then(|| estimated(year - 1))
                .flatten(),
            estimate2: p
                .prior_reference_income2
                .is_none()
                .then(|| estimated(year - 2))
                .flatten(),
        },
        summary: Summary {
            salary1_gross: positive(s.salary1_gross),
            salary1_deduction: m(s.salary1_deduction),
            salary2_gross: positive(s.salary2_gross),
            salary2_deduction: m(s.salary2_deduction),
            other_income: positive(s.other_income),
            deductions: positive(s.deductions),
            net_taxable_income: m(s.net_taxable_income()),
            flat_income: positive(s.flat_income),
            social_base: m(s.social_base()),
            donations: positive(
                s.donations_hardship + s.donations_hardship_late + s.donations_other,
            ),
            childcare: positive(s.childcare.iter().copied().sum()),
            childcare_retained: m(s
                .childcare
                .iter()
                .map(|v| (*v).min(c.rules.childcare_cap_per_child))
                .sum()),
            childcare_cap: n(c.rules.childcare_cap_per_child),
            home_employment: positive(s.home_employment),
            reductions_used: m(estimate.reductions_used),
            credits: m(estimate.credits),
            withholding: m(s.withholding),
        },
        comparison: notice_of(p).map(|reference| comparisons(&c, &reference)),
        has_sales: !c.preparation.shares.is_empty(),
        box_count: boxes.len(),
        sections: sections(&boxes),
        catalog: declaration::CATALOG
            .iter()
            .map(|(code, label)| CatalogEntry {
                code,
                label,
                computed: BoxKind::of_code(code) == Some(BoxKind::ShareSale),
            })
            .collect(),
        kinds: declaration::KINDS
            .iter()
            // La case 7UQ est au catalogue : son rôle ne se choisit pas à la main.
            .filter(|k| !matches!(k.0, BoxKind::ShareSale | BoxKind::DonationHardshipLate))
            .map(|k| KindEntry {
                id: k.1,
                label: k.2,
            })
            .collect(),
    })
}

/* Aperçus des imports PDF. */

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeclarationPreview {
    pub year: i32,
    pub boxes: Vec<PreviewBox>,
    pub skipped: Vec<BoxRow>,
    pub advance_received: Option<String>,
    pub children: Option<u32>,
}

#[derive(Debug, Serialize)]
pub struct PreviewBox {
    pub code: String,
    pub label: String,
    pub amount: String,
    /// Montant déjà saisi, s'il est différent.
    pub previous: Option<String>,
    pub new: bool,
}

pub fn preview_declaration(
    payload: &BackupPayload,
    declaration: &Declaration,
    year: i32,
) -> DeclarationPreview {
    let existing = household::boxes(&profile(payload, year)).unwrap_or_default();
    DeclarationPreview {
        year,
        boxes: declaration
            .boxes
            .iter()
            .map(|b| {
                let old = existing.iter().find(|e| e.code == b.code);
                PreviewBox {
                    code: b.code.clone(),
                    label: b.label(),
                    amount: n(b.amount),
                    previous: old.filter(|e| e.amount != b.amount).map(|e| n(e.amount)),
                    new: old.is_none(),
                }
            })
            .collect(),
        skipped: declaration
            .skipped_share_boxes
            .iter()
            .map(|b| BoxRow {
                code: b.code.clone(),
                label: b.label(),
                kind_label: None,
                amount: n(b.amount),
            })
            .collect(),
        advance_received: declaration.advance_received.map(n),
        children: declaration.children,
    }
}

/* Fiscalité. */

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaxScreen {
    pub year: i32,
    pub years: Vec<i32>,
    pub issues: Vec<String>,
    pub figures: Figures,
    pub composition: Vec<Segment>,
    pub household: TaxHousehold,
    pub bases: Bases,
    pub taxes: Taxes,
    pub notice: NoticeView,
    pub sales: Vec<TaxSale>,
    pub quotient: Option<Quotient>,
    pub rules: RulesView,
    pub default_rules: RulesView,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Figures {
    pub gross: String,
    pub fees: String,
    pub acquisition_gain: String,
    pub capital_gain: String,
    pub total_tax: String,
    pub effective_rate: String,
    pub net: String,
    pub fx_gain: String,
}

#[derive(Debug, Serialize)]
pub struct Segment {
    pub key: &'static str,
    pub label: &'static str,
    pub value: String,
    pub ratio: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaxHousehold {
    pub box_count: usize,
    pub net_taxable_income: String,
    pub flat_income: Option<String>,
    pub withholding: String,
    pub parts: String,
    pub is_couple: bool,
    pub carried_losses: String,
    pub tax_reductions: String,
    pub tax_credits: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Bases {
    pub acquisition_gain_gross: String,
    pub losses: Option<String>,
    pub acquisition_gain: String,
    pub threshold: String,
    pub under_threshold: String,
    pub allowance_percent: String,
    pub allowance: String,
    pub over_threshold: Option<String>,
    pub capital_gain_gross: String,
    pub carried_losses: Option<String>,
    pub capital_gain: String,
    pub reference_income: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Taxes {
    pub progressive: String,
    pub marginal_percent: String,
    pub flat: String,
    pub flat_percent: String,
    pub income: String,
    pub social_patrimony: String,
    pub social_activity: Option<String>,
    pub salary_contribution: Option<String>,
    pub social: String,
    pub cehr: Option<String>,
    pub cdhr: Option<String>,
    pub total: String,
    /* Cases à déclarer. */
    pub gain_after_allowance: String,
    pub allowance: String,
    pub over_threshold: Option<String>,
    pub capital_gain: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct NoticeView {
    pub taxable_income: String,
    pub progressive_tax: String,
    pub reductions: Option<String>,
    pub reductions_capped: bool,
    pub flat_tax: String,
    pub credits: Option<String>,
    pub high_income: Option<String>,
    pub net_income_tax: String,
    pub social_charges: String,
    pub withholding: String,
    pub advances: Option<String>,
    /// Montant absolu ; `refund` indique le sens.
    pub balance: String,
    pub refund: bool,
    pub real_due: Option<String>,
    pub gap: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaxSale {
    pub date: NaiveDate,
    pub quantity: String,
    pub price_usd: String,
    pub eur_per_usd: String,
    /// Vide tant que le cours ou le taux manque.
    pub gross: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Quotient {
    pub prior_incomes: [Option<String>; 3],
    pub exceeds: Option<bool>,
    pub average: Option<String>,
    pub exceptional: String,
    pub without: String,
    pub with: String,
    pub savings: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RulesView {
    pub brackets: Vec<BracketView>,
    pub quotient_cap: String,
    pub threshold: String,
    pub allowance_percent: String,
    pub social_patrimony_percent: String,
    pub social_activity_percent: String,
    pub salary_contribution_percent: String,
    pub flat_tax_percent: String,
    pub cdhr_percent: Option<String>,
    pub provisional: bool,
    /// Jour de la dernière modification à la main.
    pub updated: Option<NaiveDate>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BracketView {
    pub up_to: Option<String>,
    pub percent: String,
}

pub fn brackets_view(brackets: &[TaxBracket]) -> Vec<BracketView> {
    brackets
        .iter()
        .map(|b| BracketView {
            up_to: b.up_to.map(n),
            percent: percent(b.rate),
        })
        .collect()
}

fn rules_view(rules: &TaxRules, updated: Option<NaiveDate>) -> RulesView {
    RulesView {
        brackets: brackets_view(&rules.brackets),
        quotient_cap: n(rules.quotient_cap_per_half_part),
        threshold: n(rules.acquisition_gain_threshold),
        allowance_percent: percent(rules.acquisition_gain_allowance),
        social_patrimony_percent: percent(rules.social_rate_patrimony),
        social_activity_percent: percent(rules.social_rate_activity),
        salary_contribution_percent: percent(rules.salary_contribution_rate),
        flat_tax_percent: percent(rules.flat_tax_income_rate),
        cdhr_percent: rules.cdhr_rate.map(percent),
        provisional: rules.is_provisional,
        updated,
    }
}

fn french(date: NaiveDate) -> String {
    date.format("%d/%m/%Y").to_string()
}

pub fn tax<Tz: TimeZone>(
    payload: &BackupPayload,
    zone: &Tz,
    today: NaiveDate,
    year: Option<i32>,
) -> Result<TaxScreen, String> {
    let mut years = sale_years(payload, zone);
    if years.is_empty() {
        years.insert(today.year());
    }
    let latest = *years.iter().next_back().expect("au moins une année");
    let year = year.filter(|y| years.contains(y)).unwrap_or(latest);
    let c = compute(payload, zone, year)?;
    let r = &c.result;
    let e = tax_engine::notice(r, &c.household, &c.rules);
    let sales: Vec<_> = registers::build(payload, zone, today, None)
        .sales
        .into_iter()
        .filter(|s| s.date.year() == year)
        .collect();
    let fx_gain: Decimal = sales
        .iter()
        .filter_map(|s| Decimal::from_str(s.fx_gain_eur.as_deref()?).ok())
        .sum();
    let positive = |v: Decimal| (v > dec!(0)).then(|| m(v));
    let ratio = |v: Decimal| {
        if r.gross_proceeds > dec!(0) {
            n(round(v / r.gross_proceeds, 6))
        } else {
            "0".into()
        }
    };
    let composition = [
        ("income", "Impôt sur le revenu", r.income_tax()),
        (
            "social",
            "Prélèvements sociaux et contribution salariale",
            r.social_charges(),
        ),
        ("high", "CEHR et CDHR", r.cehr + r.cdhr),
        ("fees", "Frais", r.fees),
        ("net", "Net", r.net_proceeds()),
    ]
    .into_iter()
    .filter(|(_, _, v)| *v > dec!(0) && r.gross_proceeds > dec!(0))
    .map(|(key, label, v)| Segment {
        key,
        label,
        value: m(v),
        ratio: ratio(v),
    })
    .collect();
    let p = &c.profile;
    let declaration = c.household.declaration.as_ref();
    let quotient = (r.taxable_acquisition_gain() > dec!(0)).then(|| {
        let priors = [p.prior_income1, p.prior_income2, p.prior_income3].map(|v| v.map(|d| d.0));
        let q = tax_engine::quotient(r, &c.household, &c.rules, &priors);
        Quotient {
            prior_incomes: priors.map(|v| v.map(n)),
            exceeds: q.exceeds_average(),
            average: q.average_prior_income.map(m),
            exceptional: m(q.exceptional_income),
            without: m(q.tax_without),
            with: m(q.tax_with),
            savings: m(q.savings()),
        }
    });
    let real_due = notice_of(p).and_then(|n| n.total_due);
    let updated = payload
        .tax_parameters
        .iter()
        .find(|t| t.year == year)
        .map(|t| t.updated_at.day(zone));
    Ok(TaxScreen {
        year,
        years: years.into_iter().collect(),
        issues: c
            .preparation
            .issues
            .iter()
            .map(|issue| match issue {
                PreparationIssue::IncompleteSale { sale_date } => format!(
                    "Vente du {} : cours ou taux de vente à compléter, exclue du calcul.",
                    french(*sale_date)
                ),
                PreparationIssue::MissingVestData {
                    sale_date,
                    vest_date,
                } => format!(
                    "Vente du {} : le lot du {} n'a pas de cours ou de taux au vesting, exclu.",
                    french(*sale_date),
                    french(*vest_date)
                ),
            })
            .collect(),
        figures: Figures {
            gross: m(r.gross_proceeds),
            fees: m(r.fees),
            acquisition_gain: m(r.acquisition_gain),
            capital_gain: m(r.capital_gain),
            total_tax: m(r.total_tax()),
            effective_rate: ratio(r.total_tax()),
            net: m(r.net_proceeds() + fx_gain),
            fx_gain: m(fx_gain),
        },
        composition,
        household: TaxHousehold {
            box_count: household::boxes(p).map_or(0, |b| b.len()),
            net_taxable_income: n(c.household.net_taxable_income),
            flat_income: declaration.and_then(|d| positive(d.flat_income)),
            withholding: n(declaration.map_or(p.withholding_paid.0, |d| d.withholding)),
            parts: n(p.parts.0),
            is_couple: p.is_couple,
            carried_losses: n(p.carried_losses.0),
            tax_reductions: n(p.tax_reductions.0),
            tax_credits: n(p.tax_credits.0),
        },
        bases: Bases {
            acquisition_gain_gross: m(r.acquisition_gain_gross),
            losses: positive(r.losses_on_acquisition_gain),
            acquisition_gain: m(r.acquisition_gain),
            threshold: n(c.rules.acquisition_gain_threshold),
            under_threshold: m(r.acquisition_gain_under_threshold),
            allowance_percent: percent(c.rules.acquisition_gain_allowance),
            allowance: m(r.allowance),
            over_threshold: positive(r.acquisition_gain_over_threshold),
            capital_gain_gross: m(r.capital_gain_gross),
            carried_losses: positive(r.carried_losses_used),
            capital_gain: m(r.capital_gain),
            reference_income: m(r.estimated_rfr),
        },
        taxes: Taxes {
            progressive: m(r.progressive_tax),
            marginal_percent: percent(r.marginal_rate),
            flat: m(r.flat_tax),
            flat_percent: percent(c.rules.flat_tax_income_rate),
            income: m(r.income_tax()),
            social_patrimony: m(r.social_patrimony),
            social_activity: positive(r.social_activity),
            salary_contribution: positive(r.salary_contribution),
            social: m(r.social_charges()),
            cehr: positive(r.cehr),
            cdhr: positive(r.cdhr),
            total: m(r.total_tax()),
            gain_after_allowance: m(r.declaration_gain_after_allowance()),
            allowance: m(r.declaration_allowance()),
            over_threshold: positive(r.acquisition_gain_over_threshold),
            capital_gain: m(r.capital_gain),
        },
        notice: NoticeView {
            taxable_income: m(e.taxable_income),
            progressive_tax: m(e.progressive_tax),
            reductions: positive(e.reductions_used),
            reductions_capped: e.reductions_capped,
            flat_tax: m(e.flat_tax),
            credits: positive(e.credits),
            high_income: positive(e.high_income_contributions),
            net_income_tax: m(e.net_income_tax()),
            social_charges: m(e.social_charges),
            withholding: m(e.withholding_paid),
            advances: positive(e.advances),
            balance: m(e.balance().abs()),
            refund: e.balance() < dec!(0),
            real_due: real_due.map(n),
            gap: real_due.map(|due| m(e.balance() - due)),
        },
        sales: sales
            .into_iter()
            .map(|s| TaxSale {
                date: s.date,
                quantity: s.quantity,
                price_usd: s.price_usd,
                eur_per_usd: s.eur_per_usd,
                gross: s.gross_eur,
            })
            .collect(),
        quotient,
        rules: rules_view(&c.rules, updated),
        default_rules: rules_view(&TaxRules::defaults(year), None),
    })
}
