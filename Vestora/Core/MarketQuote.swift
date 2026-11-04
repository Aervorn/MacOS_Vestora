import Foundation

/// Dernier cours connu d'un instrument.
struct LiveQuote: Codable, Equatable, Sendable {
    /// Dernier prix (action : $ par action ; EUR/USD : $ pour 1 €).
    var price: Decimal
    /// Clôture de la séance précédente.
    var previousClose: Decimal?
    /// Heure du dernier cours, selon la source.
    var quotedAt: Date
    /// Marché ouvert au moment de la lecture, selon la source.
    var isMarketOpen: Bool?
    /// Heure de la lecture par l'app.
    var fetchedAt: Date

    var change: Decimal? { previousClose.map { price - $0 } }

    /// Variation sur la séance précédente, entre −1 et 1.
    var changeRatio: Decimal? {
        guard let previousClose, previousClose > 0 else { return nil }
        return (price - previousClose) / previousClose
    }
}

/// Taux de change utilisé pour valoriser les actions.
struct LiveRate: Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case twelveData
        case ecb

        var label: String {
            switch self {
            case .twelveData: "Twelve Data"
            case .ecb: "BCE"
            }
        }
    }

    /// Nombre d'euros pour 1 $.
    var eurPerUsd: Decimal
    var source: Source
    var quotedAt: Date
    var fetchedAt: Date

    /// Nombre de dollars pour 1 €, comme on l'affiche d'habitude.
    var usdPerEur: Decimal { eurPerUsd > 0 ? 1 / eurPerUsd : 0 }
}

/// Valeur en € d'une répartition d'actions, au cours et au taux du moment.
struct HoldingValue: Equatable, Sendable {
    var sellable: Decimal = 0
    var holding: Decimal = 0
    var upcoming: Decimal = 0

    /// Actions acquises et non vendues (cessibles + en conservation).
    var owned: Decimal { sellable + holding }

    init(breakdown: StatusBreakdown, priceUSD: Decimal, eurPerUsd: Decimal) {
        let perShare = priceUSD * eurPerUsd
        sellable = breakdown.sellable * perShare
        holding = breakdown.holding * perShare
        upcoming = breakdown.upcoming * perShare
    }
}

/// Horaires de la Bourse de New York (hors jours fériés).
enum MarketHours {
    static let timeZone = TimeZone(identifier: "America/New_York")!

    /// Séance normale : du lundi au vendredi, de 9 h 30 à 16 h, heure de New York.
    static func isRegularSession(at date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = c.weekday, (2...6).contains(weekday),
              let hour = c.hour, let minute = c.minute else { return false }
        let minutes = hour * 60 + minute
        return minutes >= 9 * 60 + 30 && minutes < 16 * 60
    }

    /// Ouverture (9 h 30) et clôture (16 h) de la séance du jour, heure de New York, en instants absolus.
    /// Affichés dans un autre fuseau, ils suivent les changements d'heure des deux pays,
    /// y compris les semaines où ils ne tombent pas à la même date (écart de 5 h au lieu de 6 h avec Paris).
    static func regularSession(on date: Date) -> (open: Date, close: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        func at(_ hour: Int, _ minute: Int) -> Date {
            var components = day
            components.hour = hour
            components.minute = minute
            return calendar.date(from: components)!
        }
        return (at(9, 30), at(16, 0))
    }
}

extension ReferenceParsing {
    /// Twelve Data `quote` :
    /// `{"symbol":"AAPL","close":"345.12","previous_close":"340.00","timestamp":1762180200,
    ///   "last_quote_at":1762200000,"is_market_open":true,…}`, ou `{"code":401,"message":"…","status":"error"}`.
    static func twelveDataQuote(_ data: Data, fetchedAt: Date = .now) throws -> LiveQuote {
        struct Response: Decodable {
            let status: String?
            let message: String?
            let close: String?
            let previous_close: String?
            let timestamp: Double?
            let last_quote_at: Double?
            let is_market_open: Bool?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ReferenceDataError.invalidResponse
        }
        if response.status == "error" {
            throw ReferenceDataError.api("Twelve Data : \(response.message ?? "erreur inconnue")")
        }
        let posix = Locale(identifier: "en_US_POSIX")
        guard let closeText = response.close, let price = Decimal(string: closeText, locale: posix), price > 0 else {
            throw ReferenceDataError.invalidResponse
        }
        let previous = response.previous_close.flatMap { Decimal(string: $0, locale: posix) }
        let seconds = response.last_quote_at ?? response.timestamp
        return LiveQuote(
            price: price,
            previousClose: previous,
            quotedAt: seconds.map { Date(timeIntervalSince1970: $0) } ?? fetchedAt,
            isMarketOpen: response.is_market_open,
            fetchedAt: fetchedAt
        )
    }
}

/// Clôture d'une séance, pour le graphique du cours.
struct PricePoint: Codable, Hashable, Sendable, Identifiable {
    var date: Date
    var close: Decimal
    var id: Date { date }
}

/// Période affichée par le graphique du cours.
enum ChartRange: String, CaseIterable, Identifiable, Codable, Sendable {
    case oneDay, oneWeek, oneMonth, threeMonths, sixMonths
    case oneYear, twoYears, threeYears, fourYears, fiveYears, tenYears, all

    var id: Self { self }

    var label: String {
        switch self {
        case .oneDay: "1 j"
        case .oneWeek: "1 sem."
        case .oneMonth: "1 mois"
        case .threeMonths: "3 mois"
        case .sixMonths: "6 mois"
        case .oneYear: "1 an"
        case .twoYears: "2 ans"
        case .threeYears: "3 ans"
        case .fourYears: "4 ans"
        case .fiveYears: "5 ans"
        case .tenYears: "10 ans"
        case .all: "Tout"
        }
    }

    /// Cours intrajournaliers (1 jour, 1 semaine) plutôt que les clôtures.
    var isIntraday: Bool { self == .oneDay || self == .oneWeek }

    /// Intervalle et nombre de points Twelve Data pour les périodes intrajournalières.
    var intradayRequest: (interval: String, outputSize: Int)? {
        switch self {
        case .oneDay: ("5min", 78)      // une séance de 6 h 30
        case .oneWeek: ("30min", 65)    // cinq séances
        default: nil
        }
    }

    private var months: Int? {
        switch self {
        case .oneMonth: 1
        case .threeMonths: 3
        case .sixMonths: 6
        case .oneYear: 12
        case .twoYears: 24
        case .threeYears: 36
        case .fourYears: 48
        case .fiveYears: 60
        case .tenYears: 120
        default: nil
        }
    }

    /// Début de la période pour les clôtures journalières (tout l'historique : aucune limite).
    func startDate(from end: Date, calendar: Calendar = .current) -> Date {
        guard let months else { return .distantPast }
        return calendar.date(byAdding: .month, value: -months, to: end) ?? end
    }
}

/// Début de l'historique demandé : 19 ans, soit moins des 5 000 séances que Twelve Data rend au plus.
enum HistoryWindow {
    static func start(before end: Date) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: .year, value: -19, to: end) ?? end
    }
}

extension ReferenceParsing {
    /// Twelve Data `time_series` intrajournalier : `"datetime":"2026-11-03 15:30:00"`, à l'heure de New York.
    static func twelveDataIntraday(_ data: Data) throws -> [PricePoint] {
        struct Bar: Decodable {
            let datetime: String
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
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = MarketHours.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let posix = Locale(identifier: "en_US_POSIX")
        return (response.values ?? []).compactMap { bar in
            guard let date = formatter.date(from: bar.datetime),
                  let close = Decimal(string: bar.close, locale: posix) else { return nil }
            return PricePoint(date: date, close: close)
        }
        .sorted { $0.date < $1.date }
    }
}

extension PriceHistory {
    /// Clôtures dans l'ordre chronologique.
    var closes: [PricePoint] {
        bars.map { PricePoint(date: $0.key, close: $0.value.close) }.sorted { $0.date < $1.date }
    }
}
