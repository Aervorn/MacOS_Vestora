//! Menu de macOS. « À propos », « Rechercher les mises à jour » et « Réglages » sont transmis à la page,
//! qui fait l'action.

use tauri::menu::{Menu, MenuBuilder, MenuEvent, MenuItem, SubmenuBuilder};
use tauri::{AppHandle, Emitter};

const ABOUT: &str = "about";
const UPDATE: &str = "update";
const SETTINGS: &str = "settings";

pub fn install(app: &AppHandle) -> tauri::Result<()> {
    let about = MenuItem::with_id(app, ABOUT, "À propos de Vestora", true, None::<&str>)?;
    let update = MenuItem::with_id(
        app,
        UPDATE,
        "Rechercher les mises à jour…",
        true,
        None::<&str>,
    )?;
    let settings = MenuItem::with_id(app, SETTINGS, "Réglages…", true, Some("CmdOrCtrl+,"))?;
    let app_menu = SubmenuBuilder::new(app, "Vestora")
        .item(&about)
        .item(&update)
        .separator()
        .item(&settings)
        .separator()
        .services_with_text("Services")
        .separator()
        .hide_with_text("Masquer Vestora")
        .hide_others_with_text("Masquer les autres")
        .show_all_with_text("Tout afficher")
        .separator()
        .quit_with_text("Quitter Vestora")
        .build()?;
    let edit = SubmenuBuilder::new(app, "Édition")
        .undo_with_text("Annuler")
        .redo_with_text("Rétablir")
        .separator()
        .cut_with_text("Couper")
        .copy_with_text("Copier")
        .paste_with_text("Coller")
        .select_all_with_text("Tout sélectionner")
        .build()?;
    let view = SubmenuBuilder::new(app, "Présentation")
        .fullscreen_with_text("Activer le mode plein écran")
        .build()?;
    let window = SubmenuBuilder::new(app, "Fenêtre")
        .minimize_with_text("Réduire")
        .maximize_with_text("Zoom")
        .separator()
        .close_window_with_text("Fermer la fenêtre")
        .build()?;
    let menu: Menu<_> = MenuBuilder::new(app)
        .items(&[&app_menu, &edit, &view, &window])
        .build()?;
    app.set_menu(menu)?;
    Ok(())
}

pub fn on_event(app: &AppHandle, event: MenuEvent) {
    let name = match event.id().as_ref() {
        ABOUT => "menu-about",
        UPDATE => "menu-update",
        SETTINGS => "menu-settings",
        _ => return,
    };
    // La fenêtre a pu être fermée : l'app reste alors dans la barre des menus.
    crate::menubar::show_window(app);
    let _ = app.emit(name, ());
}
