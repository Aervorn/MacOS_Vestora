//! Icône de la barre des menus : le cours en clair, la valeur des actions dans son menu.

use crate::{App, Last};
use rust_decimal::Decimal;
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Manager};
use vestora_core::menubar;

const ID: &str = "vestora";

pub fn show_window(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn menu(app: &AppHandle, last: &Last, value: Option<Decimal>) -> tauri::Result<Menu<tauri::Wry>> {
    let menu = Menu::new(app)?;
    let line = |text: String| MenuItem::new(app, text, false, None::<&str>);
    if let (Some(symbol), Some(price)) = (&last.symbol, last.price) {
        let change = last.ratio.map(menubar::change).unwrap_or_default();
        menu.append(&line(format!(
            "{symbol}  {}  {change}",
            menubar::usd(price)
        ))?)?;
    }
    if last.locked {
        menu.append(&line(
            "Verrouillée : ouvre Vestora pour voir tes actions".into(),
        )?)?;
    } else if let (Some(value), Some(sellable)) = (value, last.sellable) {
        menu.append(&line(format!("Détenues : {}", menubar::eur(value)))?)?;
        menu.append(&line(format!("Cessibles : {}", menubar::eur(sellable)))?)?;
    }
    menu.append(&PredefinedMenuItem::separator(app)?)?;
    menu.append(&MenuItem::with_id(
        app,
        "open",
        "Ouvrir Vestora",
        true,
        None::<&str>,
    )?)?;
    menu.append(&MenuItem::with_id(
        app,
        "quit",
        "Quitter Vestora",
        true,
        None::<&str>,
    )?)?;
    Ok(menu)
}

/// Redessine le titre et le menu d'après les dernières valeurs connues.
pub fn update(app: &AppHandle) {
    let last = app.state::<App>().last.lock().expect("barre").clone();
    let handle = app.clone();
    let _ = app.run_on_main_thread(move || {
        if let Err(e) = draw(&handle, &last) {
            eprintln!("barre des menus : {e}");
        }
    });
}

fn draw(app: &AppHandle, last: &Last) -> tauri::Result<()> {
    if !last.visible {
        app.remove_tray_by_id(ID);
        return Ok(());
    }
    let value = last.owned.filter(|_| !last.locked && !last.masked);
    let title = menubar::title(
        &last.content,
        last.symbol.as_deref(),
        last.price,
        last.ratio,
        value,
    );
    let tray = match app.tray_by_id(ID) {
        Some(tray) => tray,
        None => {
            let builder = TrayIconBuilder::with_id(ID).on_menu_event(|app, event| {
                match event.id().as_ref() {
                    "open" => show_window(app),
                    "quit" => app.exit(0),
                    _ => {}
                }
            });
            #[cfg(not(target_os = "macos"))]
            let builder = match app.default_window_icon() {
                Some(icon) => builder.icon(icon.clone()),
                None => builder,
            };
            builder.build(app)?
        }
    };
    tray.set_title(Some(title))?;
    let shown = value.filter(|_| !last.masked);
    tray.set_menu(Some(menu(app, last, shown)?))?;
    Ok(())
}
