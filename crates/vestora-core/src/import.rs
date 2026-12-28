//! Imports CSV : calendrier de vesting (tableau de suivi exporté d'Excel) et cours de vesting.

use crate::backup::json::ExactDecimal;
use crate::backup::payload::{BackupPayload, GrantRecord, LotRecord, SaleLineRecord, SaleRecord};
use crate::edition::date_for;
use chrono::{NaiveDate, TimeZone};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::Serialize;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::str::FromStr;
use uuid::Uuid;

/// Texte en UTF-8, sinon en Windows-1252 (export Excel), sans marque d'ordre des octets.
pub fn read_text(data: &[u8]) -> String {
    const HIGH: &str = "€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8d}Ž\u{8f}\u{90}‘’“”•–—˜™š›œ\u{9d}žŸ";
    match std::str::from_utf8(data) {
        Ok(text) => text.trim_start_matches('\u{feff}').to_string(),
        Err(_) => {
            let high: Vec<char> = HIGH.chars().collect();
            data.iter()
                .map(|&b| match b {
                    0x80..=0x9f => high[usize::from(b - 0x80)],
                    _ => char::from(b),
                })
                .collect()
        }
    }
}

/// Point-virgule si le début du fichier en contient au moins autant que de virgules.
pub fn detect_delimiter(text: &str) -> char {
    let sample: Vec<char> = text.chars().take(4000).collect();
    let count = |c| sample.iter().filter(|&&x| x == c).count();
    if count(';') >= count(',') {
        ';'
    } else {
        ','
    }
}

/// Découpe un CSV, en gérant les guillemets et les retours à la ligne entre guillemets.
pub fn parse_rows(text: &str, delimiter: char) -> Vec<Vec<String>> {
    let mut rows = Vec::new();
    let mut row: Vec<String> = Vec::new();
    let mut field = String::new();
    let mut quoted = false;
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if quoted {
            match c {
                '"' if chars.peek() == Some(&'"') => {
                    chars.next();
                    field.push('"');
                }
                '"' => quoted = false,
                _ => field.push(c),
            }
        } else if c == '"' {
            quoted = true;
        } else if c == delimiter {
            row.push(std::mem::take(&mut field));
        } else if c == '\n' || c == '\r' {
            if c == '\r' && chars.peek() == Some(&'\n') {
                chars.next();
            }
            row.push(std::mem::take(&mut field));
            rows.push(std::mem::take(&mut row));
        } else {
            field.push(c);
        }
    }
    if !field.is_empty() || !row.is_empty() {
        row.push(field);
        rows.push(row);
    }
    rows
}

/// Lit « 2 400 », « $52,10 », « 0,8500 € », « 1,234.56 » ou « 1.234,56 ».
pub fn parse_number(text: &str) -> Option<Decimal> {
    let kept: String = text
        .chars()
        .filter(|c| c.is_ascii_digit() || matches!(c, ',' | '.' | '-'))
        .collect();
    if !kept.chars().any(|c| c.is_ascii_digit()) {
        return None;
    }
    let clean = match (kept.rfind(','), kept.rfind('.')) {
        (Some(comma), Some(dot)) if comma > dot => kept.replace('.', "").replace(',', "."),
        (Some(_), Some(_)) => kept.replace(',', ""),
        (Some(_), None) => kept.replace(',', "."),
        _ => kept,
    };
    Decimal::from_str(&clean).ok()
}

/// Lit « 15/03/2026 » ou « 2026-03-15 ».
pub fn parse_date(text: &str) -> Option<NaiveDate> {
    let text = text.trim();
    let (separator, iso) = if text.contains('/') {
        ('/', false)
    } else {
        ('-', true)
    };
    let parts: Vec<u32> = text
        .split(separator)
        .map(|p| p.parse().ok())
        .collect::<Option<_>>()?;
    let [a, b, c] = parts[..] else { return None };
    let (day, month, year) = if iso { (c, b, a) } else { (a, b, c) };
    NaiveDate::from_ymd_opt(i32::try_from(year).ok()?, month, day).filter(|_| year > 1900)
}

fn french(date: NaiveDate) -> String {
    date.format("%d/%m/%Y").to_string()
}

/// Minuscules, sans accents, espaces et retours à la ligne réduits à un espace.
fn normalize(text: &str) -> String {
    text.to_lowercase()
        .chars()
        .map(|c| match c {
            'à' | 'â' | 'ä' => 'a',
            'é' | 'è' | 'ê' | 'ë' => 'e',
            'î' | 'ï' => 'i',
            'ô' | 'ö' => 'o',
            'ù' | 'û' | 'ü' => 'u',
            'ç' => 'c',
            '’' => '\'',
            _ => c,
        })
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

#[derive(Clone, Debug, PartialEq)]
pub struct ImportedLot {
    pub vest_date: NaiveDate,
    pub quantity: Decimal,
    pub fmv_usd: Option<Decimal>,
    pub eur_per_usd: Option<Decimal>,
    /// Date de vente si le fichier indique le lot comme déjà vendu.
    pub sold_on: Option<NaiveDate>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ImportedGrant {
    pub grant_date: NaiveDate,
    pub number: String,
    pub total_shares: Decimal,
    pub lots: Vec<ImportedLot>,
}

impl ImportedGrant {
    pub fn lots_total(&self) -> Decimal {
        self.lots.iter().map(|l| l.quantity).sum()
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct CalendarImport {
    pub grants: Vec<ImportedGrant>,
    pub warnings: Vec<String>,
}

/// Lots vendus regroupés par date de vente : (numéro d'attribution, vesting, quantité).
type ImportedSales = BTreeMap<NaiveDate, Vec<(String, NaiveDate, Decimal)>>;

impl CalendarImport {
    pub fn sales(&self) -> ImportedSales {
        let mut sales = ImportedSales::new();
        for grant in &self.grants {
            for lot in &grant.lots {
                if let Some(date) = lot.sold_on {
                    sales.entry(date).or_default().push((
                        grant.number.clone(),
                        lot.vest_date,
                        lot.quantity,
                    ));
                }
            }
        }
        sales
    }
}

struct Columns {
    grant_date: usize,
    grant_id: usize,
    vest_date: usize,
    rate: usize,
    total: usize,
    fmv: usize,
    sellable: Option<usize>,
    sale_date: Option<usize>,
}

fn columns(header: &[String]) -> Result<Columns, String> {
    let cells: Vec<String> = header.iter().map(|c| normalize(c)).collect();
    let find = |name: &str, wanted: &dyn Fn(&str) -> bool| {
        cells
            .iter()
            .position(|c| wanted(c))
            .ok_or_else(|| format!("Colonne « {name} » introuvable dans l'en-tête."))
    };
    Ok(Columns {
        grant_date: find("Date d'attribution", &|c| c.contains("attribution"))?,
        grant_id: find("Grant ID", &|c| c.contains("grant"))?,
        vest_date: find("Date d'acquisition", &|c| {
            c.contains("date") && c.contains("acquisition")
        })?,
        rate: find("Taux de change", &|c| c.contains("taux"))?,
        // « Nombre d'actions » couvre deux colonnes : total de l'attribution, puis quantité du lot.
        total: find("Nombre d'actions", &|c| c.contains("nombre"))?,
        // « Valeur d'acquisition » couvre deux colonnes : en dollars, puis en euros.
        fmv: find("Valeur d'acquisition", &|c| {
            c.contains("valeur") && c.contains("acquisition")
        })?,
        sellable: cells.iter().position(|c| c.contains("vendable")),
        sale_date: cells.iter().position(|c| c.contains("date de vente")),
    })
}

/// Point-virgule ou virgule, une ligne par lot ; les cellules fusionnées ne sont remplies que sur
/// la première ligne de leur bloc.
pub fn parse_calendar(text: &str) -> Result<CalendarImport, String> {
    let rows = parse_rows(text, detect_delimiter(text));
    let header = rows
        .iter()
        .position(|row| {
            let cells: Vec<String> = row.iter().map(|c| normalize(c)).collect();
            cells.iter().any(|c| c.contains("grant"))
                && cells.iter().any(|c| c.contains("acquisition"))
        })
        .ok_or("Ligne d'en-tête introuvable : le fichier doit contenir les colonnes « Date d'attribution », « Grant ID » et « Date d'acquisition ».")?;
    let col = columns(&rows[header])?;

    let mut grants: Vec<ImportedGrant> = Vec::new();
    let mut warnings = Vec::new();
    let mut sold_on = None;
    for (index, row) in rows.iter().enumerate().skip(header + 1) {
        let line = index + 1;
        let cell = |i: usize| row.get(i).map_or("", |c| c.trim());
        let Some(vest_date) = parse_date(cell(col.vest_date)) else {
            continue;
        };
        let grant_text = cell(col.grant_date);
        if !grant_text.is_empty() {
            let Some(grant_date) = parse_date(grant_text) else {
                warnings.push(format!(
                    "Ligne {line} : date d'attribution illisible (« {grant_text} »), ligne ignorée."
                ));
                continue;
            };
            grants.push(ImportedGrant {
                grant_date,
                number: cell(col.grant_id).to_string(),
                total_shares: parse_number(cell(col.total)).unwrap_or_default(),
                lots: Vec::new(),
            });
            sold_on = None;
        }
        let Some(grant) = grants.last_mut() else {
            warnings.push(format!("Ligne {line} : lot sans attribution, ignoré."));
            continue;
        };
        if let Some(sellable) = col.sellable {
            let status = cell(sellable);
            if !status.is_empty() {
                if normalize(status).contains("vendu") {
                    sold_on = col.sale_date.and_then(|i| parse_date(cell(i)));
                    if sold_on.is_none() {
                        warnings.push(format!(
                            "Ligne {line} : lots indiqués comme vendus, sans date de vente lisible."
                        ));
                    }
                } else {
                    sold_on = None;
                }
            }
        }
        let Some(quantity) = parse_number(cell(col.total + 1)).filter(|q| *q > dec!(0)) else {
            warnings.push(format!("Ligne {line} : quantité illisible, lot ignoré."));
            continue;
        };
        let positive = |i| parse_number(cell(i)).filter(|v| *v > dec!(0));
        let (mut fmv_usd, mut eur_per_usd) = (positive(col.fmv), positive(col.rate));
        if fmv_usd.is_none() != eur_per_usd.is_none() {
            warnings.push(format!(
                "Ligne {line} : cours ou taux manquant, lot importé sans valeur au vesting."
            ));
            (fmv_usd, eur_per_usd) = (None, None);
        }
        let mut lot_sold_on = sold_on;
        if let Some(sold) = lot_sold_on.filter(|s| *s < vest_date) {
            warnings.push(format!(
                "Ligne {line} : vente du {} antérieure au vesting, ignorée pour ce lot.",
                french(sold)
            ));
            lot_sold_on = None;
        }
        grant.lots.push(ImportedLot {
            vest_date,
            quantity,
            fmv_usd,
            eur_per_usd,
            sold_on: lot_sold_on,
        });
    }

    if grants.iter().all(|g| g.lots.is_empty()) {
        return Err("Aucun lot trouvé dans le fichier.".into());
    }
    for grant in &grants {
        if grant.total_shares > dec!(0) && grant.lots_total() != grant.total_shares {
            let name = if grant.number.is_empty() {
                french(grant.grant_date)
            } else {
                format!("n° {}", grant.number)
            };
            warnings.push(format!(
                "Attribution {name} : les lots totalisent {} actions pour {} attribuées.",
                grant.lots_total().normalize(),
                grant.total_shares.normalize()
            ));
        }
    }
    Ok(CalendarImport { grants, warnings })
}

#[derive(Debug, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub grants_created: usize,
    pub lots_created: usize,
    pub sales_created: usize,
    pub skipped_grants: Vec<String>,
    pub skipped_sales: Vec<NaiveDate>,
    pub unmatched_sale_lines: usize,
}

/// Numéros des attributions déjà enregistrées.
pub fn existing_numbers(payload: &BackupPayload) -> HashSet<String> {
    payload
        .grants
        .iter()
        .map(|g| g.grant_number.clone())
        .filter(|n| !n.is_empty())
        .collect()
}

/// Ajoute le contenu du fichier sans créer de doublons.
pub fn apply_calendar<Tz: TimeZone>(
    payload: &mut BackupPayload,
    plan: &CalendarImport,
    zone: &Tz,
) -> Report {
    let mut report = Report::default();
    // Lots par numéro d'attribution et jour de vesting, pour rattacher les ventes.
    let mut index: HashMap<(String, NaiveDate), Uuid> = payload
        .grants
        .iter()
        .filter(|g| !g.grant_number.is_empty())
        .flat_map(|g| {
            g.lots
                .iter()
                .map(|l| ((g.grant_number.clone(), l.vest_date.day(zone)), l.uuid))
        })
        .collect();
    let mut seen = existing_numbers(payload);
    let unnamed: HashSet<NaiveDate> = payload
        .grants
        .iter()
        .filter(|g| g.grant_number.is_empty())
        .map(|g| g.grant_date.day(zone))
        .collect();

    for imported in plan.grants.iter().filter(|g| !g.lots.is_empty()) {
        if imported.number.is_empty() {
            if unnamed.contains(&imported.grant_date) {
                report.skipped_grants.push(french(imported.grant_date));
                continue;
            }
        } else if !seen.insert(imported.number.clone()) {
            report.skipped_grants.push(imported.number.clone());
            continue;
        }
        let lots: Vec<LotRecord> = imported
            .lots
            .iter()
            .map(|lot| {
                let uuid = Uuid::new_v4();
                if !imported.number.is_empty() {
                    index.insert((imported.number.clone(), lot.vest_date), uuid);
                }
                LotRecord {
                    uuid,
                    vest_date: date_for(None, lot.vest_date, zone),
                    raw_quantity: ExactDecimal(lot.quantity),
                    fmv_usd: lot.fmv_usd.map(ExactDecimal),
                    eur_per_usd: lot.eur_per_usd.map(ExactDecimal),
                    fx_source: "imported".into(),
                }
            })
            .collect();
        report.grants_created += 1;
        report.lots_created += lots.len();
        let shares = if imported.total_shares > dec!(0) {
            imported.total_shares
        } else {
            imported.lots_total()
        };
        payload.grants.push(GrantRecord {
            uuid: Uuid::new_v4(),
            grant_number: imported.number.clone(),
            grant_date: date_for(None, imported.grant_date, zone),
            shares_granted: ExactDecimal(shares),
            note: String::new(),
            lots,
        });
    }

    let existing_days: HashSet<NaiveDate> = payload
        .sales
        .iter()
        .map(|s| s.sale_date.day(zone))
        .collect();
    for (date, lines) in plan.sales() {
        if existing_days.contains(&date) {
            report.skipped_sales.push(date);
            continue;
        }
        let records = lines
            .into_iter()
            .filter_map(|(number, vest, quantity)| {
                let Some(lot) = index.get(&(number, vest)) else {
                    report.unmatched_sale_lines += 1;
                    return None;
                };
                Some(SaleLineRecord {
                    uuid: Uuid::new_v4(),
                    raw_quantity: ExactDecimal(quantity),
                    lot_uuid: Some(*lot),
                })
            })
            .collect();
        report.sales_created += 1;
        payload.sales.push(SaleRecord {
            uuid: Uuid::new_v4(),
            sale_date: date_for(None, date, zone),
            price_usd: ExactDecimal(dec!(0)),
            eur_per_usd: ExactDecimal(dec!(0)),
            fx_source: "imported".into(),
            fees_usd: ExactDecimal(dec!(0)),
            other_fees_eur: ExactDecimal(dec!(0)),
            note: "Importée : cours et taux de vente à compléter.".into(),
            broker: Some(String::new()),
            repatriation_eur_per_usd: None,
            repatriation_date: None,
            lines: records,
        });
    }
    report
}

/// Cours par date de vesting lus dans un fichier « date ; cours », et lignes écartées.
pub fn parse_vest_prices(text: &str) -> (BTreeMap<NaiveDate, Decimal>, Vec<String>) {
    let mut prices = BTreeMap::new();
    let mut warnings = Vec::new();
    for (index, row) in parse_rows(text, detect_delimiter(text)).iter().enumerate() {
        let Some(date) = row.first().and_then(|c| parse_date(c)) else {
            continue;
        };
        let cell = row.get(1).map_or("", |c| c.as_str());
        let Some(price) = parse_number(cell).filter(|p| *p > dec!(0)) else {
            warnings.push(format!(
                "Ligne {} : cours illisible (« {cell} »), ignorée.",
                index + 1
            ));
            continue;
        };
        if prices.insert(date, price).is_some_and(|old| old != price) {
            warnings.push(format!(
                "Ligne {} : le {} apparaît deux fois avec des cours différents ; le dernier est retenu.",
                index + 1,
                french(date)
            ));
        }
    }
    (prices, warnings)
}

/// Applique les cours à tous les lots de chaque date ; les taux ne changent pas.
pub fn apply_vest_prices<Tz: TimeZone>(
    payload: &mut BackupPayload,
    prices: &BTreeMap<NaiveDate, Decimal>,
    zone: &Tz,
) -> usize {
    let mut changed = 0;
    for lot in payload.grants.iter_mut().flat_map(|g| &mut g.lots) {
        if let Some(price) = prices.get(&lot.vest_date.day(zone)) {
            if lot.fmv_usd.map(|v| v.0) != Some(*price) {
                lot.fmv_usd = Some(ExactDecimal(*price));
                changed += 1;
            }
        }
    }
    changed
}

/* Aperçus affichés avant d'importer. */

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CalendarPreview {
    pub grants: Vec<GrantPreview>,
    pub sales: Vec<SalePreview>,
    pub lot_count: usize,
    /// Lots avec cours et taux au vesting.
    pub priced_count: usize,
    pub warnings: Vec<String>,
    /// Faux si tout est déjà enregistré.
    pub can_import: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GrantPreview {
    pub date: NaiveDate,
    pub number: String,
    pub shares: String,
    pub lots: usize,
    pub mismatch: bool,
    pub existing: bool,
}

#[derive(Debug, Serialize)]
pub struct SalePreview {
    pub date: NaiveDate,
    pub quantity: String,
    pub lots: usize,
}

pub fn preview_calendar<Tz: TimeZone>(
    payload: &BackupPayload,
    plan: &CalendarImport,
    zone: &Tz,
) -> CalendarPreview {
    let numbers = existing_numbers(payload);
    let unnamed: HashSet<NaiveDate> = payload
        .grants
        .iter()
        .filter(|g| g.grant_number.is_empty())
        .map(|g| g.grant_date.day(zone))
        .collect();
    let sale_days: HashSet<NaiveDate> = payload
        .sales
        .iter()
        .map(|s| s.sale_date.day(zone))
        .collect();
    // Ce que l'import créerait réellement.
    let report = apply_calendar(&mut payload.clone(), plan, zone);
    CalendarPreview {
        grants: plan
            .grants
            .iter()
            .map(|g| GrantPreview {
                date: g.grant_date,
                number: g.number.clone(),
                shares: g.total_shares.normalize().to_string(),
                lots: g.lots.len(),
                mismatch: g.total_shares > dec!(0) && g.lots_total() != g.total_shares,
                existing: if g.number.is_empty() {
                    unnamed.contains(&g.grant_date)
                } else {
                    numbers.contains(&g.number)
                },
            })
            .collect(),
        sales: plan
            .sales()
            .into_iter()
            .filter(|(date, _)| !sale_days.contains(date))
            .map(|(date, lines)| SalePreview {
                date,
                quantity: lines
                    .iter()
                    .map(|l| l.2)
                    .sum::<Decimal>()
                    .normalize()
                    .to_string(),
                lots: lines.len(),
            })
            .collect(),
        lot_count: plan.grants.iter().map(|g| g.lots.len()).sum(),
        priced_count: plan
            .grants
            .iter()
            .flat_map(|g| &g.lots)
            .filter(|l| l.fmv_usd.is_some())
            .count(),
        warnings: plan.warnings.clone(),
        can_import: report.grants_created + report.sales_created > 0,
    }
}

#[derive(Debug, Serialize)]
pub struct PricePreview {
    pub rows: Vec<PriceRow>,
    /// Nombre de lots dont le cours changerait.
    pub changes: usize,
    pub warnings: Vec<String>,
}

#[derive(Debug, Serialize)]
pub struct PriceRow {
    pub date: NaiveDate,
    pub lots: usize,
    pub current: Vec<String>,
    pub price: String,
    pub changes: usize,
}

pub fn preview_vest_prices<Tz: TimeZone>(
    payload: &BackupPayload,
    text: &str,
    zone: &Tz,
) -> Result<PricePreview, String> {
    let (prices, warnings) = parse_vest_prices(text);
    if prices.is_empty() {
        return Err("Aucune ligne « date ; cours » lisible dans ce fichier.".into());
    }
    let rows: Vec<PriceRow> = prices
        .into_iter()
        .map(|(date, price)| {
            let lots: Vec<_> = payload
                .grants
                .iter()
                .flat_map(|g| &g.lots)
                .filter(|l| l.vest_date.day(zone) == date)
                .collect();
            let mut current: Vec<Decimal> =
                lots.iter().filter_map(|l| l.fmv_usd.map(|v| v.0)).collect();
            current.sort();
            current.dedup();
            PriceRow {
                date,
                lots: lots.len(),
                changes: lots
                    .iter()
                    .filter(|l| l.fmv_usd.map(|v| v.0) != Some(price))
                    .count(),
                current: current.iter().map(|v| v.normalize().to_string()).collect(),
                price: price.normalize().to_string(),
            }
        })
        .collect();
    Ok(PricePreview {
        changes: rows.iter().map(|r| r.changes).sum(),
        rows,
        warnings,
    })
}
