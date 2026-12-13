//! Sauvegardes d'un dossier (iCloud Drive) : noms des fichiers, rotation et empreinte du contenu.
//! Mêmes noms que l'app Swift.

use crate::backup::json::AppleDate;
use crate::backup::payload::BackupPayload;
use chrono::NaiveDateTime;
use sha2::{Digest, Sha256};

pub const KEPT: usize = 30;
const PREFIX: &str = "Vestora ";
const FORMAT: &str = "%Y-%m-%d %H-%M-%S";

pub fn file_name(at: NaiveDateTime) -> String {
    format!("{PREFIX}{}.vestora", at.format(FORMAT))
}

#[derive(Clone, Debug, PartialEq)]
pub struct Archive {
    /// Nom réel du fichier, même s'il est resté dans iCloud.
    pub name: String,
    pub at: NaiveDateTime,
    pub downloaded: bool,
}

/// Vide si ce n'est pas un fichier de sauvegarde Vestora.
pub fn read_name(file: &str) -> Option<Archive> {
    let cloud = file
        .strip_prefix('.')
        .and_then(|f| f.strip_suffix(".icloud"));
    let name = cloud.unwrap_or(file);
    if name.starts_with('.') || !name.ends_with(".vestora") {
        return None;
    }
    let stamp = name.strip_prefix(PREFIX)?.get(..19)?;
    Some(Archive {
        at: NaiveDateTime::parse_from_str(stamp, FORMAT).ok()?,
        name: name.to_string(),
        downloaded: cloud.is_none(),
    })
}

/// De la plus récente à la plus ancienne.
pub fn sorted(files: impl IntoIterator<Item = String>) -> Vec<Archive> {
    let mut archives: Vec<Archive> = files.into_iter().filter_map(|f| read_name(&f)).collect();
    archives.sort_by(|a, b| b.at.cmp(&a.at).then_with(|| b.name.cmp(&a.name)));
    archives
}

/// Empreinte des données, sans la date ni la version : inchangée tant que rien n'a été modifié.
pub fn fingerprint(payload: &BackupPayload) -> String {
    let mut neutral = payload.clone();
    neutral.created_at = AppleDate(0.0);
    neutral.app_version.clear();
    let data = serde_json::to_vec(&neutral).unwrap_or_default();
    Sha256::digest(data)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}
