//! Fichier de sauvegarde chiffré `.vestora`, au format de l'app Swift.
//!
//! Structure : en-tête en clair (`VESTORA`, version, algorithme de dérivation, nombre d'itérations, sel),
//! puis le contenu JSON compressé (LZFSE) et chiffré en AES-256-GCM (nonce, texte chiffré, sceau).
//! La clé est dérivée du mot de passe par PBKDF2-HMAC-SHA256. L'en-tête est authentifié avec le contenu.

pub mod json;
pub mod payload;
pub mod portfolio;
pub mod rules_json;

use aes_gcm::aead::{Aead, AeadCore, KeyInit, OsRng, Payload as Aad};
use aes_gcm::{Aes256Gcm, Nonce};
use payload::{BackupPayload, CURRENT_VERSION};
use unicode_normalization::UnicodeNormalization;

/// Recommandation OWASP pour PBKDF2-HMAC-SHA256.
pub const DEFAULT_ITERATIONS: u32 = 600_000;

const MAGIC: &[u8] = b"VESTORA";
const CONTAINER_VERSION: u8 = 1;
const KDF_PBKDF2_SHA256: u8 = 1;
const SALT_LENGTH: usize = 16;
const HEADER_LENGTH: usize = 7 + 1 + 1 + 4 + SALT_LENGTH;
const NONCE_LENGTH: usize = 12;

#[derive(Debug, PartialEq, Eq, thiserror::Error)]
pub enum BackupError {
    #[error("Ce fichier n'est pas une sauvegarde Vestora.")]
    NotAnArchive,
    #[error("Cette sauvegarde vient d'une version plus récente de Vestora.")]
    NewerFormat,
    #[error("Mot de passe incorrect, ou fichier endommagé.")]
    WrongPasswordOrDamaged,
    #[error("Le contenu de la sauvegarde est illisible.")]
    UnreadableContent,
    #[error("Le mot de passe est vide.")]
    EmptyPassword,
}

/// Le fichier commence-t-il par l'en-tête d'une sauvegarde Vestora ?
pub fn is_archive(data: &[u8]) -> bool {
    data.len() > HEADER_LENGTH && data.starts_with(MAGIC)
}

/// Clé de 256 bits. Le mot de passe est normalisé (NFC), comme dans l'app Swift.
fn derive_key(password: &str, salt: &[u8], iterations: u32) -> [u8; 32] {
    let normalized: String = password.nfc().collect();
    pbkdf2::pbkdf2_hmac_array::<sha2::Sha256, 32>(normalized.as_bytes(), salt, iterations)
}

pub fn seal(
    payload: &BackupPayload,
    password: &str,
    iterations: u32,
) -> Result<Vec<u8>, BackupError> {
    if password.is_empty() {
        return Err(BackupError::EmptyPassword);
    }
    let json = serde_json::to_vec(payload).map_err(|_| BackupError::UnreadableContent)?;
    let mut compressed = Vec::new();
    lzfse_rust::encode_bytes(&json, &mut compressed).map_err(|_| BackupError::UnreadableContent)?;

    // Le sel tient dans les 16 premiers octets d'une clé aléatoire.
    let salt = &Aes256Gcm::generate_key(OsRng)[..SALT_LENGTH];
    let mut header = MAGIC.to_vec();
    header.push(CONTAINER_VERSION);
    header.push(KDF_PBKDF2_SHA256);
    header.extend_from_slice(&iterations.to_be_bytes());
    header.extend_from_slice(salt);

    let cipher = Aes256Gcm::new(&derive_key(password, salt, iterations).into());
    let nonce = Aes256Gcm::generate_nonce(&mut OsRng);
    let sealed = cipher
        .encrypt(
            &nonce,
            Aad {
                msg: &compressed,
                aad: &header,
            },
        )
        .map_err(|_| BackupError::UnreadableContent)?;

    let mut archive = header;
    archive.extend_from_slice(&nonce);
    archive.extend_from_slice(&sealed);
    Ok(archive)
}

pub fn open(data: &[u8], password: &str) -> Result<BackupPayload, BackupError> {
    if password.is_empty() {
        return Err(BackupError::EmptyPassword);
    }
    if !is_archive(data) {
        return Err(BackupError::NotAnArchive);
    }
    let (header, body) = data.split_at(HEADER_LENGTH);
    if header[7] != CONTAINER_VERSION || header[8] != KDF_PBKDF2_SHA256 {
        return Err(BackupError::NewerFormat);
    }
    let iterations = u32::from_be_bytes([header[9], header[10], header[11], header[12]]);
    // Un fichier forgé ne doit pas bloquer l'app.
    if !(1_000..=10_000_000).contains(&iterations) {
        return Err(BackupError::NotAnArchive);
    }
    if body.len() < NONCE_LENGTH {
        return Err(BackupError::WrongPasswordOrDamaged);
    }
    let (nonce, sealed) = body.split_at(NONCE_LENGTH);
    let cipher = Aes256Gcm::new(&derive_key(password, &header[13..], iterations).into());
    let compressed = cipher
        .decrypt(
            Nonce::from_slice(nonce),
            Aad {
                msg: sealed,
                aad: header,
            },
        )
        .map_err(|_| BackupError::WrongPasswordOrDamaged)?;

    let mut json = Vec::new();
    lzfse_rust::decode_bytes(&compressed, &mut json).map_err(|_| BackupError::UnreadableContent)?;
    let payload: BackupPayload =
        serde_json::from_slice(&json).map_err(|_| BackupError::UnreadableContent)?;
    if payload.format_version > CURRENT_VERSION {
        return Err(BackupError::NewerFormat);
    }
    Ok(payload)
}
