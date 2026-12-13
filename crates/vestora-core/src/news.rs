//! Actualités : flux RSS publics sur l'action suivie. Aucun accès au réseau ici.

use chrono::DateTime;
use quick_xml::events::Event;
use quick_xml::Reader;
use regex::Regex;
use serde::Serialize;
use std::collections::HashSet;
use unicode_normalization::char::is_combining_mark;
use unicode_normalization::UnicodeNormalization;

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub enum Language {
    #[serde(rename = "FR")]
    French,
    #[serde(rename = "EN")]
    English,
}

#[derive(Clone, Debug, Serialize)]
pub struct Item {
    pub title: String,
    pub link: String,
    pub source: String,
    /// Secondes depuis 1970.
    pub date: Option<i64>,
    pub summary: String,
    pub language: Language,
    /// Article en général réservé aux abonnés.
    pub paywalled: bool,
}

pub struct Source {
    pub name: &'static str,
    pub url: String,
    pub language: Language,
}

fn encode(text: &str) -> String {
    text.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => {
                char::from(b).to_string()
            }
            _ => format!("%{b:02X}"),
        })
        .collect()
}

fn google(query: &str, language: Language) -> Source {
    let (hl, gl, ceid) = match language {
        Language::French => ("fr", "FR", "FR:fr"),
        Language::English => ("en-US", "US", "US:en"),
    };
    Source {
        name: "Google Actualités",
        url: format!(
            "https://news.google.com/rss/search?q={}&hl={hl}&gl={gl}&ceid={}",
            encode(query),
            encode(ceid)
        ),
        language,
    }
}

/// Yahoo Finance (par symbole) et Google Actualités (par nom), en anglais et en français.
pub fn sources(symbol: &str, name: &str) -> Vec<Source> {
    vec![
        Source {
            name: "Yahoo Finance",
            url: format!(
                "https://feeds.finance.yahoo.com/rss/2.0/headline?s={}&region=US&lang=en-US",
                encode(symbol)
            ),
            language: Language::English,
        },
        google(&format!("{name} {symbol} stock"), Language::English),
        google(&format!("{name} action"), Language::French),
        google(&format!("{name} site:zonebourse.com"), Language::French),
    ]
}

const PAYWALLED: [&str; 16] = [
    "wall street journal",
    "wsj",
    "bloomberg",
    "financial times",
    "ft.com",
    "barron",
    "investor's business daily",
    "investors.com",
    "the information",
    "the economist",
    "les echos",
    "l'opinion",
    "le monde",
    "new york times",
    "nytimes",
    "reuters breakingviews",
];

fn is_paywalled(source: &str, link: &str) -> bool {
    let host = link
        .split("://")
        .nth(1)
        .and_then(|rest| rest.split(['/', '?', '#']).next())
        .unwrap_or_default();
    let haystack = format!("{source} {host}").to_lowercase();
    PAYWALLED.iter().any(|p| haystack.contains(p))
}

/// Retire les balises HTML et les entités courantes.
pub fn clean(text: &str) -> String {
    let tags = Regex::new("<[^>]+>").expect("expression valide");
    let mut result = tags.replace_all(text, " ").into_owned();
    for (entity, value) in [
        ("&nbsp;", " "),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&apos;", "'"),
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&amp;", "&"),
    ] {
        result = result.replace(entity, value);
    }
    result.split_whitespace().collect::<Vec<_>>().join(" ")
}

#[derive(Default)]
struct Raw {
    title: String,
    link: String,
    date: String,
    description: String,
    source: String,
}

fn entity(name: &str) -> String {
    let code = name
        .strip_prefix('#')
        .and_then(|n| match n.strip_prefix('x') {
            Some(hex) => u32::from_str_radix(hex, 16).ok(),
            None => n.parse().ok(),
        });
    match name {
        "amp" => "&".into(),
        "lt" => "<".into(),
        "gt" => ">".into(),
        "quot" => "\"".into(),
        "apos" => "'".into(),
        _ => code
            .and_then(char::from_u32)
            .map_or_else(|| format!("&{name};"), String::from),
    }
}

/// Lit un flux RSS 2.0. Un flux mal formé donne les articles lus avant l'erreur.
pub fn parse(xml: &[u8], language: Language, default_source: &str) -> Vec<Item> {
    let content = String::from_utf8_lossy(xml);
    let mut reader = Reader::from_str(&content);
    let mut items = Vec::new();
    let mut current: Option<Raw> = None;
    let mut text = String::new();
    loop {
        match reader.read_event() {
            Ok(Event::Start(e)) => {
                if e.name().as_ref() == "item" {
                    current = Some(Raw::default());
                }
                text.clear();
            }
            Ok(Event::Text(t)) => text.push_str(&t),
            Ok(Event::CData(t)) => text.push_str(&t),
            Ok(Event::GeneralRef(r)) => text.push_str(&entity(&r)),
            Ok(Event::End(e)) => {
                let Some(raw) = current.as_mut() else {
                    continue;
                };
                let value = text.trim().to_string();
                match e.name().as_ref() {
                    "title" => raw.title = value,
                    "link" => raw.link = value,
                    "pubDate" => raw.date = value,
                    "description" => raw.description = value,
                    "source" => raw.source = value,
                    "item" => {
                        items.extend(
                            current
                                .take()
                                .and_then(|r| item(r, language, default_source)),
                        );
                    }
                    _ => {}
                }
                text.clear();
            }
            Ok(Event::Eof) | Err(_) => return items,
            Ok(_) => {}
        }
    }
}

fn item(raw: Raw, language: Language, default_source: &str) -> Option<Item> {
    // Seuls les liens web sont ouverts.
    if raw.title.is_empty()
        || !(raw.link.starts_with("https://") || raw.link.starts_with("http://"))
    {
        return None;
    }
    let mut title = clean(&raw.title);
    // Google Actualités ajoute « - Source » à la fin du titre.
    if !raw.source.is_empty() {
        if let Some(short) = title.strip_suffix(&format!(" - {}", raw.source)) {
            title = short.to_string();
        }
    }
    let mut summary = clean(&raw.description);
    if summary.starts_with(&title) {
        summary.clear();
    }
    let source = if raw.source.is_empty() {
        default_source.to_string()
    } else {
        raw.source
    };
    Some(Item {
        paywalled: is_paywalled(&source, &raw.link),
        date: DateTime::parse_from_rfc2822(&raw.date)
            .ok()
            .map(|d| d.timestamp()),
        title,
        link: raw.link,
        source,
        summary,
        language,
    })
}

/// Titre simplifié, pour repérer un même article publié par plusieurs flux.
fn key(title: &str) -> String {
    title
        .to_lowercase()
        .nfd()
        .filter(|c| !is_combining_mark(*c) && c.is_alphanumeric())
        .collect()
}

/// Fusion des flux : sans doublons, du plus récent au plus ancien.
pub fn merge(lists: impl IntoIterator<Item = Vec<Item>>) -> Vec<Item> {
    let mut seen = HashSet::new();
    let mut result: Vec<Item> = lists
        .into_iter()
        .flatten()
        .filter(|item| seen.insert(key(&item.title)))
        .collect();
    result.sort_by_key(|item| std::cmp::Reverse(item.date.unwrap_or(i64::MIN)));
    result
}
