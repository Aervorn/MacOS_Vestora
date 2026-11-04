import AppKit
import Foundation
import LocalAuthentication
import Observation

/// Verrouillage de l'app : Touch ID (ou mot de passe de la session) au lancement,
/// puis de nouveau quand l'écran se verrouille ou que le Mac se met en veille.
@MainActor
@Observable
final class AppLock {
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    private(set) var lastError: String?

    @ObservationIgnored private var enabled: () -> Bool
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(enabled: @escaping () -> Bool) {
        self.enabled = enabled
        isLocked = enabled()
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        })
    }

    /// Écran verrouillé ou mise en veille : les montants sont masqués, que le verrouillage
    /// par Touch ID soit activé ou non ; ils le restent après le déverrouillage.
    func lock() {
        PrivacyMode.shared.isMasked = true
        guard enabled() else { return }
        isLocked = true
    }

    /// Désactivation du réglage : déverrouille aussitôt.
    func disable() {
        isLocked = false
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        lastError = nil
        let context = LAContext()
        context.localizedCancelTitle = "Annuler"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Pas de Touch ID ni de mot de passe disponible : on ne bloque pas l'accès à tes données.
            lastError = error?.localizedDescription
            isLocked = false
            return
        }
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                localizedReason: "déverrouiller Vestora") {
                isLocked = false
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}
