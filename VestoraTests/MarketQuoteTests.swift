import Foundation
import Testing

@Suite("Données de marché")
struct MarketQuoteTests {
    @Test func lectureDUnCoursTwelveData() throws {
        let json = """
        {"symbol":"ACME","name":"Acme Corp.","currency":"USD","datetime":"2026-11-03","timestamp":1762180200,
         "last_quote_at":1762196400,"open":"340.10","close":"345.12","previous_close":"340.00",
         "change":"5.12","percent_change":"1.50588","is_market_open":true}
        """
        let quote = try ReferenceParsing.twelveDataQuote(Data(json.utf8))
        #expect(quote.price == dec("345.12"))
        #expect(quote.previousClose == 340)
        #expect(quote.isMarketOpen == true)
        #expect(quote.quotedAt == Date(timeIntervalSince1970: 1_762_196_400))
        #expect(quote.change == dec("5.12"))
        #expect(abs((quote.changeRatio ?? 0) - dec("0.0150588")) < dec("0.000001"))
    }

    @Test func erreurTwelveData() {
        let json = #"{"code":401,"message":"Invalid API key","status":"error"}"#
        #expect(throws: ReferenceDataError.self) {
            try ReferenceParsing.twelveDataQuote(Data(json.utf8))
        }
    }

    @Test func valeurDesActions() {
        let breakdown = StatusBreakdown(sold: 100, sellable: 10, holding: 20, upcoming: 30)
        let value = HoldingValue(breakdown: breakdown, priceUSD: 300, eurPerUsd: dec("0.9"))
        #expect(value.sellable == 2_700)
        #expect(value.holding == 5_400)
        #expect(value.upcoming == 8_100)
        #expect(value.owned == 8_100)
    }

    @Test func tauxInverse() {
        let rate = LiveRate(eurPerUsd: dec("0.8"), source: .ecb, quotedAt: .now, fetchedAt: .now)
        #expect(rate.usdPerEur == dec("1.25"))
    }

    @Test func horairesDeNewYork() {
        // Mardi 3 novembre 2026 : 15 h UTC = 10 h à New York (heure d'hiver depuis le 1er novembre).
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        func at(_ d: Int, _ h: Int, _ m: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
        }
        #expect(MarketHours.isRegularSession(at: at(3, 15, 0)))
        #expect(!MarketHours.isRegularSession(at: at(3, 14, 29)))   // 9 h 29
        #expect(MarketHours.isRegularSession(at: at(3, 14, 30)))    // 9 h 30
        #expect(!MarketHours.isRegularSession(at: at(3, 21, 0)))    // 16 h
        #expect(!MarketHours.isRegularSession(at: at(7, 15, 0)))    // samedi
    }
}

@Suite("Horaires de New York en heure de Paris")
struct MarketHoursParisTests {
    private func parisHours(_ y: Int, _ m: Int, _ d: Int) -> (String, String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let date = calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
        let session = MarketHours.regularSession(on: date)
        func hm(_ instant: Date) -> String {
            let c = calendar.dateComponents([.hour, .minute], from: instant)
            return String(format: "%02d:%02d", c.hour!, c.minute!)
        }
        return (hm(session.open), hm(session.close))
    }

    @Test func hiver() {
        #expect(parisHours(2026, 11, 4) == ("15:30", "22:00"))
    }

    @Test func ete() {
        #expect(parisHours(2026, 7, 1) == ("15:30", "22:00"))
    }

    @Test func printempsDecale() {
        // Les États-Unis passent à l'heure d'été le 8 mars 2026, la France le 29.
        #expect(parisHours(2026, 3, 10) == ("14:30", "21:00"))
    }

    @Test func automneDecale() {
        // La France repasse à l'heure d'hiver le 25 octobre 2026, les États-Unis le 1er novembre.
        #expect(parisHours(2026, 10, 28) == ("14:30", "21:00"))
    }
}
