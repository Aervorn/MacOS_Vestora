import Foundation

/// Série de valeurs journalières (taux de change), indexée par jour.
struct DailySeries: Sendable {
    private(set) var values: [Date: Decimal] = [:]

    init(_ entries: [(Date, Decimal)] = [], calendar: Calendar = .current) {
        for (date, value) in entries {
            values[calendar.startOfDay(for: date)] = value
        }
    }

    var isEmpty: Bool { values.isEmpty }

    mutating func set(_ value: Decimal, on date: Date, calendar: Calendar = .current) {
        values[calendar.startOfDay(for: date)] = value
    }

    /// Valeur du jour, ou du premier jour disponible après (week-end, jour férié), dans la limite de `maxLookaheadDays`.
    func value(onOrAfter date: Date, maxLookaheadDays: Int = 7, calendar: Calendar = .current) -> (date: Date, value: Decimal)? {
        var day = calendar.startOfDay(for: date)
        for _ in 0...maxLookaheadDays {
            if let value = values[day] { return (day, value) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
        }
        return nil
    }

    /// Valeur du jour, ou du dernier jour disponible avant (week-end, jour férié), dans la limite de `maxLookbackDays`.
    func value(onOrBefore date: Date, maxLookbackDays: Int = 7, calendar: Calendar = .current) -> (date: Date, value: Decimal)? {
        var day = calendar.startOfDay(for: date)
        for _ in 0...maxLookbackDays {
            if let value = values[day] { return (day, value) }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
            day = previous
        }
        return nil
    }
}

/// Cotation d'une séance.
struct DailyBar: Hashable, Sendable {
    var open: Decimal
    var high: Decimal
    var low: Decimal
    var close: Decimal
}

/// Historique des séances de l'action suivie, indexé par jour.
struct PriceHistory: Sendable {
    private(set) var bars: [Date: DailyBar] = [:]

    init(_ entries: [(Date, DailyBar)] = [], calendar: Calendar = .current) {
        for (date, bar) in entries {
            bars[calendar.startOfDay(for: date)] = bar
        }
    }

    var isEmpty: Bool { bars.isEmpty }

    mutating func set(_ bar: DailyBar, on date: Date, calendar: Calendar = .current) {
        bars[calendar.startOfDay(for: date)] = bar
    }

    /// Séance du jour, ou la première séance qui suit (jour férié).
    func session(onOrAfter date: Date, maxLookaheadDays: Int = 7, calendar: Calendar = .current) -> (date: Date, bar: DailyBar)? {
        var day = calendar.startOfDay(for: date)
        for _ in 0...maxLookaheadDays {
            if let bar = bars[day] { return (day, bar) }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
        }
        return nil
    }

    /// Première séance strictement postérieure à la séance de l'opération (le lendemain de bourse).
    func session(after date: Date, calendar: Calendar = .current) -> (date: Date, bar: DailyBar)? {
        guard let current = session(onOrAfter: date, calendar: calendar),
              let next = calendar.date(byAdding: .day, value: 1, to: current.date) else { return nil }
        return session(onOrAfter: next, calendar: calendar)
    }

    /// Cherche, parmi les séances de J−3 à J+5 (en jours de bourse) autour de l'opération,
    /// celle dont la clôture est égale au cours donné, à `tolerance` près. La plus proche de J l'emporte.
    func closeMatching(
        _ price: Decimal,
        around operationDate: Date,
        tolerance: Decimal,
        offsets: ClosedRange<Int> = -3...5,
        calendar: Calendar = .current
    ) -> (offset: Int, date: Date)? {
        let days = bars.keys.sorted()
        let operation = calendar.startOfDay(for: operationDate)
        guard let index = days.firstIndex(where: { $0 >= operation }) else { return nil }
        let candidates = offsets
            .sorted { abs($0) == abs($1) ? $0 > $1 : abs($0) < abs($1) }
        for offset in candidates {
            let position = index + offset
            guard days.indices.contains(position), let close = bars[days[position]]?.close, close != 0 else { continue }
            if abs((price - close) / close) <= tolerance {
                return (offset, days[position])
            }
        }
        return nil
    }

    /// Parmi les séances de J à J+`maxOffset` (jours de livraison possibles), celle dont la clôture
    /// est la plus proche du cours donné.
    func nearestDeliveryClose(
        to price: Decimal,
        around operationDate: Date,
        maxOffset: Int = 3,
        calendar: Calendar = .current
    ) -> (date: Date, value: Decimal)? {
        let days = bars.keys.sorted()
        let operation = calendar.startOfDay(for: operationDate)
        guard let index = days.firstIndex(where: { $0 >= operation }) else { return nil }
        var best: (date: Date, value: Decimal)?
        for position in index...min(index + maxOffset, days.count - 1) {
            guard let close = bars[days[position]]?.close else { continue }
            if best == nil || abs(close - price) < abs(best!.value - price) {
                best = (days[position], close)
            }
        }
        return best
    }

    /// Dernière séance strictement antérieure au jour donné.
    func session(before date: Date, maxLookbackDays: Int = 7, calendar: Calendar = .current) -> (date: Date, bar: DailyBar)? {
        guard var day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: date)) else { return nil }
        for _ in 0..<maxLookbackDays {
            if let bar = bars[day] { return (day, bar) }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
            day = previous
        }
        return nil
    }
}

/// Valeur de marché qu'un broker peut retenir pour un vesting.
enum PriceReference: String, CaseIterable, Identifiable, Sendable {
    /// Clôture du jour de livraison des actions, entre J et J+3 : c'est la règle constatée chez les brokers.
    /// La référence retenue est la clôture de ces jours la plus proche du cours saisi.
    case delivery
    /// Clôture du jour de l'opération.
    case close
    /// Clôture de la séance précédente.
    case previousClose
    /// Ouverture du jour de l'opération.
    case open
    /// Moyenne du plus haut et du plus bas du jour de l'opération.
    case midpoint
    /// Clôture de la séance suivant l'opération.
    case nextClose

    var id: Self { self }

    var label: String {
        switch self {
        case .delivery: "Clôture de livraison (J à J+3)"
        case .close: "Clôture du jour"
        case .previousClose: "Clôture de la veille"
        case .open: "Ouverture du jour"
        case .midpoint: "Moyenne plus haut / plus bas du jour"
        case .nextClose: "Clôture du lendemain"
        }
    }

    var shortLabel: String {
        switch self {
        case .delivery: "Clôture livraison"
        case .close: "Clôture"
        case .previousClose: "Clôture veille"
        case .open: "Ouverture"
        case .midpoint: "Moy. haut/bas"
        case .nextClose: "Clôture J+1"
        }
    }

    /// Valeur de référence. `enteredPrice` ne sert qu'à la règle de livraison (choix du jour le plus proche).
    func value(
        in history: PriceHistory,
        operationDate: Date,
        enteredPrice: Decimal? = nil,
        calendar: Calendar = .current
    ) -> (date: Date, value: Decimal)? {
        switch self {
        case .delivery:
            guard let enteredPrice else { return nil }
            return history.nearestDeliveryClose(to: enteredPrice, around: operationDate, calendar: calendar)
        case .close:
            return history.session(onOrAfter: operationDate, calendar: calendar).map { ($0.date, $0.bar.close) }
        case .previousClose:
            return history.session(before: operationDate, calendar: calendar).map { ($0.date, $0.bar.close) }
        case .open:
            return history.session(onOrAfter: operationDate, calendar: calendar).map { ($0.date, $0.bar.open) }
        case .midpoint:
            return history.session(onOrAfter: operationDate, calendar: calendar).map { ($0.date, ($0.bar.high + $0.bar.low) / 2) }
        case .nextClose:
            return history.session(after: operationDate, calendar: calendar).map { ($0.date, $0.bar.close) }
        }
    }
}

/// Calendrier des opérations de vesting.
enum MarketCalendar {
    /// Jour où le vesting est réellement traité : la date elle-même en semaine,
    /// le lundi suivant pour un samedi ou un dimanche (constaté sur les relevés du broker).
    /// Les jours fériés américains ne sont pas pris en compte.
    static func operationDate(for vestDate: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: vestDate)
        // weekday : 1 = dimanche, 7 = samedi (calendrier grégorien).
        switch calendar.component(.weekday, from: day) {
        case 7: return calendar.date(byAdding: .day, value: 2, to: day) ?? day
        case 1: return calendar.date(byAdding: .day, value: 1, to: day) ?? day
        default: return day
        }
    }
}

enum ReferenceDataError: LocalizedError {
    case invalidResponse
    case api(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Réponse inattendue du service de données."
        case let .api(message): message
        }
    }
}

/// Lecture des réponses des services de référence.
enum ReferenceParsing {
    /// Frankfurter (taux BCE), une date : `{"base":"USD","date":"2021-06-15","rates":{"EUR":0.82481}}`.
    /// Pour un jour sans publication, le service renvoie le dernier jour ouvré, indiqué dans `date`.
    static func frankfurterRate(_ data: Data) throws -> (date: Date, eurPerUsd: Decimal) {
        struct Response: Decodable {
            let date: String
            let rates: [String: Decimal]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let date = CalendarImporter.parseDate(response.date),
              let rate = response.rates["EUR"] else {
            throw ReferenceDataError.invalidResponse
        }
        return (date, rate)
    }

    /// Twelve Data `time_series` :
    /// `{"values":[{"datetime":"2021-06-15","open":"…","high":"…","low":"…","close":"470.75"}],"status":"ok"}`,
    /// ou en cas d'erreur `{"code":401,"message":"…","status":"error"}`.
    static func twelveDataHistory(_ data: Data) throws -> PriceHistory {
        struct Bar: Decodable {
            let datetime: String
            let open: String
            let high: String
            let low: String
            let close: String
        }
        struct Response: Decodable {
            let status: String?
            let message: String?
            let values: [Bar]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ReferenceDataError.invalidResponse
        }
        if response.status == "error" {
            throw ReferenceDataError.api("Twelve Data : \(response.message ?? "erreur inconnue")")
        }
        let posix = Locale(identifier: "en_US_POSIX")
        var history = PriceHistory()
        for bar in response.values ?? [] {
            guard let date = CalendarImporter.parseDate(String(bar.datetime.prefix(10))),
                  let open = Decimal(string: bar.open, locale: posix),
                  let high = Decimal(string: bar.high, locale: posix),
                  let low = Decimal(string: bar.low, locale: posix),
                  let close = Decimal(string: bar.close, locale: posix) else { continue }
            history.set(DailyBar(open: open, high: high, low: low, close: close), on: date)
        }
        return history
    }
}

/// Comparaison, pour une date de vesting, des valeurs saisies avec les valeurs de référence.
struct VestDateCheck: Identifiable, Sendable {
    var id: Date { date }
    var date: Date
    /// Jour réel de l'opération (lundi pour un vesting un week-end).
    var operationDate: Date
    var lotCount: Int
    var grantIDs: [String]
    var enteredPrice: Decimal?
    var enteredRate: Decimal?
    /// Plusieurs lots de cette date ont des valeurs saisies différentes.
    var inconsistentEntries: Bool
    /// Valeurs de cours possibles, selon la règle du broker.
    var priceCandidates: [PriceReference: Decimal]
    /// Séance (en jours de bourse par rapport à l'opération) dont la clôture est égale au cours saisi.
    var closeMatch: (offset: Int, date: Date)?
    /// Cours de référence retenu pour la comparaison (selon la règle choisie).
    var referencePrice: (date: Date, value: Decimal)?
    var referenceRate: (date: Date, value: Decimal)?

    enum Status: Sendable { case ok, gap, missingReference }

    var priceGap: Decimal? { Verification.relativeGap(enteredPrice, referencePrice?.value) }
    var rateGap: Decimal? { Verification.relativeGap(enteredRate, referenceRate?.value) }

    func priceStatus(tolerance: Decimal) -> Status { Verification.status(priceGap, tolerance: tolerance) }
    func rateStatus(tolerance: Decimal) -> Status { Verification.status(rateGap, tolerance: tolerance) }

    func hasGap(priceTolerance: Decimal, rateTolerance: Decimal) -> Bool {
        inconsistentEntries
            || priceStatus(tolerance: priceTolerance) == .gap
            || rateStatus(tolerance: rateTolerance) == .gap
    }

    /// Références qui correspondent au cours saisi, à `tolerance` près.
    func matchingReferences(tolerance: Decimal) -> [PriceReference] {
        guard let entered = enteredPrice else { return [] }
        return PriceReference.allCases.filter { reference in
            guard let gap = Verification.relativeGap(entered, priceCandidates[reference]) else { return false }
            return abs(gap) <= tolerance
        }
    }
}

enum Verification {
    /// Tolérances par défaut : 0,5 % sur le cours, 0,2 % sur le taux.
    static let defaultPriceTolerancePercent = 0.5
    static let defaultRateTolerancePercent = 0.2
    /// Écart sous lequel une référence est considérée comme « la » valeur du broker : 0,05 %.
    static let matchTolerance = Decimal(string: "0.0005")!

    /// Pourcentage (0,5) vers ratio (0,005).
    static func ratio(percent: Double) -> Decimal {
        (Decimal(string: String(format: "%.4f", max(0, percent)), locale: Locale(identifier: "en_US_POSIX")) ?? 0) / 100
    }

    static func relativeGap(_ entered: Decimal?, _ reference: Decimal?) -> Decimal? {
        guard let entered, let reference, reference != 0 else { return nil }
        return (entered - reference) / reference
    }

    static func status(_ gap: Decimal?, tolerance: Decimal) -> VestDateCheck.Status {
        guard let gap else { return .missingReference }
        return abs(gap) <= tolerance ? .ok : .gap
    }

    /// Regroupe les lots par date de vesting (seuls les lots déjà valorisés sont vérifiés).
    static func checks(
        lots: [(facts: LotFacts, grantID: String)],
        prices: PriceHistory?,
        priceReference: PriceReference = .delivery,
        rates: DailySeries?,
        calendar: Calendar = .current
    ) -> [VestDateCheck] {
        let valued = lots.filter { $0.facts.fmvUSD != nil || $0.facts.eurPerUsd != nil }
        let byDay = Dictionary(grouping: valued) { calendar.startOfDay(for: $0.facts.vestDate) }
        return byDay.map { day, group in
            let enteredPrices = Set(group.compactMap { $0.facts.fmvUSD })
            let enteredRates = Set(group.compactMap { $0.facts.eurPerUsd })
            let operation = MarketCalendar.operationDate(for: day, calendar: calendar)
            var candidates: [PriceReference: Decimal] = [:]
            var closeMatch: (offset: Int, date: Date)?
            let enteredPrice = enteredPrices.count == 1 ? enteredPrices.first : nil
            if let prices {
                for reference in PriceReference.allCases {
                    candidates[reference] = reference.value(
                        in: prices, operationDate: operation, enteredPrice: enteredPrice, calendar: calendar
                    )?.value
                }
                if let enteredPrice {
                    closeMatch = prices.closeMatching(
                        enteredPrice, around: operation, tolerance: matchTolerance, calendar: calendar
                    )
                }
            }
            return VestDateCheck(
                date: day,
                operationDate: operation,
                lotCount: group.count,
                grantIDs: Array(Set(group.map { $0.grantID }.filter { !$0.isEmpty })).sorted(),
                enteredPrice: enteredPrice,
                enteredRate: enteredRates.count == 1 ? enteredRates.first : nil,
                inconsistentEntries: enteredPrices.count > 1 || enteredRates.count > 1,
                priceCandidates: candidates,
                closeMatch: closeMatch,
                referencePrice: prices.flatMap {
                    priceReference.value(in: $0, operationDate: operation, enteredPrice: enteredPrice, calendar: calendar)
                },
                referenceRate: rates?.value(onOrBefore: operation, calendar: calendar)
            )
        }
        .sorted { $0.date < $1.date }
    }

    /// Répartition des dates selon la séance dont la clôture égale le cours saisi
    /// (`nil` : aucune clôture identique de J−3 à J+5), de la plus fréquente à la moins fréquente.
    static func closeOffsetSummary(_ checks: [VestDateCheck]) -> [(offset: Int?, count: Int)] {
        let comparable = checks.filter { $0.enteredPrice != nil && !$0.priceCandidates.isEmpty }
        let grouped = Dictionary(grouping: comparable) { $0.closeMatch?.offset }
        return grouped
            .map { (offset: $0.key, count: $0.value.count) }
            .sorted { $0.count == $1.count ? ($0.offset ?? 99) < ($1.offset ?? 99) : $0.count > $1.count }
    }

    /// « J », « J+1 », « J−2 ».
    static func offsetLabel(_ offset: Int) -> String {
        offset == 0 ? "J" : offset > 0 ? "J+\(offset)" : "J−\(-offset)"
    }

    /// Pour chaque référence, nombre de dates où elle correspond au cours saisi (à 0,05 % près),
    /// de la plus fréquente à la moins fréquente. Permet de reconnaître la règle du broker.
    static func referenceMatches(_ checks: [VestDateCheck]) -> [(reference: PriceReference, matches: Int, total: Int)] {
        let comparable = checks.filter { $0.enteredPrice != nil && !$0.priceCandidates.isEmpty }
        return PriceReference.allCases
            .map { reference -> (reference: PriceReference, matches: Int, total: Int) in
                let matches = comparable.filter { $0.matchingReferences(tolerance: matchTolerance).contains(reference) }.count
                return (reference: reference, matches: matches, total: comparable.count)
            }
            .sorted { $0.matches > $1.matches }
    }
}
