use chrono::{NaiveDate, Utc};
use rust_decimal::Decimal;
use rust_decimal_macros::dec;
use std::str::FromStr;
use vestora_core::demo;
use vestora_core::frise::{self, DotState};
use vestora_core::news::{self, Language};

fn today() -> NaiveDate {
    NaiveDate::from_ymd_opt(2026, 12, 13).unwrap()
}

#[test]
fn frise_de_la_demonstration() {
    let payload = demo::payload(today());
    let f = frise::build(&payload, Some(dec!(100)), &Utc, today()).unwrap();
    assert_eq!(f.states.len(), f.months);
    let now = &f.states[f.current];
    assert_eq!(now.date, today());
    // Les mêmes chiffres que le tableau de bord de la démonstration.
    assert_eq!(now.sellable.shares, "205");
    assert_eq!(now.upcoming.shares, "60");
    assert_eq!(now.sellable.value.as_deref(), Some("20500"));
    // Au début rien n'est acquis ; à la fin tout l'est, et rien n'est plus à venir.
    let first = &f.states[0];
    assert!(first
        .lots
        .iter()
        .flatten()
        .all(|s| *s == DotState::Upcoming));
    let last = f.states.last().unwrap();
    assert_eq!(last.upcoming.shares, "0");
    assert_eq!(last.holding.shares, "0");
    assert_eq!(Decimal::from_str(&last.sellable.shares).unwrap(), dec!(265));
    assert!(last.lots.iter().flatten().any(|s| *s == DotState::Sold));
}

const FEED: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel><title>Acme</title>
<item>
  <title>Acme dépasse les attentes - Zonebourse</title>
  <link>https://news.google.com/rss/articles/ABC</link>
  <pubDate>Tue, 03 Nov 2026 14:00:00 GMT</pubDate>
  <description>&lt;a href="https://x"&gt;Acme dépasse les attentes&lt;/a&gt;&amp;nbsp;&lt;font&gt;Zonebourse&lt;/font&gt;</description>
  <source url="https://www.zonebourse.com">Zonebourse</source>
</item>
<item>
  <title><![CDATA[Acme shares climb - The Wall Street Journal]]></title>
  <link>https://news.google.com/rss/articles/DEF</link>
  <pubDate>Tue, 03 Nov 2026 16:30:00 +0000</pubDate>
  <description>Acme shares climb</description>
  <source url="https://www.wsj.com">The Wall Street Journal</source>
</item>
<item><title>Sans lien web</title><link>file:///etc</link></item>
</channel></rss>"#;

#[test]
fn flux_rss() {
    let items = news::parse(FEED.as_bytes(), Language::French, "Google Actualités");
    assert_eq!(items.len(), 2);
    assert_eq!(items[0].title, "Acme dépasse les attentes");
    assert_eq!(items[0].source, "Zonebourse");
    assert_eq!(items[0].date, Some(1_793_714_400));
    assert_eq!(items[0].summary, "");
    assert!(!items[0].paywalled && items[1].paywalled);
    let merged = news::merge([items.clone(), items]);
    let sources: Vec<_> = merged.iter().map(|i| i.source.as_str()).collect();
    assert_eq!(sources, ["The Wall Street Journal", "Zonebourse"]);
    assert_eq!(
        news::clean("<b>Acme</b>&nbsp;&amp; Globex"),
        "Acme & Globex"
    );
    assert!(news::sources("AAPL", "Apple")[2]
        .url
        .contains("q=Apple%20action"));
}
