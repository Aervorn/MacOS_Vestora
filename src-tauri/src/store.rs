//! Fichier de données chiffré, ses copies de secours, et le mot de passe rangé pour Touch ID.

use chrono::{Local, Utc};
use std::fs;
use std::path::Path;
use vestora_core::backup::{self, json::AppleDate, payload::BackupPayload};

pub const DATA: &str = "donnees.vestora";

/// Copies quotidiennes gardées.
const KEPT: usize = 10;
/// Secondes entre 1970 et 2001, l'origine des dates d'Apple.
const APPLE_EPOCH: i64 = 978_307_200;

const SERVICE: &str = "io.github.aervorn.vestora";
/// Distinct du « backup-password » de l'app Swift, qui ne doit pas être touché.
const ACCOUNT: &str = "app-password";

const FAILED: &str = "L'enregistrement a échoué : rien n'a été modifié.";

pub fn save(path: &Path, payload: &mut BackupPayload, password: &str) -> Result<(), String> {
    payload.created_at = AppleDate((Utc::now().timestamp() - APPLE_EPOCH) as f64);
    let data =
        backup::seal(payload, password, backup::DEFAULT_ITERATIONS).map_err(|e| e.to_string())?;
    keep_copy(path, &Local::now().format("%Y-%m-%d").to_string());
    write(path, &data)
}

/// Remplace les données par une sauvegarde importée, après avoir mis les précédentes de côté.
pub fn replace(path: &Path, data: &[u8]) -> Result<(), String> {
    keep_copy(
        path,
        &Local::now()
            .format("%Y-%m-%d-%H%M%S-avant-import")
            .to_string(),
    );
    write(path, data)
}

/// Écriture complète dans un fichier voisin, puis renommage : jamais de fichier à moitié écrit.
fn write(path: &Path, data: &[u8]) -> Result<(), String> {
    let temporary = path.with_extension("tmp");
    fs::write(&temporary, data)
        .and_then(|()| fs::rename(&temporary, path))
        .map_err(|_| FAILED.to_string())
}

/// Copie l'état actuel sous « sauvegardes/ », une seule fois par nom. Sans effet en cas d'échec :
/// l'écriture principale reste protégée par le renommage.
fn keep_copy(path: &Path, name: &str) {
    let Some(folder) = path.parent().map(|p| p.join("sauvegardes")) else {
        return;
    };
    let copy = folder.join(format!("donnees-{name}.vestora"));
    if !path.exists() || copy.exists() || fs::create_dir_all(&folder).is_err() {
        return;
    }
    if fs::copy(path, copy).is_err() {
        return;
    }
    let Ok(entries) = fs::read_dir(&folder) else {
        return;
    };
    let mut daily: Vec<_> = entries
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            let name = p.file_name().and_then(|n| n.to_str()).unwrap_or_default();
            name.starts_with("donnees-") && !name.contains("avant-import")
        })
        .collect();
    daily.sort();
    let surplus = daily.len().saturating_sub(KEPT);
    for old in daily.into_iter().take(surplus) {
        let _ = fs::remove_file(old);
    }
}

fn entry() -> Result<keyring::Entry, String> {
    keyring::Entry::new(SERVICE, ACCOUNT).map_err(|_| "Trousseau inaccessible.".to_string())
}

pub fn password() -> Option<String> {
    entry().ok()?.get_password().ok()
}

pub fn save_password(password: &str) -> Result<(), String> {
    entry()?
        .set_password(password)
        .map_err(|_| "Le trousseau a refusé : Touch ID n'est pas activé.".to_string())
}

pub fn forget_password() -> Result<(), String> {
    match entry()?.delete_credential() {
        Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
        Err(_) => Err("Le mot de passe n'a pas pu être retiré du trousseau.".into()),
    }
}
