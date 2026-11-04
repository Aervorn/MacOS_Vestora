import SwiftUI

/// Formats de saisie des nombres décimaux (virgule en français).
enum InputFormat {
    static let decimal = Decimal.FormatStyle.number.precision(.fractionLength(0...6))
}

/// Feuille modale standard : titre, formulaire, boutons Annuler et Enregistrer.
///
/// En mode masqué, une fiche `sensitive` (montants, quantités) n'affiche pas son contenu :
/// il faut afficher les montants pour la modifier.
struct FormSheet<Content: View>: View {
    let title: String
    let canSave: Bool
    let sensitive: Bool
    let onSave: () -> Void
    let content: Content

    @Environment(\.dismiss) private var dismiss

    init(title: String, canSave: Bool, sensitive: Bool = true, onSave: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.canSave = canSave
        self.sensitive = sensitive
        self.onSave = onSave
        self.content = content()
    }

    private var isHidden: Bool { sensitive && PrivacyMode.shared.isMasked }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.headline)
                .padding(.top, 16)
            if isHidden {
                ContentUnavailableView {
                    Label("Montants masqués", systemImage: "eye.slash")
                } description: {
                    Text("Affiche les montants pour consulter ou modifier cette fiche.")
                } actions: {
                    Button("Afficher les montants") { PrivacyMode.shared.isMasked = false }
                }
                .frame(minHeight: 220)
            } else {
                Form {
                    content
                }
                .formStyle(.grouped)
            }
            Divider()
            HStack {
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    onSave()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave || isHidden)
            }
            .padding(16)
        }
        .frame(minWidth: 480)
    }
}

/// Champ numérique facultatif, aligné à droite, avec son unité.
///
/// En mode masqué, un champ `sensitive` affiche des points au lieu de sa valeur. Par défaut,
/// sont sensibles les montants en euros et les nombres d'actions ; un cours ou un taux ne l'est pas.
struct DecimalField: View {
    let label: String
    @Binding var value: Decimal?
    var unit: String? = nil
    var prompt: String? = nil
    var sensitive: Bool? = nil

    private var isMasked: Bool {
        PrivacyMode.shared.isMasked && (sensitive ?? (unit == "€" || unit == "actions"))
    }

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                TextField(label, value: $value, format: InputFormat.decimal, prompt: prompt.map { Text($0) })
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .privacyMasked(isMasked)
                    .frame(maxWidth: 160)
                if let unit {
                    Text(unit)
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .leading)
                }
            }
        }
    }
}

extension View {
    /// En mode masqué, remplace un champ de saisie par des points (et le rend inactif).
    func privacyMasked() -> some View {
        privacyMasked(PrivacyMode.shared.isMasked)
    }

    @ViewBuilder
    func privacyMasked(_ masked: Bool) -> some View {
        if masked {
            hidden()
                .disabled(true)
                .overlay(alignment: .trailing) {
                    Text(PrivacyMode.mask)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Montant masqué")
                }
        } else {
            self
        }
    }
}
