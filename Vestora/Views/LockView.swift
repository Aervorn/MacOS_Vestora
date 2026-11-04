import SwiftUI

/// Écran affiché tant que l'app est verrouillée.
struct LockView: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(.tint)
            Text("Vestora est verrouillée")
                .font(.title.weight(.semibold))
            Text("Tes données restent masquées jusqu'au déverrouillage.")
                .foregroundStyle(.secondary)
            Button {
                Task { await lock.unlock() }
            } label: {
                Label("Déverrouiller avec Touch ID", systemImage: "touchid")
                    .labelStyle(.titleAndIcon)
                    .font(.title3)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(lock.isAuthenticating)
            if let error = lock.lastError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task { await lock.unlock() }
    }
}
