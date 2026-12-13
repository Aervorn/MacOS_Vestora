import SwiftData
import SwiftUI

/// Aperçu puis application d'un fichier de cours de vesting à tous les lots de chaque date.
struct VestPriceImportView: View {
    let result: VestPriceImporter.Result

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \VestLot.vestDate) private var lots: [VestLot]

    @State private var updatedLots: Int?

    private struct Row: Identifiable {
        var id: Date { price.date }
        var price: VestPrice
        var lots: [VestLot]
        /// Cours actuellement saisis pour cette date (plusieurs si les lots divergent).
        var current: [Decimal]
        var changes: Int
    }

    private var rows: [Row] {
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: lots) { calendar.startOfDay(for: $0.vestDate) }
        return result.prices.map { price in
            let matching = byDay[price.date] ?? []
            let current = Array(Set(matching.compactMap(\.fmvUSD))).sorted()
            let changes = matching.filter { $0.fmvUSD != price.priceUSD }.count
            return Row(price: price, lots: matching, current: current, changes: changes)
        }
    }

    private var totalChanges: Int { rows.reduce(0) { $0 + $1.changes } }

    var body: some View {
        VStack(spacing: 0) {
            Text(updatedLots == nil ? "Importer des cours de vesting" : "Cours mis à jour")
                .font(.headline)
                .padding(.top, 16)

            Form {
                Section {
                    ForEach(rows) { row in
                        HStack {
                            Text(Fmt.date(row.price.date))
                                .frame(width: 110, alignment: .leading)
                            Text("\(row.lots.count) \(row.lots.count > 1 ? "lots" : "lot")")
                                .foregroundStyle(.secondary)
                                .frame(width: 60, alignment: .leading)
                            Text(row.current.isEmpty ? "—" : row.current.map(Fmt.usd).joined(separator: " / "))
                                .foregroundStyle(.secondary)
                                .frame(width: 160, alignment: .trailing)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                            Text(Fmt.usd(row.price.priceUSD))
                                .frame(width: 100, alignment: .trailing)
                            Spacer()
                            if row.lots.isEmpty {
                                Label("Aucun lot à cette date", systemImage: "questionmark.circle")
                                    .foregroundStyle(.orange)
                            } else if row.changes == 0 {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.green)
                                    .help("Déjà à jour")
                            } else if let current = row.current.first, row.current.count == 1, current > 0 {
                                Text(Fmt.percent((row.price.priceUSD - current) / current))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .monospacedDigit()
                    }
                } header: {
                    Text("\(result.prices.count) dates dans le fichier · \(totalChanges) lots à modifier")
                } footer: {
                    Text("Le cours remplace celui de tous les lots de la date, quelle que soit l'attribution. Les taux de change ne changent pas. Les ventes portant sur ces lots seront recalculées.")
                        .foregroundStyle(.secondary)
                }

                if !result.warnings.isEmpty {
                    Section("Points d'attention") {
                        ForEach(result.warnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if let updatedLots {
                    Label("\(updatedLots) lots mis à jour", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                }
                Spacer()
                if updatedLots == nil {
                    Button("Annuler", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Appliquer") { apply() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(totalChanges == 0)
                } else {
                    Button("Fermer") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 640, minHeight: 560)
    }

    private func apply() {
        guard updatedLots == nil else { return }
        var count = 0
        for row in rows {
            for lot in row.lots where lot.fmvUSD != row.price.priceUSD {
                lot.fmvUSD = row.price.priceUSD
                count += 1
            }
        }
        try? context.save()
        updatedLots = count
    }
}
