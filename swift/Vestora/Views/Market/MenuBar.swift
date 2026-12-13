import AppKit
import SwiftData
import SwiftUI

/// Ce qu'affiche la barre de menus.
enum MenuBarContent: String, CaseIterable, Identifiable {
    case price, value, both

    var id: Self { self }

    var label: String {
        switch self {
        case .price: "Cours de l'action"
        case .value: "Valeur des actions détenues"
        case .both: "Cours et valeur"
        }
    }

    static let storageKey = "menubar.content"
    static let visibleKey = "menubar.visible"
}

/// Valeur des actions détenues, au cours et au taux du moment.
private struct OwnedValue {
    var owned: Decimal
    var sellable: Decimal

    @MainActor
    static func compute(grants: [Grant], lines: [SaleLine], actions: [CorporateAction], priceEUR: Decimal?) -> OwnedValue? {
        guard let priceEUR else { return nil }
        let snapshot = PortfolioSnapshot.compute(
            lots: grants.flatMap(\.lots).map(\.facts),
            lines: lines.compactMap(\.facts),
            splits: actions.splitEvents,
            asOf: .now
        )
        return OwnedValue(owned: snapshot.ownedShares * priceEUR, sellable: snapshot.sellableShares * priceEUR)
    }
}

extension MarketStore {
    /// Texte de la barre de menus : texte simple, calculé hors de toute vue
    /// (une vue personnalisée dans l'étiquette de `MenuBarExtra` peut ne pas s'afficher).
    func menuBarTitle(_ content: MenuBarContent) -> String {
        var parts: [String] = []
        if content != .value {
            if let quote {
                var price = "\(symbolLabel) \(Fmt.usd(quote.price))"
                if let ratio = quote.changeRatio {
                    price += " \(ratio >= 0 ? "▲" : "▼")\(Fmt.pct(abs(ratio)))"
                }
                parts.append(price)
            } else {
                parts.append(symbolLabel)
            }
        }
        if content != .price {
            if let ownedShares, let sharePriceEUR {
                parts.append(Fmt.eur(ownedShares * sharePriceEUR))
            } else if content == .value {
                parts.append("Vestora")
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// Fenêtre ouverte depuis la barre de menus.
struct MenuBarPanel: View {
    @Environment(MarketStore.self) private var market
    @Environment(\.openWindow) private var openWindow
    @Environment(AppLock.self) private var lock
    @Query private var grants: [Grant]
    @Query private var lines: [SaleLine]
    @Query private var actions: [CorporateAction]

    var body: some View {
        let value = OwnedValue.compute(grants: grants, lines: lines, actions: actions, priceEUR: market.sharePriceEUR)

        VStack(alignment: .leading, spacing: 12) {
            MarketTicker()

            if lock.isLocked {
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Déverrouiller pour voir tes actions", systemImage: "lock.fill")
                        .labelStyle(.titleAndIcon)
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            } else {
            HStack(spacing: 10) {
                ValueTile(title: "Détenues", value: value.map { Fmt.eur($0.owned) } ?? "—", emphasized: true, minWidth: 100)
                ValueTile(title: "Cessibles", value: value.map { Fmt.eur($0.sellable) } ?? "—", tint: .green, minWidth: 100)
            }
            .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                Button {
                    openWindow(id: VestoraApp.mainWindowID)
                    NSApp.activate()
                } label: {
                    Label("Ouvrir Vestora", systemImage: "macwindow")
                        .labelStyle(.titleAndIcon)
                }
                Spacer()
                Button(role: .destructive) {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quitter", systemImage: "power")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}
