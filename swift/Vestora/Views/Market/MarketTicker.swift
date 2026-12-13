import SwiftUI

/// Cours de l'action suivie et taux €/$ du moment, en bas de la barre latérale.
struct MarketTicker: View {
    @Environment(MarketStore.self) private var market

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(market.symbolLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                sessionBadge
            }

            if let quote = market.quote {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.usd(quote.price))
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if let ratio = quote.changeRatio {
                        Text(Fmt.percent(ratio))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(ratio >= 0 ? .green : .red)
                    }
                }
                if let perShare = market.sharePriceEUR {
                    Text("soit \(Fmt.eurPublic(perShare)) par action")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(market.isRefreshing ? "Lecture du cours…" : "Cours indisponible")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let rate = market.rate {
                Text("1 € = \(Fmt.rate(rate.usdPerEur)) $ (\(rate.source.label))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 6) {
                if let error = market.lastError {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help(error)
                }
                Text(updatedLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    Task { await market.refresh() }
                } label: {
                    if market.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("Actualiser", systemImage: "arrow.clockwise")
                            .labelStyle(.titleAndIcon)
                            .font(.caption)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(market.isRefreshing)
            }
        }
        .padding(12)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator.opacity(0.6)))
    }

    private var updatedLabel: String {
        guard let quote = market.quote else {
            return market.lastAttempt.map { "Essai à \(Fmt.moment($0))" } ?? "Pas encore lu"
        }
        return "Cours de \(Fmt.moment(quote.quotedAt))"
    }

    @ViewBuilder
    private var sessionBadge: some View {
        let open: Bool = {
            // L'indication de la source n'est fiable que si la lecture est récente.
            if let quote = market.quote, let flag = quote.isMarketOpen, Date.now.timeIntervalSince(quote.fetchedAt) < 15 * 60 {
                return flag
            }
            return MarketHours.isRegularSession(at: .now)
        }()
        HStack(spacing: 4) {
            Circle()
                .fill(open ? Color.green : Color.secondary)
                .frame(width: 6, height: 6)
            Text(open ? "Séance ouverte" : "Marché fermé")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
