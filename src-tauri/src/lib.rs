//! Commandes de l'application. Le fichier de données est une sauvegarde chiffrée, réécrite à chaque
//! modification ; son mot de passe est saisi au lancement, ou relu du trousseau après Touch ID.

mod backups;
mod imports;
#[cfg(target_os = "macos")]
mod mac;
mod market;
mod fonts;
mod menu;
mod menubar;
mod news;
#[cfg(target_os = "macos")]
mod pdf;
mod relaunch;
mod store;
mod taxes;
mod window_frame;
mod writes;

use chrono::{Local, NaiveDate, Utc};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};
use uuid::Uuid;
use vestora_core::atelier::{self, Settings, Workshop};
use vestora_core::backup::{self, payload::BackupPayload};
use vestora_core::dashboard::{self, Dashboard, Market};
use vestora_core::edition::{self, Change};
use vestora_core::frise::{self, Frise};
use vestora_core::registers::{self, Candidate, Registers};
use vestora_core::settings::{self, Preferences};
use vestora_core::verification::{Prices, Rates};
use vestora_core::{demo, market::IntradayPoint, market::PricePoint, market::Quote};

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
    news: Option<news::News>,
    /// Cours intrajournaliers par symbole et intervalle, avec l'heure de lecture.
    intraday: HashMap<(String, u32), (i64, Vec<IntradayPoint>)>,
}

/// Ce que la barre des menus affiche, gardé même verrouillé (sauf tes montants).
#[derive(Clone)]
struct Last {
    symbol: Option<String>,
    price: Option<Decimal>,
    ratio: Option<Decimal>,
    owned: Option<Decimal>,
    sellable: Option<Decimal>,
    locked: bool,
    masked: bool,
    visible: bool,
    content: String,
    /// Dernière tentative de lecture des cours, et séance ouverte à ce moment.
    read_at: i64,
    market_open: Option<bool>,
    refresh_minutes: i64,
}

impl Default for Last {
    fn default() -> Self {
        Last {
            symbol: None,
            price: None,
            ratio: None,
            owned: None,
            sellable: None,
            locked: true,
            masked: true,
            visible: true,
            content: "price".into(),
            read_at: 0,
            market_open: None,
            refresh_minutes: 5,
        }
    }
}

const CLOSED: &str = "Vestora est verrouillée.";

#[derive(Default)]
struct App {
    session: Mutex<Option<Session>>,
    last: Mutex<Last>,
}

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

#[derive(Clone, Serialize)]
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

fn read_cache(app: &AppHandle) -> Cache {
    data_file(app, "marche.json")
        .ok()
        .and_then(|path| std::fs::read(path).ok())
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

/// Reporte la session ouverte dans la barre des menus.
fn remember_last(app: &AppHandle, session: &Session) {
    let preferences = settings::read(&session.payload, &Local);
    let state = app.state::<App>();
    {
        let mut last = state.last.lock().expect("barre");
        let dashboard = dashboard::build(
            &session.payload,
            &session.market(),
            &Local,
            Local::now().date_naive(),
        )
        .ok();
        let quote = session.market.quote.as_ref();
        last.symbol = dashboard::symbol(&session.payload);
        last.price = quote.map(|q| q.price);
        last.ratio = quote.and_then(Quote::change_ratio);
        last.market_open = quote.and_then(|q| q.market_open);
        last.owned = dashboard.as_ref().and_then(|d| d.owned_value());
        last.sellable = dashboard.as_ref().and_then(|d| d.sellable_value());
        last.locked = false;
        last.visible = preferences.menubar_visible;
        last.content = preferences.menubar_content;
        last.refresh_minutes = preferences.refresh_minutes;
    }
    menubar::update(app);
}

/// Oublie les montants, garde le cours.
fn forget_last(app: &AppHandle) {
    let state = app.state::<App>();
    {
        let mut last = state.last.lock().expect("barre");
        last.locked = true;
        last.masked = true;
        last.owned = None;
        last.sellable = None;
    }
    menubar::update(app);
}

/// Ouvre une sauvegarde et en fait la session en cours.
fn load(app: &AppHandle, state: &App, data: &[u8], password: &str) -> Result<View, String> {
    let payload = backup::open(data, password).map_err(|e| e.to_string())?;
    let cache = read_cache(app);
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
        news: None,
        intraday: HashMap::new(),
    };
    let result = view(&session, Vec::new())?;
    remember_last(app, &session);
    *state.session.lock().expect("session") = Some(session);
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
    // Le mot de passe est vérifié d'abord, puis le fichier écrit : la session en cours n'est remplacée
    // que si les deux ont réussi.
    backup::open(&data, &password).map_err(|e| e.to_string())?;
    let _writing = writes::begin();
    store::replace(&data_file(&app, store::DATA)?, &data)?;
    let mut result = load(&app, &state, &data, &password)?;
    result.errors = remember(&password, touch_id);
    Ok(result)
}

/// Premier lancement sans sauvegarde : un portefeuille vide, chiffré avec le mot de passe choisi.
#[tauri::command(async)]
fn create_portfolio(
    app: AppHandle,
    state: State<'_, App>,
    password: String,
    touch_id: bool,
) -> Result<View, String> {
    let path = data_file(&app, store::DATA)?;
    // Jamais par-dessus des données existantes.
    if path.exists() {
        return Err("Des données existent déjà sur ce Mac.".into());
    }
    if password.chars().count() < 8 {
        return Err("Le mot de passe doit faire au moins 8 caractères.".into());
    }
    let _writing = writes::begin();
    let mut payload = BackupPayload::empty(env!("CARGO_PKG_VERSION"));
    store::save(&path, &mut payload, &password)?;
    let mut result = load(&app, &state, &read_data(&app)?, &password)?;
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

/// Active Touch ID (le mot de passe est vérifié sur les données avant d'être rangé) ou le retire.
#[tauri::command(async)]
fn set_touch_id(app: AppHandle, password: Option<String>) -> Result<(), String> {
    match password {
        Some(password) => {
            backup::open(&read_data(&app)?, &password).map_err(|e| e.to_string())?;
            store::save_password(&password)
        }
        None => store::forget_password(),
    }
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
    let guard = state.session.lock().expect("session");
    Ok(registers_of(guard.as_ref().ok_or(CLOSED)?))
}

/// Applique une modification au contenu, qui n'est gardée que si elle a pu être enregistrée.
fn mutate<T>(
    app: &AppHandle,
    state: &App,
    change: impl FnOnce(&mut BackupPayload) -> Result<T, String>,
) -> Result<(T, Edited), String> {
    let _writing = writes::begin();
    let mut guard = state.session.lock().expect("session");
    let session = guard.as_mut().ok_or(CLOSED)?;
    let mut payload = session.payload.clone();
    let result = change(&mut payload)?;
    if let Some(password) = &session.password {
        store::save(&data_file(app, store::DATA)?, &mut payload, password)?;
    }
    // Une autre action : son cours et son historique ne sont plus ceux affichés.
    if dashboard::symbol(&session.payload) != dashboard::symbol(&payload) {
        session.market = Cache {
            eur_per_usd: session.market.eur_per_usd,
            ..Cache::default()
        };
        session.news = None;
        app.state::<App>().last.lock().expect("barre").read_at = 0;
    }
    session.payload = payload;
    remember_last(app, session);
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
    let guard = state.session.lock().expect("session");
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
    let guard = state.session.lock().expect("session");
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
        .session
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
    let _writing = writes::begin();
    let guard = state.session.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    if session.password.is_none() {
        return Err("La démonstration ne s'exporte pas.".into());
    }
    let data = read_data(&app)?;
    std::fs::write(path, data).map_err(|_| "La sauvegarde n'a pas pu être écrite.".into())
}

/// Portefeuille fictif, avec des cours d'exemple : ni réseau, ni trousseau, ni écriture.
#[tauri::command(async)]
fn open_demo(app: AppHandle, state: State<'_, App>) -> Result<View, String> {
    let today = Local::now().date_naive();
    let session = Session {
        payload: demo::payload(today),
        market: Cache {
            quote: Some(Quote {
                price: Decimal::new(34954, 2),
                previous_close: Some(Decimal::new(33192, 2)),
                market_open: None,
            }),
            eur_per_usd: Some(Decimal::new(8904, 4)),
            history: demo::history(today),
            ..Cache::default()
        },
        references: None,
        password: None,
        news: None,
        intraday: HashMap::new(),
    };
    let result = view(&session, Vec::new())?;
    remember_last(&app, &session);
    *state.session.lock().expect("session") = Some(session);
    Ok(result)
}

#[tauri::command(async)]
fn refresh(app: AppHandle, state: State<'_, App>) -> Result<View, String> {
    app.state::<App>().last.lock().expect("barre").read_at = Utc::now().timestamp();
    // Le verrou n'est pas gardé pendant les appels réseau.
    let (symbol, mut cache) = {
        let guard = state.session.lock().expect("session");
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
    let mut guard = state.session.lock().expect("session");
    let session = guard.as_mut().ok_or(CLOSED)?;
    // L'action suivie a pu changer pendant la lecture : ce cours n'est alors plus le sien.
    if session.password.is_some() && dashboard::symbol(&session.payload) == symbol {
        session.market = cache;
    }
    remember_last(&app, session);
    view(session, errors)
}

/// Cours du graphique sur 1 jour (« 1d ») ou 1 semaine (« 1w »), relus à l'intervalle
/// d'actualisation pendant la séance, toutes les heures sinon.
#[tauri::command(async)]
fn intraday(
    app: AppHandle,
    state: State<'_, App>,
    range: String,
) -> Result<Vec<IntradayPoint>, String> {
    // Une séance de 6 h 30, ou cinq séances.
    let (step, count) = match range.as_str() {
        "1d" => (5, 78),
        "1w" => (30, 65),
        _ => return Err("Période inconnue.".into()),
    };
    let minutes = {
        let last = app.state::<App>();
        let last = last.last.lock().expect("barre");
        if last.market_open == Some(true) {
            last.refresh_minutes
        } else {
            60
        }
    };
    let now = Utc::now().timestamp();
    // Le verrou n'est pas gardé pendant l'appel réseau.
    let symbol = {
        let guard = state.session.lock().expect("session");
        let session = guard.as_ref().ok_or(CLOSED)?;
        if session.password.is_none() {
            return Ok(demo::intraday(Local::now().date_naive(), step, count));
        }
        let symbol = dashboard::symbol(&session.payload)
            .ok_or("Cette sauvegarde n'indique pas l'action suivie.")?;
        if let Some((at, points)) = session.intraday.get(&(symbol.clone(), step)) {
            if now - at < minutes * 60 {
                return Ok(points.clone());
            }
        }
        symbol
    };
    let key = market::api_key().ok_or("Ajoute ta clé Twelve Data pour suivre le cours.")?;
    let points = market::intraday(&symbol, &key, &format!("{step}min"), count)?;
    let mut guard = state.session.lock().expect("session");
    let session = guard.as_mut().ok_or(CLOSED)?;
    session
        .intraday
        .insert((symbol, step), (now, points.clone()));
    Ok(points)
}

/// Vide tant que le cours ou le taux de change manque.
#[tauri::command(async)]
fn workshop(state: State<'_, App>, settings: Settings) -> Result<Option<Workshop>, String> {
    let guard = state.session.lock().expect("session");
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

#[tauri::command(async)]
fn frise_screen(state: State<'_, App>) -> Result<Option<Frise>, String> {
    let guard = state.session.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    let share_eur = match (&session.market.quote, session.market.eur_per_usd) {
        (Some(quote), Some(rate)) => Some(quote.price * rate),
        _ => None,
    };
    Ok(frise::build(
        &session.payload,
        share_eur,
        &Local,
        Local::now().date_naive(),
    ))
}

#[tauri::command(async)]
fn preferences(state: State<'_, App>) -> Result<Preferences, String> {
    let guard = state.session.lock().expect("session");
    let session = guard.as_ref().ok_or(CLOSED)?;
    Ok(settings::read(&session.payload, &Local))
}

/// Familles de polices installées sur le Mac, pour le réglage de la police de l'interface
#[tauri::command]
async fn font_families(app: tauri::AppHandle) -> Result<Vec<String>, String> {
    let home = app.path().home_dir().map_err(|e| e.to_string())?;
    let dirs = fonts::font_dirs(&home);
    // Quelques centaines de fichiers : hors du fil principal
    tauri::async_runtime::spawn_blocking(move || fonts::families(&dirs)).await.map_err(|e| e.to_string())
}

/// Les montants masqués le sont aussi dans la barre des menus.
#[tauri::command]
fn set_masked(app: AppHandle, masked: bool) {
    app.state::<App>().last.lock().expect("barre").masked = masked;
    menubar::update(&app);
}

/// Ouvre une page web, ou un dossier existant dans le Finder.
#[tauri::command(async)]
fn open_external(target: String) -> Result<(), String> {
    let web = target.starts_with("https://") || target.starts_with("http://");
    if !web && !std::path::Path::new(&target).is_dir() {
        return Err("Adresse non ouverte.".into());
    }
    std::process::Command::new("open")
        .arg(&target)
        .spawn()
        .map(|_| ())
        .map_err(|_| "Impossible d'ouvrir.".into())
}

#[tauri::command]
fn close_session(app: AppHandle, state: State<'_, App>) {
    *state.session.lock().expect("session") = None;
    forget_last(&app);
}

/// Verrouille à la mise en veille : la session (et la démonstration) est oubliée.
#[cfg(target_os = "macos")]
fn lock(app: &AppHandle) {
    let state = app.state::<App>();
    {
        let mut guard = state.session.lock().expect("session");
        if !guard.as_ref().is_some_and(|s| s.password.is_some()) {
            return;
        }
        *guard = None;
    }
    forget_last(app);
    let _ = app.emit("locked", ());
}

/// Fenêtre fermée, macOS suspend les minuteries de la page : on lui demande régulièrement de regarder s'il est
/// l'heure de chercher une mise à jour. C'est elle qui décide (toutes les 24 h, et seulement si l'option est active).
const UPDATE_TICK: Duration = Duration::from_secs(5 * 60);

/// Actualise les cours même fenêtre fermée, fait la sauvegarde du jour et réveille la recherche de mises à jour.
fn background(app: AppHandle) {
    // Pas au lancement : la page fait elle-même sa première recherche, au bout de 4 s.
    let mut update_tick = Instant::now();
    loop {
        if update_tick.elapsed() >= UPDATE_TICK {
            update_tick = Instant::now();
            let _ = app.emit("update-due", ());
        }
        let state = app.state::<App>();
        let (due, locked, symbol) = {
            let last = state.last.lock().expect("barre");
            // Toutes les heures hors séance.
            let minutes = if last.market_open == Some(false) {
                60
            } else {
                last.refresh_minutes
            };
            let due = Utc::now().timestamp() - last.read_at >= minutes * 60;
            (due, last.locked, last.symbol.clone())
        };
        if due {
            if !locked {
                if let Ok(view) = refresh(app.clone(), app.state::<App>()) {
                    if !view.demo {
                        let _ = app.emit("market", view);
                    }
                }
            } else if let (Some(symbol), Some(key)) = (symbol, market::api_key()) {
                state.last.lock().expect("barre").read_at = Utc::now().timestamp();
                if let Ok(quote) = market::quote(&symbol, &key) {
                    let mut last = state.last.lock().expect("barre");
                    last.price = Some(quote.price);
                    last.ratio = quote.change_ratio();
                    last.market_open = quote.market_open;
                    drop(last);
                    menubar::update(&app);
                }
            }
        }
        if !locked {
            backups::if_due(&app);
        }
        std::thread::sleep(Duration::from_secs(30));
    }
}

pub fn run() {
    let app = tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(App::default())
        .on_menu_event(menu::on_event)
        .setup(|app| {
            let handle = app.handle().clone();
            // Avant tout déverrouillage, la barre des menus montre le dernier cours lu.
            let cache = read_cache(&handle);
            {
                let state = app.state::<App>();
                let mut last = state.last.lock().expect("barre");
                last.price = cache.quote.as_ref().map(|q| q.price);
                last.ratio = cache.quote.as_ref().and_then(Quote::change_ratio);
                last.symbol = cache.symbol;
            }
            menubar::update(&handle);
            if let Some(window) = app.get_webview_window("main") {
                window_frame::remember(&window);
            }
            if cfg!(target_os = "macos") {
                menu::install(&handle)?;
            }
            #[cfg(target_os = "macos")]
            {
                let handle = handle.clone();
                mac::on_sleep_or_screen_lock(move || lock(&handle));
            }
            std::thread::spawn(move || background(handle));
            Ok(())
        })
        .on_window_event(|window, event| {
            // Avec l'icône dans la barre des menus, fermer la fenêtre ne quitte pas l'app.
            if let WindowEvent::CloseRequested { api, .. } = event {
                let state = window.state::<App>();
                if state.last.lock().expect("barre").visible {
                    api.prevent_close();
                    let _ = window.hide();
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            intraday,
            font_families,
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
            create_portfolio,
            set_touch_id,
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
            close_session,
            frise_screen,
            preferences,
            set_masked,
            open_external,
            news::news,
            backups::backup_state,
            backups::set_backup,
            backups::set_backup_folder,
            backups::backup_now
        ])
        .build(tauri::generate_context!())
        .expect("démarrage de Vestora");
    app.run(|app, event| match event {
        #[cfg(target_os = "macos")]
        tauri::RunEvent::Reopen { .. } => menubar::show_window(app),
        tauri::RunEvent::ExitRequested { code, .. } => relaunch::exit_requested(code),
        tauri::RunEvent::Exit => {
            writes::finish();
            // En dernier : tout doit être enregistré
            relaunch::on_exit(app);
        }
        _ => {}
    });
}
