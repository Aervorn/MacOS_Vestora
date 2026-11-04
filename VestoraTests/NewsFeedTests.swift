import Foundation
import Testing

@Suite("Actualités")
struct NewsFeedTests {
    let googleFeed = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0"><channel><title>Acme</title>
    <item>
      <title>Acme dépasse les attentes - Zonebourse</title>
      <link>https://news.google.com/rss/articles/ABC</link>
      <pubDate>Tue, 03 Nov 2026 14:00:00 GMT</pubDate>
      <description>&lt;a href="https://x"&gt;Acme dépasse les attentes&lt;/a&gt;&amp;nbsp;&lt;font&gt;Zonebourse&lt;/font&gt;</description>
      <source url="https://www.zonebourse.com">Zonebourse</source>
    </item>
    <item>
      <title>Acme shares climb - The Wall Street Journal</title>
      <link>https://news.google.com/rss/articles/DEF</link>
      <pubDate>Tue, 03 Nov 2026 16:30:00 GMT</pubDate>
      <description>Acme shares climb</description>
      <source url="https://www.wsj.com">The Wall Street Journal</source>
    </item>
    </channel></rss>
    """

    @Test func lectureDUnFluxGoogleActualites() {
        let items = RSSParser.parse(Data(googleFeed.utf8), language: .french, defaultSource: "Google Actualités")
        #expect(items.count == 2)
        #expect(items[0].title == "Acme dépasse les attentes")
        #expect(items[0].source == "Zonebourse")
        #expect(items[0].link.absoluteString == "https://news.google.com/rss/articles/ABC")
        #expect(items[0].date == Date(timeIntervalSince1970: 1_793_714_400))
        #expect(items[0].language == .french)
    }

    @Test func sourcesPayantesEtDoublons() {
        let items = RSSParser.parse(Data(googleFeed.utf8), language: .english, defaultSource: "Google")
        #expect(Paywall.isPaywalled(items[1]))
        #expect(!Paywall.isPaywalled(items[0]))

        let merged = NewsMerge.merge([items, items], hidePaywalled: true)
        #expect(merged.count == 1)
        #expect(merged[0].source == "Zonebourse")

        // Sans filtre : les deux articles, du plus récent au plus ancien.
        let all = NewsMerge.merge([items], hidePaywalled: false)
        #expect(all.map(\.source) == ["The Wall Street Journal", "Zonebourse"])
    }

    @Test func nettoyageDuHTML() {
        #expect(RSSParser.clean("<b>Acme</b>&nbsp;&amp; Globex") == "Acme & Globex")
    }
}
