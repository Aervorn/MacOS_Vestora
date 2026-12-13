import SwiftUI

extension HoldingStatus {
    /// Couleur commune à la barre de répartition et aux pastilles de statut des lots.
    var color: Color {
        switch self {
        case .sold: .blue
        case .sellable: .green
        case .holding: .orange
        case .upcoming: Color.secondary.opacity(0.35)
        }
    }
}

extension StatusBreakdown {
    /// Teinte de fond d'un bloc d'attribution : la couleur du statut majoritaire.
    var dominantTint: Color {
        switch dominant {
        case .sold: .blue
        case .sellable: .green
        case .holding: .orange
        case .upcoming, nil: .gray
        }
    }
}

/// Barre horizontale empilée : part des actions vendues, cessibles, en conservation et à venir.
struct StatusBreakdownBar: View {
    let breakdown: StatusBreakdown
    var width: CGFloat = 340

    private var visible: [HoldingStatus] {
        HoldingStatus.allCases.filter { breakdown.quantity($0) > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 1) {
                ForEach(visible) { status in
                    Rectangle()
                        .fill(status.color)
                        .frame(width: max(2, width * fraction(status)))
                        .help("\(status.label) : \(Fmt.qty(breakdown.quantity(status))) actions")
                }
            }
            .frame(width: width, height: 8, alignment: .leading)
            .clipShape(Capsule())

            HStack(spacing: 12) {
                ForEach(visible) { status in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(status.color)
                            .frame(width: 7, height: 7)
                        Text("\(status.label) \(Fmt.share(breakdown.share(status)))")
                    }
                    .help("\(Fmt.qty(breakdown.quantity(status))) actions")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }

    private func fraction(_ status: HoldingStatus) -> CGFloat {
        CGFloat(NSDecimalNumber(decimal: breakdown.share(status)).doubleValue)
    }
}
