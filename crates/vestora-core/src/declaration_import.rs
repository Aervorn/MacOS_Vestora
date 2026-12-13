//! Lecture du texte d'une déclaration en ligne, d'un avis d'impôt et du barème officiel.

use crate::declaration::{BoxKind, DeclarationBox};
use crate::rules::TaxBracket;
use regex::Regex;
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::str::FromStr;
use unicode_normalization::char::is_combining_mark;
use unicode_normalization::UnicodeNormalization;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Declaration {
    pub boxes: Vec<DeclarationBox>,
    /// Cases de vente d'actions trouvées et écartées (calculées par l'app).
    pub skipped_share_boxes: Vec<DeclarationBox>,
    /// Avance de 60 % reçue en janvier (somme des déclarants).
    pub advance_received: Option<Decimal>,
    /// Nombre d'enfants à charge (case F de la page 1), si lisible.
    pub children: Option<u32>,
}

fn regex(pattern: &str) -> Regex {
    Regex::new(pattern).expect("expression valide")
}

/// « 85 408 » ou « 85408 » → 85408.
fn whole(text: &str) -> Option<Decimal> {
    let digits: String = text.chars().filter(char::is_ascii_digit).collect();
    Decimal::from_str(&digits).ok()
}

/// La page liste les cases ainsi : `1AJ Salaires - Déclarant 1 : 85408`. Les détails connus de
/// l'administration reprennent les codes suivis d'une parenthèse : ils sont ignorés.
pub fn declaration(text: &str) -> Declaration {
    let line_pattern = regex(
        r"^\s*([0-9][A-Z]{2})\s+(.+?)\s*:\s*([0-9][0-9 \x{00A0}\x{202F}]*)\s*(?:€|euros)?\s*$",
    );
    let mut result = Declaration::default();
    let mut seen = HashSet::new();
    for line in text.lines() {
        let Some(found) = line_pattern.captures(line) else {
            continue;
        };
        let Some(amount) = whole(&found[3]) else {
            continue;
        };
        let code = found[1].to_string();
        if !seen.insert(code.clone()) {
            continue;
        }
        let mut entry = DeclarationBox {
            code,
            amount,
            custom_kind: None,
            note: String::new(),
        };
        if !entry.known() {
            entry.note = found[2].trim().to_string();
        }
        if entry.kind() == BoxKind::ShareSale {
            result.skipped_share_boxes.push(entry);
        } else {
            result.boxes.push(entry);
        }
    }
    result.advance_received = advance(text);
    result.children = children(text);
    result
}

/// « Avance de 60 % … : Déclarant 1 : 753 / Déclarant 2 : 752 ».
fn advance(text: &str) -> Option<Decimal> {
    let start = text.find("Avance de 60")?;
    let tail: String = text[start..].chars().skip(12).take(400).collect();
    let values: Vec<Decimal> = regex(r"Déclarant\s*[12]\s*:\s*([0-9][0-9 \x{00A0}\x{202F}]*)")
        .captures_iter(&tail)
        .filter_map(|c| whole(&c[1]))
        .collect();
    (!values.is_empty()).then(|| values.into_iter().sum())
}

/// Selon l'ordre du texte : « … l'âge . . . F 2 », ou « 2 » sur la ligne précédente.
fn children(text: &str) -> Option<u32> {
    [
        r"quel que soit l.âge[ .]*F[ \t]+([0-9]{1,2})\b",
        r"\n[ \t]*([0-9]{1,2})[ \t]*\n[^\n]*quel que soit l.âge[ .]*F[ \t]*\n",
    ]
    .iter()
    .find_map(|p| regex(p).captures(text).and_then(|c| c[1].parse().ok()))
}

/// « DÉCLARATION DES REVENUS 2024 » ou « sur les revenus de 2024 ».
pub fn year(text: &str) -> Option<i32> {
    [
        r"(?i)REVENUS\s+(20[0-9]{2})",
        r"(?i)revenus de\s+(20[0-9]{2})",
    ]
    .iter()
    .find_map(|p| regex(p).captures(text).and_then(|c| c[1].parse().ok()))
}

/// Valeurs relevées sur un avis d'imposition, pour comparer avec le calcul de l'app.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Notice {
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub taxable_income: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub progressive_tax: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub reductions: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub flat_tax: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub net_income_tax: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub social_charges: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub total_due: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub reference_income: Option<Decimal>,
    #[serde(default, with = "optional", skip_serializing_if = "Option::is_none")]
    pub parts: Option<Decimal>,
}

mod optional {
    use super::*;
    use serde::{Deserializer, Serializer};

    pub fn serialize<S: Serializer>(value: &Option<Decimal>, s: S) -> Result<S::Ok, S::Error> {
        value.map(crate::backup::json::to_number).serialize(s)
    }

    pub fn deserialize<'de, D: Deserializer<'de>>(d: D) -> Result<Option<Decimal>, D::Error> {
        Option::<serde_json::Number>::deserialize(d)?
            .map(|n| {
                Decimal::from_str(&n.to_string())
                    .or_else(|_| Decimal::from_scientific(&n.to_string()))
                    .map_err(serde::de::Error::custom)
            })
            .transpose()
    }
}

/// Minuscules, sans accents, apostrophes droites.
fn fold(text: &str) -> String {
    text.trim()
        .nfd()
        .filter(|c| !is_combining_mark(*c))
        .map(|c| if c == '’' { '\'' } else { c })
        .flat_map(char::to_lowercase)
        .collect()
}

/// Dernier montant d'une ligne : groupes de chiffres séparés par des espaces simples (« 238 694 »).
fn last_amount(text: &str) -> Option<Decimal> {
    let amounts = regex(r"\d{1,3}(?:[ \x{00A0}\x{202F}]\d{3})+(?:,\d{2})?|\d+(?:,\d{2})?");
    let found: Vec<_> = amounts.find_iter(text).collect();
    let token = found.last()?.as_str();
    let token = token.split(',').next().unwrap_or(token);
    let value = whole(token)?;
    let digits = token.chars().filter(char::is_ascii_digit).count();
    // Un nombre de 1 ou 2 chiffres juste après l'intitulé est un renvoi de notice, pas un montant.
    (digits >= 3 || (found.len() == 1 && !text.contains('.'))).then_some(value)
}

/// Montant qui suit l'intitulé sur sa ligne.
fn amount_after(line: &str, label: &str) -> Option<Decimal> {
    let (line, label) = (fold(line), fold(label));
    match line.find(&label) {
        Some(at) => last_amount(&line[at + label.len()..]),
        None => last_amount(&line),
    }
}

/// `line_for` donne, pour un intitulé, les lignes candidates de l'avis (dans l'app : des bandes de la
/// page PDF à la hauteur de l'intitulé, de plus en plus hautes).
pub fn notice_from(mut line_for: impl FnMut(&str) -> Vec<String>) -> Notice {
    // Intitulés courts, pour résister aux variantes de l'avis (apostrophes, renvois).
    let mut read = |labels: &[&str]| {
        labels.iter().find_map(|label| {
            line_for(label)
                .iter()
                .find_map(|line| amount_after(line, label))
        })
    };
    Notice {
        taxable_income: read(&["Revenu imposable"]),
        progressive_tax: read(&["soumis au barème"]),
        reductions: read(&["Total des réductions"]),
        flat_tax: read(&["Impôt proportionnel"]),
        net_income_tax: read(&[
            "Total de l'impôt sur le revenu net",
            "impôt sur le revenu net",
        ]),
        social_charges: read(&["prélèvements sociaux nets"]),
        total_due: read(&["RESTANT A PAYER"]),
        reference_income: read(&["Revenu fiscal de référence"]),
        parts: None,
    }
}

/// Texte déjà mis en lignes : les lignes qui contiennent l'intitulé.
pub fn notice(text: &str) -> Notice {
    notice_from(|label| {
        let wanted = fold(label);
        text.lines()
            .filter(|l| fold(l).contains(&wanted))
            .map(String::from)
            .collect()
    })
}

impl Notice {
    /// Complète les montants manquants avec ceux d'une autre lecture.
    pub fn fill(&mut self, other: Notice) {
        macro_rules! fill {
            ($($field:ident),*) => { $(self.$field = self.$field.or(other.$field);)* };
        }
        fill!(
            taxable_income,
            progressive_tax,
            reductions,
            flat_tax,
            net_income_tax,
            social_charges,
            total_due,
            reference_income,
            parts
        );
    }
}

pub const BAREME_URL: &str = "https://www.service-public.gouv.fr/particuliers/vosdroits/F1419";

#[derive(Clone, Debug, PartialEq)]
pub struct Bareme {
    /// Année des revenus à laquelle s'applique le barème.
    pub year: i32,
    pub brackets: Vec<TaxBracket>,
}

/// Lit le tableau « Barème progressif applicable aux revenus de … » de la fiche F1419.
pub fn bareme(html: &str) -> Option<Bareme> {
    let mut text = regex(r"<[^>]+>").replace_all(html, " ").into_owned();
    for (entity, value) in [
        ("&nbsp;", " "),
        ("&#160;", " "),
        ("&amp;", "&"),
        ("&#039;", "'"),
        ("&#39;", "'"),
        ("&rsquo;", "'"),
        ("&euro;", "€"),
        ("\u{00A0}", " "),
        ("\u{202F}", " "),
        ("’", "'"),
    ] {
        text = text.replace(entity, value);
    }
    let text = regex(r"[ \t\r\n]+").replace_all(&text, " ").into_owned();
    let title = regex(r"Barème progressif applicable aux revenus de (20\d{2})").captures(&text)?;
    let year: i32 = title[1].parse().ok()?;
    let table: String = text[title.get(0)?.end()..].chars().take(1500).collect();
    let amount = r"(\d{1,3}(?: \d{3})*) €";
    let rows = regex(&format!(
        r"(?:Jusqu'à {amount}|De \d{{1,3}}(?: \d{{3}})* € à {amount}|Plus de \d{{1,3}}(?: \d{{3}})* €)\D*?(\d{{1,2}}(?:,\d+)?) %"
    ));
    let mut brackets = Vec::new();
    for row in rows.captures_iter(&table) {
        let up_to = row
            .get(1)
            .or_else(|| row.get(2))
            .and_then(|m| whole(m.as_str()));
        let rate = Decimal::from_str(&row[3].replace(',', ".")).ok()?;
        brackets.push(TaxBracket {
            up_to,
            rate: (rate / dec!(100)).normalize(),
        });
        if up_to.is_none() {
            break;
        }
    }
    let complete = brackets.len() >= 3 && brackets.last()?.up_to.is_none();
    complete.then_some(Bareme { year, brackets })
}
