//! Commandes de l'application. Première version, en lecture seule : la sauvegarde importée est
//! copiée telle quelle (chiffrée) et son mot de passe redemandé à chaque lancement.

mod market;

use chrono::{Local, NaiveDate};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use std::sync::Mutex;
use tauri::{AppHandle, Manager, State};
use vestora_core::atelier::{self, Settings, Workshop};
use vestora_core::backup::{self, payload::BackupPayload};
use vestora_core::dashboard::{self, Dashboard, Market};
use vestora_core::{demo, market::PricePoint, market::Quote};

/// Dernières valeurs lues, gardées sur le Mac pour l'affichage au lancement.
#[derive(Default, Clone, Serialize, Deserialize)]
struct Cache {
    symbol: Option<String>,
    quote: Option<Quote>,
    eur_per_usd: Option<Decimal>,
    history: Vec<PricePoint>,
    history_day: Option<NaiveDate>,
}

struct Session {
    payload: BackupPayload,
    market: Cache,
    demo: bool,
}

#[derive(Default)]
struct App(Mutex<Option<Session>>);

impl Session {
    fn market(&self) -> Market {
        Market {
            quote: self.market.quote.clone(),
            eur_per_usd: self.market.eur_per_usd,
            history: self.market.history.clone(),
        }
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Status {
    has_archive: bool,
    has_key: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct View {
    dashboard: Dashboard,
    demo: bool,
    has_key: bool,
    errors: Vec<String>,
}

fn data_file(app: &AppHandle, name: &str) -> Result<PathBuf, String> {
    let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.join(name))
}

fn view(session: &Session, errors: Vec<String>) -> Result<View, String> {
    let today = Local::now().date_naive();
    let dashboard = dashboard::build(&session.payload, &session.market(), &Local, today)
        .map_err(|e| e.to_string())?;
    Ok(View {
        dashboard,
        demo: session.demo,
        has_key: market::api_key().is_some(),
        errors,
    })
}

/// Ouvre une sauvegarde et en fait la session en cours.
fn load(app: &AppHandle, state: &App, data: &[u8], password: &str) -> Result<View, String> {
    let payload = backup::open(data, password).map_err(|e| e.to_string())?;
    let cache: Cache = data_file(app, "marche.json")
        .ok()
        .and_then(|path| std::fs::read(path).ok())
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default();
    // Le cache d'une autre action n'a pas de sens : seul le taux de change est repris.
    let market = if cache.symbol == dashboard::symbol(&payload) {
        cache
    } else {
        Cache {
            eur_per_usd: cache.eur_per_usd,
            ..Cache::default()
        }
    };
    let session = Session {
        payload,
        market,
        demo: false,
    };
    let result = view(&session, Vec::new())?;
    *state.0.lock().expect("session") = Some(session);
    Ok(result)
}

#[tauri::command(async)]
fn status(app: AppHandle) -> Result<Status, String> {
    Ok(Status {
        has_archive: data_file(&app, "donnees.vestora")?.exists(),
        has_key: market::api_key().is_some(),
    })
}

/// La copie n'est faite qu'une fois la sauvegarde ouverte avec succès.
#[tauri::command(async)]
fn import_archive(
    app: AppHandle,
    state: State<'_, App>,
    path: String,
    password: String,
) -> Result<View, String> {
    let data = std::fs::read(path).map_err(|_| "Fichier illisible.".to_string())?;
    let result = load(&app, &state, &data, &password)?;
    std::fs::write(data_file(&app, "donnees.vestora")?, data)
        .map_err(|_| "La sauvegarde n'a pas pu être copiée.".to_string())?;
    Ok(result)
}

#[tauri::command(async)]
fn unlock(app: AppHandle, state: State<'_, App>, password: String) -> Result<View, String> {
    let data = std::fs::read(data_file(&app, "donnees.vestora")?)
        .map_err(|_| "Aucune sauvegarde importée.".to_string())?;
    load(&app, &state, &data, &password)
}

/// Portefeuille fictif, avec des cours d'exemple : ni réseau, ni trousseau, ni écriture.
#[tauri::command(async)]
fn open_demo(state: State<'_, App>) -> Result<View, String> {
    let today = Local::now().date_naive();
    let session = Session {
        payload: demo::payload(today),
        market: Cache {
            quote: Some(Quote {
                price: Decimal::new(34954, 2),
                previous_close: Some(Decimal::new(33192, 2)),
            }),
            eur_per_usd: Some(Decimal::new(8904, 4)),
            history: demo::history(today),
            ..Cache::default()
        },
        demo: true,
    };
    let result = view(&session, Vec::new())?;
    *state.0.lock().expect("session") = Some(session);
    Ok(result)
}

#[tauri::command(async)]
fn refresh(app: AppHandle, state: State<'_, App>) -> Result<View, String> {
    // Le verrou n'est pas gardé pendant les appels réseau.
    let (symbol, mut cache) = {
        let guard = state.0.lock().expect("session");
        let session = guard.as_ref().ok_or("Aucune sauvegarde ouverte.")?;
        if session.demo {
            return view(session, Vec::new());
        }
        (dashboard::symbol(&session.payload), session.market.clone())
    };
    let today = Local::now().date_naive();
    let mut errors = Vec::new();
    let key = market::api_key();
    let mut live_rate = None;

    match (&key, &symbol) {
        (Some(key), Some(symbol)) => {
            cache.symbol = Some(symbol.clone());
            match market::quote(symbol, key) {
                Ok(quote) => cache.quote = Some(quote),
                Err(e) => errors.push(e),
            }
            if cache.history_day != Some(today) {
                match market::history(symbol, key, today) {
                    Ok(history) => {
                        cache.history = history;
                        cache.history_day = Some(today);
                    }
                    Err(e) => errors.push(e),
                }
            }
        }
        (None, _) => errors.push("Ajoute ta clé Twelve Data pour suivre le cours.".into()),
        (_, None) => errors.push("Cette sauvegarde n'indique pas l'action suivie.".into()),
    }
    if let Some(key) = &key {
        match market::quote("EUR/USD", key) {
            Ok(quote) => live_rate = Some(Decimal::ONE / quote.price),
            Err(e) => errors.push(e),
        }
    }
    // Sans taux en direct, le dernier taux BCE publié.
    match live_rate.map_or_else(market::ecb_eur_per_usd, Ok) {
        Ok(rate) => cache.eur_per_usd = Some(rate),
        Err(e) => errors.push(e),
    }

    if let (Ok(path), Ok(bytes)) = (data_file(&app, "marche.json"), serde_json::to_vec(&cache)) {
        // Le cache n'est qu'un confort : un échec d'écriture est sans conséquence.
        let _ = std::fs::write(path, bytes);
    }
    let mut guard = state.0.lock().expect("session");
    let session = guard.as_mut().ok_or("Aucune sauvegarde ouverte.")?;
    if !session.demo {
        session.market = cache;
    }
    view(session, errors)
}

/// Vide tant que le cours ou le taux de change manque.
#[tauri::command(async)]
fn workshop(state: State<'_, App>, settings: Settings) -> Result<Option<Workshop>, String> {
    let guard = state.0.lock().expect("session");
    let session = guard.as_ref().ok_or("Aucune sauvegarde ouverte.")?;
    atelier::build(
        &session.payload,
        &session.market(),
        &Local,
        Local::now().date_naive(),
        &settings,
    )
    .map_err(|e| e.to_string())
}

#[tauri::command(async)]
fn save_api_key(key: String) -> Result<(), String> {
    market::save_api_key(&key)
}

#[tauri::command]
fn close_session(state: State<'_, App>) {
    *state.0.lock().expect("session") = None;
}

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(App::default())
        .invoke_handler(tauri::generate_handler![
            status,
            import_archive,
            unlock,
            open_demo,
            refresh,
            workshop,
            save_api_key,
            close_session
        ])
        .run(tauri::generate_context!())
        .expect("lancement de Vestora impossible");
}
