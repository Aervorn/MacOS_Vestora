//! Commandes de l'application. Le fichier de données est une sauvegarde chiffrée, réécrite à chaque
//! modification ; son mot de passe est saisi au lancement, ou relu du trousseau après Touch ID.

mod imports;
#[cfg(target_os = "macos")]
mod mac;
mod market;
#[cfg(target_os = "macos")]
mod pdf;
mod store;
mod taxes;

use chrono::{Local, NaiveDate};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Mutex;
#[cfg(target_os = "macos")]
use tauri::Emitter;
use tauri::{AppHandle, Manager, State};
use uuid::Uuid;
use vestora_core::atelier::{self, Settings, Workshop};
use vestora_core::backup::{self, payload::BackupPayload};
use vestora_core::dashboard::{self, Dashboard, Market};
use vestora_core::edition::{self, Change};
use vestora_core::registers::{self, Candidate, Registers};
use vestora_core::verification::{Prices, Rates};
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
    /// Cours et taux de référence lus pour la vérification.
    references: Option<(Prices, Rates)>,
    /// Vide en démonstration : rien n'est alors écrit.
    password: Option<String>,
}

const CLOSED: &str = "Vestora est verrouillée.";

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
    /// Le Mac sait demander Touch ID.
    can_touch_id: bool,
    /// Un mot de passe est rangé pour Touch ID.
    touch_id: bool,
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
        demo: session.password.is_none(),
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
        references: None,
        password: Some(password.to_string()),
    };
    let result = view(&session, Vec::new())?;
    *state.0.lock().expect("session") = Some(session);
    Ok(result)
}

#[tauri::command(async)]
fn status(app: AppHandle) -> Result<Status, String> {
    Ok(Status {
        has_archive: data_file(&app, store::DATA)?.exists(),
        has_key: market::api_key().is_some(),
        can_touch_id: cfg!(target_os = "macos"),
        touch_id: cfg!(target_os = "macos") && store::password().is_some(),
    })
}

/// Range ou oublie le mot de passe selon le choix de Touch ID. Appelé après une ouverture réussie.
fn remember(password: &str, touch_id: bool) -> Vec<String> {
    let result = if touch_id {
        store::save_password(password)
    } else {
        store::forget_password()
    };
    result.err().into_iter().collect()
}

/// La copie n'est faite qu'une fois la sauvegarde ouverte avec succès. Les données déjà présentes
/// sont gardées dans le dossier des sauvegardes.
#[tauri::command(async)]
fn import_archive(
    app: AppHandle,
    state: State<'_, App>,
    path: String,
    password: String,
    touch_id: bool,
) -> Result<View, String> {
    let data = std::fs::read(path).map_err(|_| "Fichier illisible.".to_string())?;
    let mut result = load(&app, &state, &data, &password)?;
    store::replace(&data_file(&app, store::DATA)?, &data)?;
    result.errors = remember(&password, touch_id);
    Ok(result)
}

#[tauri::command(async)]
fn unlock(
    app: AppHandle,
    state: State<'_, App>,
    password: String,
    touch_id: bool,
) -> Result<View, String> {
    let data = read_data(&app)?;
    let mut result = load(&app, &state, &data, &password)?;
    result.errors = remember(&password, touch_id);
    Ok(result)
}

#[tauri::command(async)]
fn unlock_touch_id(app: AppHandle, state: State<'_, App>) -> Result<View, String> {
    let password = store::password().ok_or("Touch ID n'est pas activé.")?;
    authenticate()?;
    let data = read_data(&app)?;
    load(&app, &state, &data, &password)
}

#[cfg(target_os = "macos")]
fn authenticate() -> Result<(), String> {
    mac::authenticate("déverrouiller Vestora")
}

#[cfg(not(target_os = "macos"))]
fn authenticate() -> Result<(), String> {
    Err("Touch ID n'existe que sur Mac.".into())
}

fn read_data(app: &AppHandle) -> Result<Vec<u8>, String> {
    std::fs::read(data_file(app, store::DATA)?).map_err(|_| "Aucune sauvegarde importée.".into())
}

#[derive(Serialize)]
struct Edited {
    view: View,
    registers: Registers,
}

fn registers_of(session: &Session) -> Registers {
    let share_eur = match (&session.market.quote, session.market.eur_per_usd) {
        (Some(quote), Some(rate)) => Some(quote.price * rate),
        _ => None,
    };
    registers::build(
        &session.payload,
        &Local,
        Local::now().date_naive(),
        share_eur,
    )
}

#[tauri::command(async)]
fn registers(state: State<'_, App>) -> Result<Registers, String> {
    let guard = state.0.lock().expect("session");
    Ok(registers_of(guard.as_ref().ok_or(CLOSED)?))
}

/// Applique une modification au contenu, qui n'est gardée que si elle a pu être enregistrée.
fn mutate<T>(
    app: &AppHandle,
    state: &App,
    change: impl FnOnce(&mut BackupPayload) -> Result<T, String>,
) -> Result<(T, Edited), String> {
    let mut guard = state.0.lock().expect("session");
    let session = guard.as_mut().ok_or(CLOSED)?;
    let mut payload = session.payload.clone();
    let result = change(&mut payload)?;
    if let Some(password) = &session.password {
        store::save(&data_file(app, store::DATA)?, &mut payload, password)?;
    }
    session.payload = payload;
    let edited = Edited {
        view: view(session, Vec::new())?,
        registers: registers_of(session),
    };
    Ok((result, edited))
}

#[tauri::command(async)]
fn edit(app: AppHandle, state: State<'_, App>, change: Change) -> Result<Edited, String> {
    mutate(&app, &state, |payload| {
        edition::apply(payload, change, &Local)
    })
    .map(|(_, edited)| edited)
}

#[tauri::command(async)]
fn candidates(
    state: State<'_, App>,
    date: NaiveDate,
    editing: Option<Uuid>,
) -> Result<Vec<Candidate>, String> {
    let guard = state.0.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    Ok(registers::candidates(
        &session.payload,
        &Local,
        date,
        editing,
    ))
}

#[tauri::command(async)]
fn allocate(
    state: State<'_, App>,
    total: Decimal,
    date: NaiveDate,
    editing: Option<Uuid>,
) -> Result<HashMap<Uuid, String>, String> {
    let guard = state.0.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    Ok(registers::allocate(
        &session.payload,
        &Local,
        total,
        date,
        editing,
    ))
}

#[tauri::command(async)]
fn ecb_rate(state: State<'_, App>, date: NaiveDate) -> Result<Decimal, String> {
    // La démonstration ne touche pas au réseau.
    let demo = state
        .0
        .lock()
        .expect("session")
        .as_ref()
        .is_some_and(|s| s.password.is_none());
    if demo {
        return Err("Pas de réseau en démonstration.".into());
    }
    market::ecb_eur_per_usd_on(date)
}

/// Sauvegarde chiffrée avec le même mot de passe, restaurable dans l'app Swift.
#[tauri::command(async)]
fn export_archive(app: AppHandle, state: State<'_, App>, path: String) -> Result<(), String> {
    let guard = state.0.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    if session.password.is_none() {
        return Err("La démonstration ne s'exporte pas.".into());
    }
    let data = read_data(&app)?;
    std::fs::write(path, data).map_err(|_| "La sauvegarde n'a pas pu être écrite.".into())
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
        references: None,
        password: None,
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
        let session = guard.as_ref().ok_or(CLOSED)?;
        if session.password.is_none() {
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
    let session = guard.as_mut().ok_or(CLOSED)?;
    if session.password.is_some() {
        session.market = cache;
    }
    view(session, errors)
}

/// Vide tant que le cours ou le taux de change manque.
#[tauri::command(async)]
fn workshop(state: State<'_, App>, settings: Settings) -> Result<Option<Workshop>, String> {
    let guard = state.0.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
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

/// Verrouille à la mise en veille : la session (et la démonstration) est oubliée.
#[cfg(target_os = "macos")]
fn lock(app: &AppHandle) {
    let state = app.state::<App>();
    let mut guard = state.0.lock().expect("session");
    if guard.as_ref().is_some_and(|s| s.password.is_some()) {
        *guard = None;
        let _ = app.emit("locked", ());
    }
}

pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .manage(App::default())
        .setup(|app| {
            #[cfg(target_os = "macos")]
            {
                let handle = app.handle().clone();
                mac::on_sleep_or_screen_lock(move || lock(&handle));
            }
            #[cfg(not(target_os = "macos"))]
            let _ = app;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            taxes::income_screen,
            taxes::tax_screen,
            taxes::read_declaration,
            taxes::read_notice,
            taxes::official_bareme,
            imports::preview_calendar,
            imports::import_calendar,
            imports::preview_prices,
            imports::import_prices,
            imports::load_references,
            imports::verification,
            imports::replace_references,
            status,
            import_archive,
            unlock,
            unlock_touch_id,
            registers,
            edit,
            candidates,
            allocate,
            ecb_rate,
            export_archive,
            open_demo,
            refresh,
            workshop,
            save_api_key,
            close_session
        ])
        .run(tauri::generate_context!())
        .expect("lancement de Vestora impossible");
}
