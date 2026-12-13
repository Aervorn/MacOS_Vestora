//! Texte d'un PDF par PDFKit, comme dans l'app Swift : reconstitué ligne par ligne d'après la position
//! des caractères, pour que l'intitulé d'un avis et son montant se retrouvent sur la même ligne.

use objc2::rc::Retained;
use objc2::AnyThread;
use objc2_foundation::{NSPoint, NSRect, NSSize, NSString, NSStringCompareOptions, NSURL};
use objc2_pdf_kit::{PDFDisplayBox, PDFDocument, PDFPage};

fn open(path: &str) -> Result<Retained<PDFDocument>, String> {
    let url = NSURL::fileURLWithPath(&NSString::from_str(path));
    // SAFETY : initialisation standard d'un document depuis une URL de fichier.
    unsafe { PDFDocument::initWithURL(PDFDocument::alloc(), &url) }
        .ok_or_else(|| "Impossible de lire ce PDF.".to_string())
}

fn pages(document: &PDFDocument) -> Vec<Retained<PDFPage>> {
    // SAFETY : les indices restent sous le nombre de pages.
    unsafe {
        (0..document.pageCount())
            .filter_map(|i| document.pageAtIndex(i))
            .collect()
    }
}

/// Texte brut, dans l'ordre fourni par PDFKit.
pub fn plain_text(path: &str) -> Result<String, String> {
    let document = open(path)?;
    // SAFETY : lecture seule du document.
    Ok(unsafe { document.string() }.map_or_else(String::new, |s| s.to_string()))
}

pub fn layout_text(path: &str) -> Result<String, String> {
    let document = open(path)?;
    Ok(pages(&document)
        .iter()
        .map(|p| page_layout(p))
        .collect::<Vec<_>>()
        .join("\n\n"))
}

struct Glyph {
    text: char,
    rect: NSRect,
}

impl Glyph {
    fn mid_y(&self) -> f64 {
        self.rect.origin.y + self.rect.size.height / 2.0
    }
}

fn page_layout(page: &PDFPage) -> String {
    // SAFETY : lecture seule de la page.
    let Some(string) = (unsafe { page.string() }) else {
        return String::new();
    };
    let mut glyphs = Vec::new();
    // PDFKit compte les caractères en unités UTF-16, comme NSString.
    let mut index = 0;
    for c in string.to_string().chars() {
        let at = index;
        index += c.len_utf16();
        if matches!(
            c,
            '\n' | '\r' | '\u{2028}' | '\u{2029}' | '\u{85}' | '\u{b}' | '\u{c}'
        ) {
            continue;
        }
        // SAFETY : `at` est inférieur à la longueur du texte de la page.
        let rect = unsafe { page.characterBoundsAtIndex(at as isize) };
        if (rect.size.width > 0.0 || c == ' ') && rect.size.height > 0.0 {
            glyphs.push(Glyph { text: c, rect });
        }
    }

    // Regroupement en lignes : même hauteur à 40 % de la hauteur d'un caractère près.
    glyphs.sort_by(|a, b| b.mid_y().total_cmp(&a.mid_y()));
    let mut rows: Vec<Vec<Glyph>> = Vec::new();
    let (mut row_y, mut row_height) = (0.0, 0.0_f64);
    for glyph in glyphs {
        match rows.last_mut() {
            Some(row)
                if (glyph.mid_y() - row_y).abs()
                    <= row_height.max(glyph.rect.size.height) * 0.4 =>
            {
                row.push(glyph)
            }
            _ => {
                row_y = glyph.mid_y();
                row_height = glyph.rect.size.height;
                rows.push(vec![glyph]);
            }
        }
    }

    // Dans chaque ligne : de gauche à droite, espaces selon l'écart entre caractères.
    rows.into_iter()
        .map(|mut row| {
            row.sort_by(|a, b| a.rect.origin.x.total_cmp(&b.rect.origin.x));
            let mut line = String::new();
            let mut last_max_x: Option<f64> = None;
            for glyph in row.iter().filter(|g| g.text != ' ') {
                if let Some(last) = last_max_x {
                    let gap = glyph.rect.origin.x - last;
                    let unit = (glyph.rect.size.height * 0.25).max(1.0);
                    if gap > unit * 6.0 {
                        line.push_str("    ");
                    } else if gap > unit {
                        line.push(' ');
                    }
                }
                line.push(glyph.text);
                last_max_x = Some(glyph.rect.origin.x + glyph.rect.size.width);
            }
            line
        })
        .collect::<Vec<_>>()
        .join("\n")
}

/// Pour un intitulé, le texte de toute la largeur de la page à la hauteur de chaque occurrence.
pub fn line_finder(path: &str) -> Result<impl FnMut(&str) -> Vec<String>, String> {
    let document = open(path)?;
    Ok(move |label: &str| {
        let options = NSStringCompareOptions::CaseInsensitiveSearch
            | NSStringCompareOptions::DiacriticInsensitiveSearch;
        // SAFETY : recherche et lecture seules dans le document.
        unsafe {
            let mut lines = Vec::new();
            let matches = document.findString_withOptions(&NSString::from_str(label), options);
            for found in (0..matches.count()).map(|i| matches.objectAtIndex(i)) {
                let Some(page) = found.pages().firstObject() else {
                    continue;
                };
                let bounds = found.boundsForPage(&page);
                let media = page.boundsForBox(PDFDisplayBox::MediaBox);
                // Bande étroite au milieu de l'intitulé, puis plus haute : un renvoi en exposant ou un
                // montant légèrement décalé peut sortir de la bande étroite.
                for (inset, extra) in [(0.3, 0.0), (0.0, 0.0), (0.0, 0.4), (0.0, 0.8)] {
                    let height = bounds.size.height;
                    let band = NSRect::new(
                        NSPoint::new(media.origin.x, bounds.origin.y + height * (inset - extra)),
                        NSSize::new(
                            media.size.width,
                            (height * (1.0 - 2.0 * inset + 2.0 * extra)).max(1.0),
                        ),
                    );
                    if let Some(line) = page.selectionForRect(band).and_then(|s| s.string()) {
                        let line = line.to_string();
                        if !line.is_empty() {
                            lines.push(line.replace('\n', "    "));
                        }
                    }
                }
            }
            lines
        }
    })
}
