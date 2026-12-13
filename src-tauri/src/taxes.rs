//! Revenus du foyer, fiscalité et imports PDF.

use crate::{market, App, Session, CLOSED};
use chrono::Local;
use serde::Serialize;
use tauri::State;
use vestora_core::declaration::DeclarationBox;
#[cfg(target_os = "macos")]
use vestora_core::declaration_import as read;
use vestora_core::declaration_import::{Declaration, Notice};
use vestora_core::fiscal::{self, BracketView, DeclarationPreview, IncomeScreen, TaxScreen};

fn with_session<T>(
    state: &App,
    read: impl FnOnce(&Session) -> Result<T, String>,
) -> Result<T, String> {
    let guard = state.session.lock().expect("session");
    read(guard.as_ref().ok_or(CLOSED)?)
}

#[tauri::command(async)]
pub fn income_screen(state: State<'_, App>, year: Option<i32>) -> Result<IncomeScreen, String> {
    with_session(&state, |session| {
        fiscal::income(&session.payload, &Local, Local::now().date_naive(), year)
    })
}

#[tauri::command(async)]
pub fn tax_screen(state: State<'_, App>, year: Option<i32>) -> Result<TaxScreen, String> {
    with_session(&state, |session| {
        fiscal::tax(&session.payload, &Local, Local::now().date_naive(), year)
    })
}

/// Aperçu à vérifier, et les valeurs à renvoyer telles quelles pour l'enregistrement.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadDeclaration {
    preview: DeclarationPreview,
    boxes: Vec<DeclarationBox>,
}

#[cfg(target_os = "macos")]
fn declaration_of(path: &str) -> Result<(Declaration, Option<i32>), String> {
    let text = crate::pdf::layout_text(path)?;
    let mut declaration = read::declaration(&text);
    if declaration.boxes.is_empty() {
        declaration = read::declaration(&crate::pdf::plain_text(path)?);
    }
    Ok((declaration, read::year(&text)))
}

#[cfg(target_os = "macos")]
fn notice_of(path: &str) -> Result<(Notice, Option<i32>), String> {
    let text = crate::pdf::layout_text(path)?;
    // D'abord la lecture par position (intitulé et montant à la même hauteur), puis le texte.
    let mut notice = read::notice_from(crate::pdf::line_finder(path)?);
    notice.fill(read::notice(&text));
    Ok((notice, read::year(&text)))
}

#[cfg(not(target_os = "macos"))]
fn declaration_of(_path: &str) -> Result<(Declaration, Option<i32>), String> {
    Err("La lecture des PDF n'existe que sur Mac.".into())
}

#[cfg(not(target_os = "macos"))]
fn notice_of(_path: &str) -> Result<(Notice, Option<i32>), String> {
    Err("La lecture des PDF n'existe que sur Mac.".into())
}

#[tauri::command(async)]
pub fn read_declaration(
    state: State<'_, App>,
    path: String,
    year: i32,
) -> Result<ReadDeclaration, String> {
    let (declaration, detected) = declaration_of(&path)?;
    if declaration.boxes.is_empty() && declaration.skipped_share_boxes.is_empty() {
        return Err(
            "Aucune case trouvée : est-ce bien le récapitulatif de la déclaration en ligne ?"
                .into(),
        );
    }
    with_session(&state, |session| {
        Ok(ReadDeclaration {
            preview: fiscal::preview_declaration(
                &session.payload,
                &declaration,
                detected.unwrap_or(year),
            ),
            boxes: declaration.boxes.clone(),
        })
    })
}

#[derive(Serialize)]
pub struct ReadNotice {
    year: i32,
    notice: Notice,
}

#[tauri::command(async)]
pub fn read_notice(path: String, year: i32) -> Result<ReadNotice, String> {
    let (notice, detected) = notice_of(&path)?;
    if notice.taxable_income.is_none() && notice.reference_income.is_none() {
        return Err("Aucun montant reconnu : est-ce bien un avis d'impôt sur le revenu ?".into());
    }
    Ok(ReadNotice {
        year: detected.unwrap_or(year),
        notice,
    })
}

#[derive(Serialize)]
pub struct OfficialBareme {
    year: i32,
    brackets: Vec<BracketView>,
}

#[tauri::command(async)]
pub fn official_bareme(state: State<'_, App>) -> Result<OfficialBareme, String> {
    // La démonstration ne touche pas au réseau.
    if with_session(&state, |s| Ok(s.password.is_none()))? {
        return Err("Pas de réseau en démonstration.".into());
    }
    let bareme = market::official_bareme()?;
    Ok(OfficialBareme {
        year: bareme.year,
        brackets: fiscal::brackets_view(&bareme.brackets),
    })
}
