import Foundation
import Observation

/// Mode masqué : les montants personnels et les nombres d'actions sont remplacés par des points.
///
/// Le cours de l'action, le taux de change, les dates et les pourcentages restent visibles : ils ne disent
/// rien de ton patrimoine. Les vues relisent `Fmt` à chaque changement (suivi par Observation).
///
/// Activé au lancement de l'app et à chaque verrouillage (écran, veille) : après déverrouillage,
/// les montants restent masqués tant que tu ne les affiches pas.
@Observable
final class PrivacyMode: @unchecked Sendable {
    static let shared = PrivacyMode()

    /// Faux par défaut, pour que les tests voient les vrais nombres ; l'app l'active au lancement.
    var isMasked = false

    static let mask = "••••"

    func toggle() {
        isMasked.toggle()
    }
}
