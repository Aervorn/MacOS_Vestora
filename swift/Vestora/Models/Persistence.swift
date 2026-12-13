import Foundation
import SwiftData

/// Création du stockage et données par défaut.
enum Persistence {
    static let schema = Schema([
        Grant.self,
        VestLot.self,
        Sale.self,
        SaleLine.self,
        CorporateAction.self,
        TaxYearProfile.self,
        TaxYearParameters.self,
    ])

    /// Dossier des données : ~/Library/Application Support/Vestora.
    /// Un chemin dédié est indispensable hors bac à sable : sinon SwiftData utilise
    /// « default.store », partagé avec les autres apps non sandboxées.
    static var storeDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Vestora", directoryHint: .isDirectory)
    }

    static func makeContainer() -> ModelContainer {
        do {
            try FileManager.default.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
            let configuration = ModelConfiguration(
                "Vestora",
                schema: schema,
                url: storeDirectory.appending(path: "Vestora.store")
            )
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Impossible d'ouvrir la base Vestora : \(error)")
        }
    }

    /// Conteneur en mémoire, pour les aperçus SwiftUI.
    static func makePreviewContainer() -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [configuration])
    }
}
