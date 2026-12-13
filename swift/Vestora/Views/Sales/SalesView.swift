import SwiftData
import SwiftUI

/// Feuilles ouvertes depuis l'écran Ventes.
enum SaleEditor: Identifiable {
    case new
    case edit(Sale)

    var id: String {
        switch self {
        case .new: "new"
        case let .edit(sale): "edit-\(sale.uuid)"
        }
    }
}

struct SalesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]

    @State private var editor: SaleEditor?
    @State private var saleToDelete: Sale?

    var body: some View {
        Group {
            if sales.isEmpty {
                ContentUnavailableView {
                    Label("Aucune vente", systemImage: "arrow.up.right.circle")
                } description: {
                    Text("Enregistre ici les ventes passées chez ton broker, en indiquant les lots vendus.")
                } actions: {
                    Button("Nouvelle vente") { editor = .new }
                }
            } else {
                List {
                    ForEach(sales) { sale in
                        SaleRow(sale: sale, onEdit: { editor = .edit(sale) })
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { editor = .edit(sale) }
                            .contextMenu {
                                Button("Modifier…") { editor = .edit(sale) }
                                Button("Supprimer…", role: .destructive) { saleToDelete = sale }
                            }
                    }
                }
            }
        }
        .navigationTitle("Ventes")
        .toolbar {
            ToolbarItem {
                Button {
                    editor = .new
                } label: {
                    Label("Nouvelle vente", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .sheet(item: $editor) { editor in
            switch editor {
            case .new: SaleForm(sale: nil)
            case let .edit(sale): SaleForm(sale: sale)
            }
        }
        .confirmationDialog(
            "Supprimer cette vente ?",
            isPresented: Binding(get: { saleToDelete != nil }, set: { if !$0 { saleToDelete = nil } }),
            presenting: saleToDelete
        ) { sale in
            Button("Supprimer", role: .destructive) {
                context.delete(sale)
                try? context.save()
            }
        } message: { _ in
            Text("Les actions vendues redeviennent disponibles dans leurs lots.")
        }
    }
}

/// Quantités vendues d'une attribution dans une vente.
private struct GrantPart: Identifiable {
    var id: String
    var label: String
    var quantity: Decimal
    var lotCount: Int
}

private struct SaleRow: View {
    let sale: Sale
    let onEdit: () -> Void

    /// Lignes regroupées par attribution, de la plus ancienne à la plus récente.
    private var parts: [GrantPart] {
        var byGrant: [String: GrantPart] = [:]
        var order: [(Date, String)] = []
        for line in sale.lines {
            guard let lot = line.lot else { continue }
            let grant = lot.grant
            let key = grant.map { "\($0.uuid)" } ?? "sans-attribution"
            if byGrant[key] == nil {
                let label: String
                if let grant {
                    label = grant.grantNumber.isEmpty
                        ? "Attribution du \(Fmt.date(grant.grantDate))"
                        : "Attribution n° \(grant.grantNumber)"
                } else {
                    label = "Sans attribution"
                }
                byGrant[key] = GrantPart(id: key, label: label, quantity: 0, lotCount: 0)
                order.append((grant?.grantDate ?? .distantPast, key))
            }
            byGrant[key]?.quantity += line.rawQuantity
            byGrant[key]?.lotCount += 1
        }
        return order.sorted { $0.0 < $1.0 }.compactMap { byGrant[$0.1] }
    }

    /// « Attribution n° 101234 (2 lots) », ou, si la vente touche plusieurs attributions,
    /// « Attribution n° 101234 : 80 actions (2 lots) · Attribution n° 108876 : 40 actions (1 lot) ».
    private var partsSummary: String {
        let several = parts.count > 1
        return parts.map { part in
            let lots = "\(part.lotCount) \(part.lotCount > 1 ? "lots" : "lot")"
            return several ? "\(part.label) : \(Fmt.qty(part.quantity)) actions (\(lots))" : "\(part.label) (\(lots))"
        }
        .joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Titre, attributions concernées, bouton
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("Vente du \(Fmt.date(sale.saleDate))")
                            .font(.title2.weight(.bold))
                        if !sale.broker.isEmpty {
                            Label(sale.broker, systemImage: "building.2")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                                .help("Broker de la vente")
                        }
                    }
                    if !parts.isEmpty {
                        Text(partsSummary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if sale.isIncomplete {
                    Button(action: onEdit) {
                        Label("Compléter…", systemImage: "square.and.pencil")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                } else {
                    Button(action: onEdit) {
                        Label("Modifier…", systemImage: "square.and.pencil")
                            .labelStyle(.titleAndIcon)
                    }
                }
            }

            // Chiffres en tuiles, le produit brut en grand
            HStack(spacing: 10) {
                SaleTile(title: "Actions vendues", value: Fmt.qty(sale.totalRawQuantity))
                if sale.isIncomplete {
                    Label("Cours et taux de vente à compléter", systemImage: "exclamationmark.triangle")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    SaleTile(title: "Cours de vente", value: Fmt.usd(sale.priceUSD))
                    SaleTile(title: "Taux", value: "\(Fmt.rate(sale.eurPerUsd)) € / $")
                    SaleTile(title: "Produit brut", value: Fmt.eur(sale.grossProceedsEUR), emphasized: true)
                        .help("Produit brut, avant frais et impôts")
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            if sale.feesUSD > 0 || sale.otherFeesEUR > 0 {
                let fees = [
                    sale.feesUSD > 0 ? "\(Fmt.usdAmount(sale.feesUSD)) chez \(sale.broker.isEmpty ? "le broker" : sale.broker)" : nil,
                    sale.otherFeesEUR > 0 ? "\(Fmt.eur(sale.otherFeesEUR)) de change et virement" : nil,
                ].compactMap { $0 }
                Text("Frais : " + fees.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let rate = sale.repatriationEurPerUsd, !sale.isIncomplete {
                let gain = sale.fxGainEUR
                Text("Rapatrié\(sale.repatriationDate.map { " le \(Fmt.date($0))" } ?? "") à \(Fmt.rate(rate)) € / $ : "
                     + "\(gain >= 0 ? "gain" : "perte") de change de \(Fmt.eur(abs(gain)))")
                    .font(.callout)
                    .foregroundStyle(gain >= 0 ? Color.green : Color.red)
            }
            if !sale.note.isEmpty {
                // Guillemets ouvrant et fermant dans le texte, pour qu'ils suivent le retour à la ligne.
                let open = Text(Image(systemName: "quote.opening")).font(.caption).foregroundStyle(.secondary)
                let close = Text(Image(systemName: "quote.closing")).font(.caption).foregroundStyle(.secondary)
                let note = Text(sale.note.trimmingCharacters(in: .whitespacesAndNewlines)).italic().foregroundStyle(.primary)
                Text("\(open) \(note) \(close)")
            }
        }
        .monospacedDigit()
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(0.28)))
        .padding(.vertical, 5)
    }

    /// Orange tant que le cours ou le taux manque, couleur d'accent sinon.
    private var tint: Color { sale.isIncomplete ? .orange : .accentColor }
}

/// Tuile d'un chiffre de la vente. Le produit brut, mis en avant, est plus large, en vert et en grand.
private struct SaleTile: View {
    let title: String
    let value: String
    var emphasized = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(emphasized ? .system(size: 26, weight: .bold, design: .rounded)
                                 : .system(size: 18, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: emphasized ? 230 : 120, maxWidth: emphasized ? .infinity : 220,
               maxHeight: .infinity, alignment: .leading)
        .background {
            if emphasized {
                RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.18))
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06))
            }
        }
        .overlay {
            if emphasized {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.green.opacity(0.45))
            }
        }
    }
}

#Preview {
    SalesView()
        .modelContainer(Persistence.makePreviewContainer())
        .frame(width: 900, height: 500)
}
