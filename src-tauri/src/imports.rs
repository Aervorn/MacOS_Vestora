//! Imports CSV et vérification des cours et taux.

use crate::{market, mutate, App, Edited, CLOSED};
use chrono::{Days, Local, NaiveDate};
use serde::Serialize;
use tauri::{AppHandle, State};
use vestora_core::backup::payload::BackupPayload;
use vestora_core::dashboard;
use vestora_core::import::{self, CalendarPreview, PricePreview, Report};
use vestora_core::verification::{self as check, Options, Rates, Scope, Verification};

fn read(path: &str) -> Result<String, String> {
    let data = std::fs::read(path).map_err(|_| "Fichier illisible.".to_string())?;
    Ok(import::read_text(&data))
}

fn with_payload<T>(
    state: &App,
    read: impl FnOnce(&BackupPayload) -> Result<T, String>,
) -> Result<T, String> {
    let guard = state.session.lock().expect("session");
    read(&guard.as_ref().ok_or(CLOSED)?.payload)
}

#[tauri::command(async)]
pub fn preview_calendar(state: State<'_, App>, path: String) -> Result<CalendarPreview, String> {
    let plan = import::parse_calendar(&read(&path)?)?;
    with_payload(&state, |payload| {
        Ok(import::preview_calendar(payload, &plan, &Local))
    })
}

#[derive(Serialize)]
pub struct Imported<T> {
    report: T,
    edited: Edited,
}

#[tauri::command(async)]
pub fn import_calendar(
    app: AppHandle,
    state: State<'_, App>,
    path: String,
) -> Result<Imported<Report>, String> {
    let plan = import::parse_calendar(&read(&path)?)?;
    let (report, edited) = mutate(&app, &state, |payload| {
        Ok(import::apply_calendar(payload, &plan, &Local))
    })?;
    Ok(Imported { report, edited })
}

#[tauri::command(async)]
pub fn preview_prices(state: State<'_, App>, path: String) -> Result<PricePreview, String> {
    let text = read(&path)?;
    with_payload(&state, |payload| {
        import::preview_vest_prices(payload, &text, &Local)
    })
}

/// Nombre de lots modifiés.
#[tauri::command(async)]
pub fn import_prices(
    app: AppHandle,
    state: State<'_, App>,
    path: String,
) -> Result<Imported<usize>, String> {
    let (prices, _) = import::parse_vest_prices(&read(&path)?);
    let (report, edited) = mutate(&app, &state, |payload| {
        Ok(import::apply_vest_prices(payload, &prices, &Local))
    })?;
    Ok(Imported { report, edited })
}

/// Lit les cours et les taux de référence ; renvoie ce qui n'a pas pu l'être.
#[tauri::command(async)]
pub fn load_references(state: State<'_, App>) -> Result<Vec<String>, String> {
    // Le verrou n'est pas gardé pendant les appels réseau.
    let (symbol, dates, demo) = {
        let guard = state.session.lock().expect("session");
        let session = guard.as_ref().ok_or(CLOSED)?;
        (
            dashboard::symbol(&session.payload),
            check::operation_dates(&session.payload, &Local),
            session.password.is_none(),
        )
    };
    let mut notes = Vec::new();
    let mut prices = Default::default();
    let mut rates = Rates::new();
    let (Some(first), Some(last)) = (dates.first().copied(), dates.last().copied()) else {
        return Ok(notes);
    };
    if demo {
        notes.push("Pas de réseau en démonstration.".into());
    } else {
        // Un appel par jour ; au premier échec, inutile d'insister.
        for day in &dates {
            match market::ecb_eur_per_usd_on(*day) {
                Ok(rate) => {
                    rates.insert(*day, rate);
                }
                Err(e) => {
                    notes.push(format!("Taux BCE indisponibles : {e}"));
                    break;
                }
            }
        }
        match (market::api_key(), symbol) {
            (Some(key), Some(symbol)) => {
                // Quelques jours avant pour la veille, quelques jours après pour les week-ends.
                let shift = |d: Option<NaiveDate>, fallback| d.unwrap_or(fallback);
                let start = shift(first.checked_sub_days(Days::new(7)), first);
                let end = shift(last.checked_add_days(Days::new(10)), last);
                match market::bars(&symbol, &key, start, end) {
                    Ok(bars) => prices = bars,
                    Err(e) => notes.push(e),
                }
            }
            (None, _) => notes.push("Cours non vérifiés : ajoute ta clé Twelve Data.".into()),
            (_, None) => notes.push("Cours non vérifiés : aucune action suivie.".into()),
        }
    }
    let mut guard = state.session.lock().expect("session");
    guard.as_mut().ok_or(CLOSED)?.references = Some((prices, rates));
    Ok(notes)
}

#[tauri::command(async)]
pub fn verification(state: State<'_, App>, options: Options) -> Result<Verification, String> {
    let guard = state.session.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    let (prices, rates) = session.references.clone().unwrap_or_default();
    Ok(check::build(
        &session.payload,
        &Local,
        &prices,
        &rates,
        options,
    ))
}

#[tauri::command(async)]
pub fn replace_references(
    app: AppHandle,
    state: State<'_, App>,
    options: Options,
    dates: Vec<NaiveDate>,
    scope: Scope,
) -> Result<Imported<usize>, String> {
    let (prices, rates) = {
        let guard = state.session.lock().expect("session");
        let session = guard.as_ref().ok_or(CLOSED)?;
        session.references.clone().unwrap_or_default()
    };
    let (report, edited) = mutate(&app, &state, |payload| {
        Ok(check::replace(
            payload, &Local, &prices, &rates, options, &dates, scope,
        ))
    })?;
    Ok(Imported { report, edited })
}
