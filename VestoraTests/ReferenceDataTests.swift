import Foundation
import Testing

private func bar(_ open: String, _ high: String, _ low: String, _ close: String) -> DailyBar {
    DailyBar(open: dec(open), high: dec(high), low: dec(low), close: dec(close))
}

@Suite("Données de référence")
struct ReferenceDataTests {
    @Test func lectureFrankfurter() throws {
        let json = #"{"amount":1.0,"base":"USD","date":"2021-06-15","rates":{"EUR":0.82481}}"#
        let result = try ReferenceParsing.frankfurterRate(Data(json.utf8))
        #expect(result.date == day(2021, 6, 15))
        #expect(abs(result.eurPerUsd - dec("0.82481")) < dec("0.0000001"))
    }

    @Test func lectureTwelveData() throws {
        let json = #"""
        {"meta":{"symbol":"ACME","interval":"1day"},
         "values":[{"datetime":"2021-06-15","open":"52.5","high":"52.9","low":"51.8","close":"52.07","volume":"50"},
                   {"datetime":"2021-06-14","open":"52.0","high":"52.6","low":"51.9","close":"52.30","volume":"50"}],
         "status":"ok"}
        """#
        let history = try ReferenceParsing.twelveDataHistory(Data(json.utf8))
        #expect(history.session(onOrAfter: day(2021, 6, 15))?.bar == bar("52.5", "52.9", "51.8", "52.07"))
        #expect(history.session(before: day(2021, 6, 15))?.bar.close == dec("52.30"))
    }

    @Test func erreurTwelveData() {
        let json = #"{"code":401,"message":"**apikey** parameter is incorrect","status":"error"}"#
        #expect(throws: ReferenceDataError.self) {
            try ReferenceParsing.twelveDataHistory(Data(json.utf8))
        }
    }

    @Test func rechercheEnArriere() {
        // Utilisée pour le taux BCE d'un jour sans publication.
        let series = DailySeries([(day(2025, 6, 13), dec("0.8640"))])
        let found = series.value(onOrBefore: day(2025, 6, 15))
        #expect(found?.date == day(2025, 6, 13))
        #expect(series.value(onOrBefore: day(2025, 7, 15)) == nil)
    }

    @Test func dateDOperation() {
        #expect(MarketCalendar.operationDate(for: day(2025, 3, 15)) == day(2025, 3, 17)) // samedi
        #expect(MarketCalendar.operationDate(for: day(2025, 6, 15)) == day(2025, 6, 16)) // dimanche
        #expect(MarketCalendar.operationDate(for: day(2025, 9, 15)) == day(2025, 9, 15)) // lundi
    }

    @Test func referencesDeCours() {
        // Vendredi 14 et lundi 17 mars 2025 (le 15 est un samedi : opération le lundi).
        let history = PriceHistory([
            (day(2025, 3, 14), bar("95", "98", "94.5", "97.77")),
            (day(2025, 3, 17), bar("95.5", "97.5", "91.17", "97.25")),
        ])
        let operation = day(2025, 3, 17)
        #expect(PriceReference.close.value(in: history, operationDate: operation)?.value == dec("97.25"))
        #expect(PriceReference.previousClose.value(in: history, operationDate: operation)?.value == dec("97.77"))
        #expect(PriceReference.previousClose.value(in: history, operationDate: operation)?.date == day(2025, 3, 14))
        #expect(PriceReference.open.value(in: history, operationDate: operation)?.value == dec("95.5"))
        #expect(PriceReference.midpoint.value(in: history, operationDate: operation)?.value == dec("94.335"))
    }

    @Test func clotureDuLendemainEtRechercheDeLaClotureIdentique() {
        let history = PriceHistory([
            (day(2025, 3, 13), bar("1", "1", "1", "95.00")),
            (day(2025, 3, 14), bar("1", "1", "1", "97.77")),
            (day(2025, 3, 17), bar("1", "1", "1", "97.25")),
            (day(2025, 3, 18), bar("1", "1", "1", "94.335")),
            (day(2025, 3, 19), bar("1", "1", "1", "95.60")),
        ])
        let operation = day(2025, 3, 17)
        #expect(PriceReference.nextClose.value(in: history, operationDate: operation)?.date == day(2025, 3, 18))
        #expect(PriceReference.nextClose.value(in: history, operationDate: operation)?.value == dec("94.335"))

        let match = history.closeMatching(dec("94.335"), around: operation, tolerance: Verification.matchTolerance)
        #expect(match?.offset == 1)
        #expect(match?.date == day(2025, 3, 18))
        // Clôture du vendredi précédent : J−1 en jours de bourse.
        #expect(history.closeMatching(dec("97.77"), around: operation, tolerance: Verification.matchTolerance)?.offset == -1)
        #expect(history.closeMatching(dec("75"), around: operation, tolerance: Verification.matchTolerance) == nil)
        #expect(Verification.offsetLabel(1) == "J+1")
        #expect(Verification.offsetLabel(0) == "J")
        #expect(Verification.offsetLabel(-2) == "J−2")
    }

    @Test func syntheseDesDecalages() {
        let history = PriceHistory([
            (day(2025, 3, 17), bar("1", "1", "1", "97.25")),
            (day(2025, 3, 18), bar("1", "1", "1", "94.335")),
            (day(2025, 6, 16), bar("1", "1", "1", "126.19")),
            (day(2025, 6, 17), bar("1", "1", "1", "124.995")),
        ])
        let lots = [
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: day(2025, 3, 15), rawQuantity: 80, fmvUSD: dec("94.335"), eurPerUsd: 1), grantID: "1"),
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: day(2025, 6, 15), rawQuantity: 70, fmvUSD: dec("124.995"), eurPerUsd: 1), grantID: "1"),
        ]
        let checks = Verification.checks(lots: lots, prices: history, rates: nil)
        let summary = Verification.closeOffsetSummary(checks)
        #expect(summary.count == 1)
        #expect(summary.first?.offset == 1)
        #expect(summary.first?.count == 2)
        let ranking = Verification.referenceMatches(checks)
        #expect(ranking.first { $0.reference == .nextClose }?.matches == 2)
        #expect(ranking.first { $0.reference == .delivery }?.matches == 2)
        // Règle de livraison par défaut : les deux dates sont dans la tolérance, même à 0 %.
        #expect(checks.allSatisfy { $0.priceStatus(tolerance: 0) == .ok })
    }

    @Test func clotureDeLivraisonLaPlusProche() {
        let history = PriceHistory([
            (day(2025, 6, 16), bar("1", "1", "1", "126.19")),
            (day(2025, 6, 17), bar("1", "1", "1", "125.50")),
            (day(2025, 6, 18), bar("1", "1", "1", "124.05")),
            (day(2025, 6, 20), bar("1", "1", "1", "124.995")),
            (day(2025, 6, 23), bar("1", "1", "1", "124.99")),
        ])
        // Opération le lundi 16 : J+3 = vendredi 20 (le 19 est férié, absent de l'historique).
        let found = history.nearestDeliveryClose(to: dec("124.995"), around: day(2025, 6, 16))
        #expect(found?.date == day(2025, 6, 20))
        #expect(found?.value == dec("124.995"))
        // Le 23 (J+4) est hors fenêtre, même avec une clôture proche.
        #expect(history.nearestDeliveryClose(to: dec("124.99"), around: day(2025, 6, 16))?.date == day(2025, 6, 20))
    }

    @Test func comparaisonEtDetectionDeLaRegle() {
        let date = day(2025, 3, 15)
        let lots = [
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: date, rawQuantity: 80, fmvUSD: dec("94.335"), eurPerUsd: dec("0.9184")), grantID: "100001"),
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: date, rawQuantity: 70, fmvUSD: dec("94.335"), eurPerUsd: dec("0.9184")), grantID: "100002"),
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: day(2027, 3, 15), rawQuantity: 70, fmvUSD: nil, eurPerUsd: nil), grantID: "100002"),
        ]
        let history = PriceHistory([
            (day(2025, 3, 14), bar("95", "98", "94.5", "97.77")),
            (day(2025, 3, 17), bar("95.5", "97.5", "91.17", "97.25")),
        ])
        let rates = DailySeries([(day(2025, 3, 17), dec("0.9172"))])

        let byClose = Verification.checks(lots: lots, prices: history, priceReference: .close, rates: rates)
        #expect(byClose.count == 1)
        let check = byClose[0]
        #expect(check.operationDate == day(2025, 3, 17))
        #expect(check.lotCount == 2)
        #expect(check.grantIDs == ["100001", "100002"])
        #expect(check.priceStatus(tolerance: dec("0.005")) == .gap)
        #expect(check.priceStatus(tolerance: dec("0.05")) == .ok)
        #expect(check.rateStatus(tolerance: dec("0.002")) == .ok)
        #expect(check.rateStatus(tolerance: 0) == .gap)
        #expect(check.matchingReferences(tolerance: Verification.matchTolerance) == [.midpoint])

        let byMidpoint = Verification.checks(lots: lots, prices: history, priceReference: .midpoint, rates: rates)
        #expect(byMidpoint[0].priceStatus(tolerance: 0) == .ok)

        let ranking = Verification.referenceMatches(byClose)
        #expect(ranking.first?.reference == .midpoint)
        #expect(ranking.first?.matches == 1)
        #expect(ranking.first?.total == 1)
    }

    @Test func valeursDifferentesPourUneMemeDate() {
        let date = day(2026, 3, 16)
        let lots = [
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: date, rawQuantity: 80, fmvUSD: dec("162.46"), eurPerUsd: dec("0.8712")), grantID: "1"),
            (facts: LotFacts(id: UUID(), grantDate: nil, vestDate: date, rawQuantity: 70, fmvUSD: dec("162.96"), eurPerUsd: dec("0.8712")), grantID: "2"),
        ]
        let checks = Verification.checks(lots: lots, prices: nil, rates: nil)
        #expect(checks.first?.inconsistentEntries == true)
        #expect(checks.first?.hasGap(priceTolerance: 1, rateTolerance: 1) == true)
    }

    @Test func toleranceEnPourcentage() {
        #expect(Verification.ratio(percent: 0.5) == dec("0.005"))
        #expect(Verification.ratio(percent: 0) == 0)
        #expect(Verification.ratio(percent: -1) == 0)
    }

    @Test func pourcentageSansMoinsZero() {
        #expect(Fmt.percent(dec("-0.00001")) == Fmt.percent(0))
        #expect(!Fmt.percent(dec("-0.00001")).contains("-"))
        #expect(!Fmt.percent(dec("-0.00001")).contains("−"))
    }
}

@Suite("Mode masqué")
struct PrivacyMaskTests {
    @Test func montantsEtQuantitesMasques() {
        #expect(Fmt.eur(dec("12345.67"), masked: true) == "•••• €")
        #expect(Fmt.usdAmount(dec("4.95"), masked: true) == "•••• $")
        #expect(Fmt.qty(dec("29"), masked: true) == "••••")
    }

    @Test func horsModeMasqueLesVraisNombres() {
        #expect(Fmt.eur(dec("12"), masked: false) == Fmt.eurPublic(dec("12")))
        #expect(Fmt.usdAmount(dec("4.95"), masked: false) == Fmt.usd(dec("4.95")))
        #expect(Fmt.qty(dec("29"), masked: false) == "29")
    }

    @Test func parDefautRienNEstMasque() {
        // L'app active le mode au lancement ; sans elle (tests), les nombres restent lisibles.
        #expect(!PrivacyMode.shared.isMasked)
        #expect(Fmt.qty(dec("29")) == "29")
    }
}
