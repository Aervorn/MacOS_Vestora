import Foundation

/// Un article d'actualité, lu dans un flux RSS public.
struct NewsItem: Identifiable, Hashable, Sendable {
    enum Language: String, CaseIterable, Sendable {
        case french = "FR"
        case english = "EN"
    }

    var title: String
    var link: URL
    var source: String
    var date: Date?
    var summary: String
    var language: Language

    var id: String { link.absoluteString }

    /// Titre simplifié, pour repérer un même article publié par plusieurs flux.
    var dedupKey: String {
        title.lowercased()
            .folding(options: [.diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}

/// Flux RSS publics, sans clé ni abonnement.
struct NewsSource: Sendable {
    var name: String
    var url: URL
    var language: NewsItem.Language

    static func googleNews(query: String, language: NewsItem.Language) -> NewsSource {
        var components = URLComponents(string: "https://news.google.com/rss/search")!
        let locale = language == .french ? ("fr", "FR", "FR:fr") : ("en-US", "US", "US:en")
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "hl", value: locale.0),
            URLQueryItem(name: "gl", value: locale.1),
            URLQueryItem(name: "ceid", value: locale.2),
        ]
        return NewsSource(name: "Google Actualités", url: components.url!, language: language)
    }

    /// Flux pour une action : Yahoo Finance (par symbole) et Google Actualités (par nom), en anglais et en français.
    static func all(for stock: TrackedStock) -> [NewsSource] {
        let symbol = stock.symbol.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? stock.symbol
        let name = stock.displayName
        var sources: [NewsSource] = []
        if let yahoo = URL(string: "https://feeds.finance.yahoo.com/rss/2.0/headline?s=\(symbol)&region=US&lang=en-US") {
            sources.append(NewsSource(name: "Yahoo Finance", url: yahoo, language: .english))
        }
        sources.append(.googleNews(query: "\(name) \(stock.symbol) stock", language: .english))
        sources.append(.googleNews(query: "\(name) action", language: .french))
        sources.append(.googleNews(query: "\(name) site:zonebourse.com", language: .french))
        return sources
    }
}

/// Sources dont les articles sont en général réservés aux abonnés.
enum Paywall {
    static let sources = [
        "wall street journal", "wsj", "bloomberg", "financial times", "ft.com", "barron",
        "investor's business daily", "investors.com", "the information", "the economist",
        "les echos", "l'opinion", "le monde", "new york times", "nytimes", "reuters breakingviews",
    ]

    static func isPaywalled(_ item: NewsItem) -> Bool {
        let haystack = (item.source + " " + (item.link.host() ?? "")).lowercased()
        return sources.contains { haystack.contains($0) }
    }
}

/// Lecture d'un flux RSS 2.0 (titre, lien, date, résumé, source).
enum RSSParser {
    static func parse(_ data: Data, language: NewsItem.Language, defaultSource: String) -> [NewsItem] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items.compactMap { raw in
            guard let link = URL(string: raw.link.trimmingCharacters(in: .whitespacesAndNewlines)),
                  !raw.title.isEmpty else { return nil }
            let source = raw.source.isEmpty ? defaultSource : raw.source
            var title = clean(raw.title)
            // Google Actualités ajoute « - Source » à la fin du titre.
            if !raw.source.isEmpty, title.hasSuffix(" - \(raw.source)") {
                title = String(title.dropLast(raw.source.count + 3))
            }
            var summary = clean(raw.description)
            if summary.hasPrefix(title) { summary = "" }
            return NewsItem(title: title, link: link, source: source, date: parseDate(raw.pubDate),
                            summary: summary, language: language)
        }
    }

    /// Retire les balises HTML et les entités courantes.
    static func clean(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, value) in ["&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">"] {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        return result
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Date RFC 822 : « Tue, 03 Nov 2026 14:00:00 GMT » ou « +0000 ».
    static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return date
            }
        }
        return nil
    }

    private struct RawItem {
        var title = ""
        var link = ""
        var pubDate = ""
        var description = ""
        var source = ""
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var items: [RawItem] = []
        private var current: RawItem?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            if elementName == "item" { current = RawItem() }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            text += String(decoding: CDATABlock, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            guard current != nil else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "title": current?.title = value
            case "link": current?.link = value
            case "pubDate": current?.pubDate = value
            case "description": current?.description = value
            case "source": current?.source = value
            case "item":
                if let item = current { items.append(item) }
                current = nil
            default: break
            }
            text = ""
        }
    }
}

/// Fusion des flux : sans doublons, sans sources payantes si demandé, du plus récent au plus ancien.
enum NewsMerge {
    static func merge(_ lists: [[NewsItem]], hidePaywalled: Bool) -> [NewsItem] {
        var seen = Set<String>()
        var result: [NewsItem] = []
        for item in lists.flatMap({ $0 }) {
            if hidePaywalled, Paywall.isPaywalled(item) { continue }
            guard seen.insert(item.dedupKey).inserted else { continue }
            result.append(item)
        }
        return result.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}
