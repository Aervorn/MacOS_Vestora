import SwiftUI

// Trois présentations de la navigation, au choix dans les Réglages (en plus de la barre latérale classique).

/// Barre latérale détachée du bord, translucide, sur un fond légèrement coloré.
struct FloatingSidebarLayout<Detail: View>: View {
    @Binding var selection: SidebarItem?
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SidebarItem.allCases) { item in
                    let selected = (selection ?? .dashboard) == item
                    Button {
                        selection = item
                    } label: {
                        Label(item.title, systemImage: item.icon)
                            .font(.body.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 12)
                MarketTicker()
            }
            .padding(12)
            .frame(width: 236)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.35)))
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)

            NavigationStack {
                detail().modifier(StableTitleBar())
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(12)
        .background(
            LinearGradient(colors: [Color.accentColor.opacity(0.10), Color.purple.opacity(0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}

/// Onglets au centre de la barre de titre, cours et réglages à droite.
struct TabsLayout<Detail: View>: View {
    @Binding var selection: SidebarItem?
    @ViewBuilder let detail: () -> Detail
    @Environment(MarketStore.self) private var market

    private var tabs: [SidebarItem] { SidebarItem.allCases.filter { $0 != .settings } }

    var body: some View {
        NavigationStack {
            detail()
                // L'onglet sélectionné tient lieu de titre : on libère sa place pour les boutons de l'écran.
                .toolbar(removing: .title)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        HStack(spacing: 2) {
                            ForEach(tabs) { item in
                                let selected = (selection ?? .dashboard) == item
                                Button {
                                    selection = item
                                } label: {
                                    Text(item.title)
                                        .font(.callout.weight(selected ? .semibold : .regular))
                                        .lineLimit(1)
                                        .fixedSize()
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear,
                                                    in: Capsule())
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            Divider()
                                .frame(height: 16)
                                .padding(.horizontal, 6)
                            if let quote = market.quote {
                                HStack(spacing: 6) {
                                    Text("\(market.symbolLabel) \(Fmt.usd(quote.price))")
                                    if let ratio = quote.changeRatio {
                                        Text(Fmt.percent(ratio))
                                            .foregroundStyle(ratio >= 0 ? .green : .red)
                                    }
                                }
                                .font(.callout)
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .help("Cours de \(market.stock?.displayName ?? "l'action")")
                            }
                            Button {
                                selection = .settings
                            } label: {
                                Image(systemName: "gearshape")
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 5)
                                    .background((selection ?? .dashboard) == .settings ? Color.accentColor.opacity(0.18) : Color.clear,
                                                in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Réglages")
                        }
                        .fixedSize()
                    }
                }
        }
    }
}

/// Garde toujours une barre d'outils (avec le titre de l'écran), pour que la hauteur de la barre de titre
/// ne change pas entre les écrans qui ont des boutons et ceux qui n'en ont pas.
struct StableTitleBar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbar {
                // Élément invisible : la barre d'outils existe sur tous les écrans, et le titre
                // reste celui du système (sans bulle), comme dans le mode « Barre latérale ».
                ToolbarItem(placement: .navigation) {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }
}

/// Colonne étroite d'icônes, le nom de l'écran au survol.
struct RailLayout<Detail: View>: View {
    @Binding var selection: SidebarItem?
    @ViewBuilder let detail: () -> Detail
    @Environment(MarketStore.self) private var market

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                ForEach(SidebarItem.allCases.filter { $0 != .settings }) { item in
                    railButton(item)
                }
                Spacer()
                if let ratio = market.quote?.changeRatio {
                    Text(Fmt.percent(ratio))
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(ratio >= 0 ? .green : .red)
                        .help(market.quote.map { "\(market.symbolLabel) \(Fmt.usd($0.price))" } ?? "")
                }
                railButton(.settings)
            }
            .padding(.vertical, 14)
            .frame(width: 64)
            .background(.bar)

            Divider()

            NavigationStack {
                detail().modifier(StableTitleBar())
            }
        }
    }

    private func railButton(_ item: SidebarItem) -> some View {
        let selected = (selection ?? .dashboard) == item
        return Button {
            selection = item
        } label: {
            Image(systemName: item.icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .frame(width: 42, height: 42)
                .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .help(item.title)
    }
}
