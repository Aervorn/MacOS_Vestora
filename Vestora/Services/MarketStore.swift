import Foundation
import Observation

/// Cours de l'action suivie et taux €/$ du moment, rafraîchis automatiquement tant que l'app est ouverte.
///
/// Consommation Twelve Data : 2 crédits par actualisation (action + EUR/USD). Avec l'intervalle par défaut
/// (5 min en séance, 60 min hors séance), on reste autour de 200 crédits par jour, sous la limite gratuite de 800.
@MainActor
@Observable
final class MarketStore {
    /// Action suivie (Réglages, ou Apple en démonstration) ; `nil` tant qu'aucune n'est choisie.
    private(set) var stock: TrackedStock? {
        didSet { TrackedStock.active = stock }
    }
    /// Mode démonstration : l'action de la démo remplace celle des réglages, sans les modifier.
    private(set) var isDemo = false
    private(set) var quote: LiveQuote?
    private(set) var rate: LiveRate?
    private(set) var lastError: String?
    private(set) var isRefreshing = false
    private(set) var lastAttempt: Date?

    /// Actions détenues, tenues à jour par la fenêtre principale (pour la barre de menus).
    var ownedShares: Decimal?

    /// Clôtures de l'action sur 19 ans au plus, lues une fois par jour (1 crédit Twelve Data).
    private(set) var history: [PricePoint] = []
    private(set) var historyFetchedAt: Date?
    private(set) var historyError: String?

    /// Cours intrajournaliers (1 jour, 1 semaine), lus à la demande et gardés en mémoire.
    private(set) var intraday: [ChartRange: [PricePoint]] = [:]
    private(set) var intradayError: String?
    @ObservationIgnored private var intradayFetchedAt: [ChartRange: Date] = [:]

    nonisolated static let intervalKey = "market.refreshMinutes"
    nonisolated static let defaultInterval = 5
    private nonisolated static let cacheKey = "market.cache"

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var restoreObserver: NSObjectProtocol?

    private struct Cache: Codable {
        /// Symbole des cours en cache : un cache d'une autre action est ignoré.
        var symbol: String?
        var quote: LiveQuote?
        var rate: LiveRate?
        /// Historique complet (les anciens caches sur 5 ans, nommés autrement, sont ignorés).
        var fullHistory: [PricePoint]?
        var fullHistoryFetchedAt: Date?
    }

    init() {
        stock = TrackedStock.stored
        TrackedStock.active = stock
        // Après la restauration d'une sauvegarde, l'action suivie peut avoir changé.
        restoreObserver = NotificationCenter.default.addObserver(
            forName: TrackedStock.didRestoreNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let restored = TrackedStock.stored
                if restored != self.stock {
                    self.stock = nil // force la relecture dans setStock
                    self.setStock(restored)
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            rate = cache.rate
            if let stock, cache.symbol == stock.symbol {
                quote = cache.quote
                history = cache.fullHistory ?? []
                historyFetchedAt = cache.fullHistoryFetchedAt
            }
        }
    }

    /// Symbole affiché (« AAPL »), ou « Action » tant qu'aucune n'est choisie.
    var symbolLabel: String { stock?.symbol ?? "Action" }

    /// Change d'action suivie : les cours de l'ancienne sont oubliés, ceux de la nouvelle lus aussitôt.
    func setStock(_ newStock: TrackedStock?) {
        // En démonstration, le réglage est enregistré mais l'action de la démo reste affichée.
        if isDemo {
            TrackedStock.stored = newStock
            return
        }
        guard newStock != stock else { return }
        TrackedStock.stored = newStock
        apply(newStock)
    }

    /// Entre dans le mode démonstration (action de la démo) ou en sort (action des réglages).
    func setDemo(_ demo: TrackedStock?) {
        isDemo = demo != nil
        apply(demo ?? TrackedStock.stored)
    }

    private func apply(_ newStock: TrackedStock?) {
        guard newStock != stock else { return }
        let sameSymbol = newStock?.symbol == stock?.symbol
        stock = newStock
        // Seul le nom change : les cours restent valables.
        guard !sameSymbol else { return }
        quote = nil
        history = []
        historyFetchedAt = nil
        historyError = nil
        intraday = [:]
        intradayFetchedAt = [:]
        saveCache()
        Task {
            await refresh()
            await refreshHistory()
        }
    }

    /// Valeur d'une action en €, au cours et au taux du moment.
    var sharePriceEUR: Decimal? {
        guard let quote, let rate, rate.eurPerUsd > 0 else { return nil }
        return quote.price * rate.eurPerUsd
    }

    /// Clé Twelve Data présente, d'après la dernière lecture du trousseau (pas de lecture à chaque affichage).
    private(set) var hasAPIKey = false

    /// Minutes entre deux actualisations pendant la séance de New York.
    var sessionInterval: Int {
        let stored = UserDefaults.standard.integer(forKey: Self.intervalKey)
        return stored > 0 ? stored : Self.defaultInterval
    }

    /// Lance l'actualisation automatique (une fois par minute, on vérifie si une lecture est due).
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.isDue(at: .now) {
                    await self.refresh()
                }
                if self.isHistoryDue(at: .now) {
                    await self.refreshHistory()
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func isDue(at now: Date) -> Bool {
        guard let last = lastAttempt else { return true }
        let minutes = MarketHours.isRegularSession(at: now) ? sessionInterval : 60
        return now.timeIntervalSince(last) >= Double(minutes * 60)
    }

    private func isHistoryDue(at now: Date) -> Bool {
        guard let last = historyFetchedAt else { return true }
        return !Calendar.current.isDate(last, inSameDayAs: now)
    }

    /// Lit les cours intrajournaliers d'une période, s'ils manquent ou datent
    /// (intervalle d'actualisation en séance, une heure sinon).
    func loadIntraday(_ range: ChartRange) async {
        guard let request = range.intradayRequest else { return }
        let now = Date.now
        if let last = intradayFetchedAt[range] {
            let minutes = MarketHours.isRegularSession(at: now) ? sessionInterval : 60
            if now.timeIntervalSince(last) < Double(minutes * 60) { return }
        }
        guard let stock, let key = Keychain.read(Keychain.Account.twelveData) else { return }
        intradayFetchedAt[range] = now
        do {
            intraday[range] = try await MarketDataClient().intraday(
                symbol: stock.symbol, interval: request.interval, outputSize: request.outputSize, apiKey: key
            )
            intradayError = nil
        } catch {
            intradayError = error.localizedDescription
        }
    }

    /// Lit les clôtures des 19 dernières années (le graphique filtre ensuite la période).
    func refreshHistory() async {
        guard let stock, let key = Keychain.read(Keychain.Account.twelveData) else { return }
        let end = Date.now
        do {
            let fetched = try await MarketDataClient().history(
                symbol: stock.symbol, from: HistoryWindow.start(before: end), to: end, apiKey: key
            )
            history = fetched.closes
            historyFetchedAt = end
            historyError = nil
            saveCache()
        } catch {
            historyError = error.localizedDescription
            historyFetchedAt = end
        }
    }

    /// Lit le cours de l'action et le taux €/$. Sans clé Twelve Data, seul le taux BCE est lu.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastAttempt = .now
        defer { isRefreshing = false }

        let client = MarketDataClient()
        var errors: [String] = []
        var liveRateRead = false

        let apiKey = Keychain.read(Keychain.Account.twelveData)
        hasAPIKey = apiKey != nil
        if let key = apiKey {
            if let stock {
                do {
                    quote = try await client.quote(symbol: stock.symbol, apiKey: key)
                } catch {
                    errors.append("Cours \(stock.symbol) : \(error.localizedDescription)")
                }
            } else {
                errors.append("Choisis l'action suivie dans les Réglages.")
            }
            do {
                let quote = try await client.quote(symbol: "EUR/USD", apiKey: key)
                rate = LiveRate(eurPerUsd: 1 / quote.price, source: .twelveData,
                                quotedAt: quote.quotedAt, fetchedAt: quote.fetchedAt)
                liveRateRead = true
            } catch {
                errors.append("Taux €/$ en direct : \(error.localizedDescription)")
            }
        } else {
            errors.append("Pas de clé Twelve Data : ajoute-la dans les Réglages pour suivre le cours de l'action.")
        }

        // Sans taux en direct, on prend le dernier taux BCE publié.
        if !liveRateRead {
            do {
                let ecb = try await client.latestECBEurPerUsd()
                rate = LiveRate(eurPerUsd: ecb.eurPerUsd, source: .ecb, quotedAt: ecb.date, fetchedAt: .now)
            } catch {
                errors.append("Taux BCE : \(error.localizedDescription)")
            }
        }

        lastError = errors.isEmpty ? nil : errors.joined(separator: "\n")
        saveCache()
    }

    private func saveCache() {
        // Les cours de l'action de démonstration ne remplacent pas ceux de la vraie action.
        guard !isDemo else { return }
        let cache = Cache(symbol: stock?.symbol, quote: quote, rate: rate,
                          fullHistory: history, fullHistoryFetchedAt: historyFetchedAt)
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
    }
}
