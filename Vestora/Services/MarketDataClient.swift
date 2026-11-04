import Foundation

/// Accès aux services de données de référence.
struct MarketDataClient {
    var session: URLSession = .shared

    enum ClientError: LocalizedError {
        case http(Int, String)

        var errorDescription: String? {
            switch self {
            case let .http(code, service): "\(service) a répondu avec l'erreur HTTP \(code)."
            }
        }
    }

    /// Taux BCE (€ pour 1 $) d'un jour, ou du dernier jour ouvré précédent. Service Frankfurter, sans clé.
    func ecbEurPerUsd(on date: Date) async throws -> (date: Date, eurPerUsd: Decimal) {
        let url = URL(string: "https://api.frankfurter.dev/v1/\(Self.isoDay(date))?base=USD&symbols=EUR")!
        let data = try await get(url, service: "Frankfurter")
        return try ReferenceParsing.frankfurterRate(data)
    }

    /// Taux BCE pour plusieurs jours (un appel par jour distinct).
    func ecbEurPerUsd(on dates: [Date]) async throws -> DailySeries {
        var series = DailySeries()
        let days = Set(dates.map { Calendar.current.startOfDay(for: $0) }).sorted()
        for day in days {
            let result = try await ecbEurPerUsd(on: day)
            // La série est indexée par jour demandé ; pour un jour férié BCE, le taux est celui de la veille ouvrée.
            series.set(result.eurPerUsd, on: day)
        }
        return series
    }

    /// Séances journalières d'une action (ouverture, plus haut, plus bas, clôture), ajustées des splits,
    /// via Twelve Data (clé gratuite requise). Au plus 5 000 séances, les plus récentes.
    func history(symbol: String, from start: Date, to end: Date, apiKey: String) async throws -> PriceHistory {
        var components = URLComponents(string: "https://api.twelvedata.com/time_series")!
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: "1day"),
            URLQueryItem(name: "start_date", value: Self.isoDay(start)),
            URLQueryItem(name: "end_date", value: Self.isoDay(end)),
            URLQueryItem(name: "outputsize", value: "5000"),
            URLQueryItem(name: "adjust", value: "splits"),
            URLQueryItem(name: "apikey", value: apiKey),
        ]
        let data = try await get(components.url!, service: "Twelve Data")
        return try ReferenceParsing.twelveDataHistory(data)
    }

    /// Cours intrajournaliers d'une action : les `outputSize` derniers points à l'intervalle donné (« 5min », « 30min »).
    func intraday(symbol: String, interval: String, outputSize: Int, apiKey: String) async throws -> [PricePoint] {
        var components = URLComponents(string: "https://api.twelvedata.com/time_series")!
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "interval", value: interval),
            URLQueryItem(name: "outputsize", value: String(outputSize)),
            URLQueryItem(name: "timezone", value: "America/New_York"),
            URLQueryItem(name: "apikey", value: apiKey),
        ]
        let data = try await get(components.url!, service: "Twelve Data")
        return try ReferenceParsing.twelveDataIntraday(data)
    }

    /// Dernier cours d'un symbole Twelve Data (« AAPL », « EUR/USD »).
    func quote(symbol: String, apiKey: String) async throws -> LiveQuote {
        var components = URLComponents(string: "https://api.twelvedata.com/quote")!
        components.queryItems = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "apikey", value: apiKey),
        ]
        let data = try await get(components.url!, service: "Twelve Data")
        return try ReferenceParsing.twelveDataQuote(data)
    }

    /// Dernier taux BCE publié (€ pour 1 $), sans clé.
    func latestECBEurPerUsd() async throws -> (date: Date, eurPerUsd: Decimal) {
        let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=USD&symbols=EUR")!
        let data = try await get(url, service: "Frankfurter")
        return try ReferenceParsing.frankfurterRate(data)
    }

    private func get(_ url: URL, service: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            // Twelve Data détaille l'erreur dans le corps : la lecture lève alors une erreur explicite.
            if service == "Twelve Data" {
                _ = try ReferenceParsing.twelveDataHistory(data)
            }
            throw ClientError.http(http.statusCode, service)
        }
        return data
    }

    /// « 2026-03-15 », dans le fuseau local.
    static func isoDay(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
