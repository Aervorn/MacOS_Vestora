import Foundation
import Observation

/// Actualités sur l'action suivie, lues dans des flux publics (Yahoo Finance, Google Actualités).
@MainActor
@Observable
final class NewsStore {
    private(set) var items: [NewsItem] = []
    private(set) var isLoading = false
    private(set) var lastUpdate: Date?
    private(set) var errors: [String] = []
    /// Action des articles affichés : en changer relance la lecture.
    private(set) var stock: TrackedStock?

    /// Les flux sont relus au plus toutes les 30 minutes, sauf actualisation demandée.
    func refreshIfNeeded() async {
        if let lastUpdate, stock == TrackedStock.active, Date.now.timeIntervalSince(lastUpdate) < 30 * 60 { return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        guard let current = TrackedStock.active else {
            items = []
            errors = ["Choisis l'action suivie dans les Réglages pour voir ses actualités."]
            stock = nil
            return
        }
        if current != stock { items = [] }
        stock = current
        isLoading = true
        defer { isLoading = false }

        var lists: [[NewsItem]] = []
        var failures: [String] = []
        await withTaskGroup(of: (NewsSource, Result<[NewsItem], Error>).self) { group in
            for source in NewsSource.all(for: current) {
                group.addTask {
                    do {
                        var request = URLRequest(url: source.url)
                        request.timeoutInterval = 20
                        request.setValue("Mozilla/5.0 (Macintosh) Vestora", forHTTPHeaderField: "User-Agent")
                        let (data, _) = try await URLSession.shared.data(for: request)
                        return (source, .success(RSSParser.parse(data, language: source.language, defaultSource: source.name)))
                    } catch {
                        return (source, .failure(error))
                    }
                }
            }
            for await (source, result) in group {
                switch result {
                case let .success(list): lists.append(list)
                case let .failure(error): failures.append("\(source.name) (\(source.language.rawValue)) : \(error.localizedDescription)")
                }
            }
        }
        // On garde tout ; le filtre des sources payantes s'applique à l'affichage.
        items = NewsMerge.merge(lists, hidePaywalled: false)
        errors = failures
        lastUpdate = .now
    }
}
