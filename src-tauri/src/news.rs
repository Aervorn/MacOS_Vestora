//! Lecture des flux d'actualités de l'action suivie.

use crate::{App, CLOSED};
use chrono::Utc;
use serde::Serialize;
use std::io::Read;
use std::time::Duration;
use tauri::State;
use vestora_core::news::{self, Item, Source};
use vestora_core::settings;

/// Délai entre deux lectures automatiques.
const FRESH_SECONDS: i64 = 30 * 60;

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct News {
    symbol: String,
    /// Secondes depuis 1970.
    updated_at: Option<i64>,
    items: Vec<Item>,
    errors: Vec<String>,
}

fn read(source: &Source) -> Result<Vec<Item>, String> {
    let fail = || {
        let language = if source.language == news::Language::French {
            "FR"
        } else {
            "EN"
        };
        format!("{} ({language}) : lecture impossible.", source.name)
    };
    let response = ureq::get(&source.url)
        .set("User-Agent", "Mozilla/5.0 (Macintosh) Vestora")
        .timeout(Duration::from_secs(20))
        .call()
        .map_err(|_| fail())?;
    let mut body = Vec::new();
    response
        .into_reader()
        .take(5_000_000)
        .read_to_end(&mut body)
        .map_err(|_| fail())?;
    Ok(news::parse(&body, source.language, source.name))
}

#[tauri::command(async)]
pub fn news(state: State<'_, App>, force: bool) -> Result<News, String> {
    // Le verrou n'est pas gardé pendant les appels réseau.
    let (symbol, name) = {
        let guard = state.session.lock().expect("session");
        let session = guard.as_ref().ok_or(CLOSED)?;
        let preferences = settings::read(&session.payload, &chrono::Local);
        if session.password.is_none() {
            return Ok(News {
                symbol: preferences.symbol,
                updated_at: None,
                items: Vec::new(),
                errors: vec!["La démonstration ne lit pas d'actualités.".into()],
            });
        }
        if let Some(cached) = &session.news {
            let fresh = cached
                .updated_at
                .is_some_and(|at| Utc::now().timestamp() - at < FRESH_SECONDS);
            if !force && fresh && cached.symbol == preferences.symbol {
                return Ok(cached.clone());
            }
        }
        (preferences.symbol, preferences.name)
    };
    if symbol.is_empty() {
        return Ok(News {
            symbol,
            updated_at: None,
            items: Vec::new(),
            errors: vec![
                "Choisis l'action suivie dans les Réglages pour voir ses actualités.".into(),
            ],
        });
    }
    let name = if name.is_empty() { &symbol } else { &name };
    let results: Vec<_> = std::thread::scope(|scope| {
        let handles: Vec<_> = news::sources(&symbol, name)
            .into_iter()
            .map(|source| scope.spawn(move || read(&source)))
            .collect();
        handles.into_iter().filter_map(|h| h.join().ok()).collect()
    });
    let mut errors = Vec::new();
    let mut lists = Vec::new();
    for result in results {
        match result {
            Ok(items) => lists.push(items),
            Err(e) => errors.push(e),
        }
    }
    let result = News {
        symbol,
        updated_at: Some(Utc::now().timestamp()),
        items: news::merge(lists),
        errors,
    };
    let mut guard = state.session.lock().expect("session");
    guard.as_mut().ok_or(CLOSED)?.news = Some(result.clone());
    Ok(result)
}
