import AppKit
import SwiftUI

/// Rôle d'une carte, qui fixe sa teinte : bleue pour une saisie, violette pour un résultat calculé,
/// sarcelle pour des paramètres.
enum CardRole {
    case input
    case result
    case settings

    var tint: Color {
        switch self {
        case .input: .blue
        case .result: .purple
        case .settings: .teal
        }
    }

    var fill: Color { tint.opacity(0.07) }
    var border: Color { tint.opacity(0.28) }
}

/// Cadre titré, sur toute la hauteur de sa ligne de grille.
struct PanelCard<Content: View, Accessory: View>: View {
    let title: String
    let systemImage: String
    /// Teinte légère ajoutée au fond du cadre.
    var fill: Color? = nil
    /// Bordure colorée (sinon celle du système).
    var border: Color? = nil
    let accessory: Accessory
    let content: Content

    init(_ title: String, systemImage: String, fill: Color? = nil, role: CardRole? = nil,
         @ViewBuilder accessory: () -> Accessory,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.fill = fill ?? role?.fill
        self.border = role?.border
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.title3.weight(.semibold))
                Spacer()
                accessory
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor))
            if let fill {
                RoundedRectangle(cornerRadius: 14).fill(fill)
            }
        }
        .overlay {
            if let border {
                RoundedRectangle(cornerRadius: 14).strokeBorder(border)
            } else {
                RoundedRectangle(cornerRadius: 14).strokeBorder(.separator.opacity(0.6))
            }
        }
    }
}

extension PanelCard where Accessory == EmptyView {
    init(_ title: String, systemImage: String, fill: Color? = nil, role: CardRole? = nil,
         @ViewBuilder content: () -> Content) {
        self.init(title, systemImage: systemImage, fill: fill, role: role, accessory: { EmptyView() }, content: content)
    }
}

/// Tuile de chiffre clé, sur fond légèrement teinté.
struct ValueTile: View {
    let title: String
    let value: String
    var caption: String? = nil
    var tint: Color = .accentColor
    var valueColor: Color = .primary
    var emphasized = false
    var minWidth: CGFloat = 160
    /// Version basse : intitulé et montant sur une seule ligne.
    var compact = false

    var body: some View {
        if compact {
            compactBody
        } else {
            regularBody
        }
    }

    private var compactBody: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                // Le montant passe avant l'intitulé : jamais tronqué.
                Text(value)
                    .font(.system(size: emphasized ? 22 : 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minWidth: minWidth, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint.opacity(emphasized ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.25)))
    }

    private var regularBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: emphasized ? 26 : 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(minWidth: minWidth, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint.opacity(emphasized ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.25)))
    }
}
