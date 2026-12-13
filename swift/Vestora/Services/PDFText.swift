import CoreGraphics
import Foundation
import PDFKit

/// Texte d'un PDF, reconstitué ligne par ligne d'après la position des caractères
/// (comme `pdftotext -layout`) : sur un avis d'imposition, l'intitulé et son montant
/// se retrouvent sur la même ligne, même s'ils sont dans des colonnes différentes.
enum PDFText {
    static func layoutText(of url: URL) -> String? {
        guard let document = PDFDocument(url: url) else { return nil }
        var pages: [String] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            pages.append(layoutText(of: page))
        }
        return pages.joined(separator: "\n\n")
    }

    /// Pour un intitulé, le texte de toute la largeur de la page à la hauteur de sa première occurrence :
    /// l'intitulé et son montant, même s'ils sont dans des colonnes éloignées.
    static func lineFinder(for url: URL) -> ((String) -> [String])? {
        guard let document = PDFDocument(url: url) else { return nil }
        return { label in
            var lines: [String] = []
            let matches = document.findString(label, withOptions: [.caseInsensitive, .diacriticInsensitive])
            for match in matches {
                guard let page = match.pages.first else { continue }
                let bounds = match.bounds(for: page)
                let pageBounds = page.bounds(for: .mediaBox)
                // Bande étroite au milieu de l'intitulé, puis plus haute : un renvoi en exposant ou un montant
                // légèrement décalé verticalement peut sortir de la bande étroite.
                for (inset, extra) in [(0.3, 0.0), (0.0, 0.0), (0.0, 0.4), (0.0, 0.8)] {
                    let band = CGRect(
                        x: pageBounds.minX,
                        y: bounds.minY + bounds.height * (inset - extra),
                        width: pageBounds.width,
                        height: max(bounds.height * (1 - 2 * inset + 2 * extra), 1)
                    )
                    if let line = page.selection(for: band)?.string, !line.isEmpty {
                        lines.append(line.replacingOccurrences(of: "\n", with: "    "))
                    }
                }
            }
            return lines
        }
    }

    /// Texte brut, dans l'ordre fourni par PDFKit.
    static func plainText(of url: URL) -> String? {
        PDFDocument(url: url)?.string
    }

    private struct Glyph {
        var text: String
        var rect: CGRect
    }

    private static func layoutText(of page: PDFPage) -> String {
        guard let string = page.string else { return "" }
        let characters = string as NSString
        var glyphs: [Glyph] = []
        glyphs.reserveCapacity(characters.length)
        for index in 0..<characters.length {
            let text = characters.substring(with: NSRange(location: index, length: 1))
            guard text.rangeOfCharacter(from: .newlines) == nil else { continue }
            let rect = page.characterBounds(at: index)
            guard rect.width > 0 || text == " ", rect.height > 0 else { continue }
            glyphs.append(Glyph(text: text, rect: rect))
        }

        // Regroupement en lignes : même hauteur à 40 % de la hauteur d'un caractère près.
        let sorted = glyphs.sorted { $0.rect.midY > $1.rect.midY }
        var rows: [[Glyph]] = []
        var rowY: CGFloat = 0
        var rowHeight: CGFloat = 0
        for glyph in sorted {
            if let _ = rows.last, abs(glyph.rect.midY - rowY) <= max(rowHeight, glyph.rect.height) * 0.4 {
                rows[rows.count - 1].append(glyph)
            } else {
                rows.append([glyph])
                rowY = glyph.rect.midY
                rowHeight = glyph.rect.height
            }
        }

        // Dans chaque ligne : tri de gauche à droite, espaces selon l'écart entre caractères.
        return rows.map { row in
            let ordered = row.sorted { $0.rect.minX < $1.rect.minX }
            var line = ""
            var lastMaxX: CGFloat?
            for glyph in ordered where glyph.text != " " {
                if let lastMaxX {
                    let gap = glyph.rect.minX - lastMaxX
                    let unit = max(glyph.rect.height * 0.25, 1)
                    if gap > unit * 6 {
                        line += "    "
                    } else if gap > unit {
                        line += " "
                    }
                }
                line += glyph.text
                lastMaxX = glyph.rect.maxX
            }
            return line
        }
        .joined(separator: "\n")
    }
}
