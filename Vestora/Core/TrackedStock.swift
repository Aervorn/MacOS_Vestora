import Foundation

/// Action suivie par l'app : celle des RSU, cotée en dollars sur une place américaine.
struct TrackedStock: Codable, Equatable, Sendable {
    /// Symbole boursier, tel que Twelve Data et Yahoo Finance le connaissent (« AAPL »).
    var symbol: String
    /// Nom de la société, pour les titres et la recherche d'actualités (« Apple »).
    var name: String

    init(symbol: String, name: String) {
        self.symbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nom affiché : le nom de la société, ou le symbole s'il n'est pas renseigné.
    var displayName: String { name.isEmpty ? symbol : name }

    /// Un symbole Twelve Data : lettres, chiffres, point ou tiret (« BRK.B »).
    static func isValidSymbol(_ text: String) -> Bool {
        let symbol = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...12).contains(symbol.count) else { return false }
        return symbol.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }
    }

    // MARK: - Réglage

    /// Envoyée quand les réglages sont réécrits (restauration d'une sauvegarde).
    static let didRestoreNotification = Notification.Name("TrackedStock.didRestore")

    /// Action affichée en ce moment : celle des réglages, ou celle de la démonstration.
    /// Tenue à jour par `MarketStore` ; lue par les actualités et la vérification des cours.
    static var active: TrackedStock?

    static let symbolKey = "stock.symbol"
    static let nameKey = "stock.name"

    /// Action enregistrée dans les réglages, ou `nil` tant qu'aucune n'a été choisie.
    static var stored: TrackedStock? {
        get {
            let defaults = UserDefaults.standard
            guard let symbol = defaults.string(forKey: symbolKey), isValidSymbol(symbol) else { return nil }
            return TrackedStock(symbol: symbol, name: defaults.string(forKey: nameKey) ?? "")
        }
        set {
            let defaults = UserDefaults.standard
            if let newValue {
                defaults.set(newValue.symbol, forKey: symbolKey)
                defaults.set(newValue.name, forKey: nameKey)
            } else {
                defaults.removeObject(forKey: symbolKey)
                defaults.removeObject(forKey: nameKey)
            }
        }
    }
}
