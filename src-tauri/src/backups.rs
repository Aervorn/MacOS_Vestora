//! Sauvegarde automatique dans iCloud Drive (ou un dossier choisi). Une sauvegarde est une copie
//! chiffrée des données, avec le même mot de passe, restaurable comme une importation.

use crate::{data_file, store, writes, App, CLOSED};
use chrono::{Local, NaiveDate};
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use tauri::{AppHandle, Manager, State};
use vestora_core::backup_files;

/// Propre à ce Mac, hors des données sauvegardées.
#[derive(Default, Serialize, Deserialize)]
struct Config {
    off: bool,
    folder: Option<PathBuf>,
    last_day: Option<NaiveDate>,
    last_at: Option<String>,
    fingerprint: Option<String>,
}

const CONFIG: &str = "sauvegarde-auto.json";

fn config(app: &AppHandle) -> Config {
    data_file(app, CONFIG)
        .ok()
        .and_then(|p| fs::read(p).ok())
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

fn keep(app: &AppHandle, config: &Config) -> Result<(), String> {
    let bytes = serde_json::to_vec(config).map_err(|e| e.to_string())?;
    fs::write(data_file(app, CONFIG)?, bytes)
        .map_err(|_| "Le réglage n'a pas pu être enregistré.".into())
}

fn icloud_root(app: &AppHandle) -> Result<PathBuf, String> {
    let home = app.path().home_dir().map_err(|e| e.to_string())?;
    Ok(home.join("Library/Mobile Documents/com~apple~CloudDocs"))
}

fn folder(app: &AppHandle, config: &Config) -> Result<PathBuf, String> {
    match &config.folder {
        Some(folder) => Ok(folder.clone()),
        None => Ok(icloud_root(app)?.join("Vestora")),
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Archive {
    path: String,
    /// « 2026-11-03T09:08:07 », heure du Mac.
    at: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupState {
    auto: bool,
    icloud: bool,
    folder: String,
    last_at: Option<String>,
    archives: Vec<Archive>,
    data_folder: String,
}

#[tauri::command(async)]
pub fn backup_state(app: AppHandle) -> Result<BackupState, String> {
    let config = config(&app);
    let folder = folder(&app, &config)?;
    let files = fs::read_dir(&folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().into_string().ok());
    let archives = backup_files::sorted(files)
        .into_iter()
        .map(|a| Archive {
            path: folder.join(&a.name).to_string_lossy().into_owned(),
            at: a.at.format("%Y-%m-%dT%H:%M:%S").to_string(),
        })
        .collect();
    let data = data_file(&app, store::DATA)?;
    Ok(BackupState {
        auto: !config.off,
        icloud: config.folder.is_none(),
        folder: folder.to_string_lossy().into_owned(),
        last_at: config.last_at,
        archives,
        data_folder: data
            .parent()
            .unwrap_or(&data)
            .to_string_lossy()
            .into_owned(),
    })
}

#[tauri::command(async)]
pub fn set_backup(app: AppHandle, auto: bool) -> Result<(), String> {
    let _writing = writes::begin();
    let mut config = config(&app);
    config.off = !auto;
    keep(&app, &config)
}

/// Vide : revenir à iCloud Drive.
#[tauri::command(async)]
pub fn set_backup_folder(app: AppHandle, path: Option<String>) -> Result<(), String> {
    let _writing = writes::begin();
    let mut config = config(&app);
    config.folder = path.map(PathBuf::from);
    // Le nouveau dossier doit recevoir une sauvegarde, même sans changement.
    config.fingerprint = None;
    config.last_day = None;
    keep(&app, &config)
}

/// `force` : sauvegarder maintenant, même sans changement.
fn write(app: &AppHandle, state: &App, force: bool) -> Result<(), String> {
    let _writing = writes::begin();
    let mut config = config(app);
    let today = Local::now().date_naive();
    if !force && (config.off || config.last_day == Some(today)) {
        return Ok(());
    }
    // La session reste verrouillée le temps de lire un fichier cohérent avec l'empreinte.
    let (data, fingerprint) = {
        let guard = state.session.lock().expect("session");
        let session = guard.as_ref().ok_or(CLOSED)?;
        if session.password.is_none() {
            return Err("La démonstration ne se sauvegarde pas.".into());
        }
        let fingerprint = backup_files::fingerprint(&session.payload);
        let data = fs::read(data_file(app, store::DATA)?)
            .map_err(|_| "Aucune donnée à sauvegarder.".to_string())?;
        (data, fingerprint)
    };
    if !force && config.fingerprint.as_ref() == Some(&fingerprint) {
        return Ok(());
    }
    if config.folder.is_none() && !icloud_root(app)?.is_dir() {
        return Err("iCloud Drive n'est pas activé sur ce Mac : choisis un autre dossier.".into());
    }
    let folder = folder(app, &config)?;
    let now = Local::now().naive_local();
    let target = folder.join(backup_files::file_name(now));
    let temporary = folder.join(".vestora.tmp");
    fs::create_dir_all(&folder)
        .and_then(|()| fs::write(&temporary, data))
        .and_then(|()| fs::rename(&temporary, target))
        .map_err(|_| "La sauvegarde n'a pas pu être écrite dans le dossier.".to_string())?;
    config.last_day = Some(today);
    config.last_at = Some(now.format("%Y-%m-%dT%H:%M:%S").to_string());
    config.fingerprint = Some(fingerprint);
    keep(app, &config)?;
    rotate(&folder);
    Ok(())
}

/// Les sauvegardes au-delà des 30 plus récentes vont à la corbeille.
fn rotate(folder: &std::path::Path) {
    let files = fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().into_string().ok());
    for old in backup_files::sorted(files)
        .into_iter()
        .filter(|a| a.downloaded)
        .skip(backup_files::KEPT)
    {
        #[cfg(target_os = "macos")]
        crate::mac::trash(&folder.join(old.name));
        #[cfg(not(target_os = "macos"))]
        let _ = fs::remove_file(folder.join(old.name));
    }
}

#[tauri::command(async)]
pub fn backup_now(app: AppHandle, state: State<'_, App>) -> Result<(), String> {
    write(&app, &state, true)
}

/// Au plus une fois par jour, et seulement si les données ont changé.
pub fn if_due(app: &AppHandle) {
    // Un échec sera retenté au prochain passage.
    let _ = write(app, &app.state::<App>(), false);
}
