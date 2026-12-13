import SwiftData
import SwiftUI

/// Aperçu d'un import CSV, puis compte rendu une fois l'import fait.
struct ImportPreviewView: View {
    let plan: CalendarImport

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var existingIDs: Set<String> = []
    @State private var report: CalendarImportApplier.Report?
    @State private var errorMessage: String?
    @State private var isImporting = false

    private var newGrants: [ImportedGrant] {
        plan.grants.filter { $0.grantNumber.isEmpty || !existingIDs.contains($0.grantNumber) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(report == nil ? "Importer le calendrier" : "Import terminé")
                .font(.headline)
                .padding(.top, 16)
            Form {
                if let report {
                    reportSection(report)
                } else {
                    previewSections
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let errorMessage {
                    Label(errorMessage, systemImage: "xmark.octagon")
                        .foregroundStyle(.red)
                }
                Spacer()
                if report == nil {
                    Button("Annuler", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Importer") { runImport() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(isImporting || (newGrants.isEmpty && plan.sales.isEmpty))
                } else {
                    Button("Fermer") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 620, minHeight: 600)
        .onAppear {
            existingIDs = CalendarImportApplier.existingGrantIDs(in: context)
        }
    }

    @ViewBuilder
    private var previewSections: some View {
        Section {
            LabeledContent("Attributions", value: "\(plan.grants.count)")
            LabeledContent("Lots", value: "\(plan.lotCount), dont \(plan.pricedLotCount) avec cours et taux")
            LabeledContent("Ventes déduites", value: "\(plan.sales.count)")
        } footer: {
            Text("Les valeurs sont reprises telles qu'affichées dans Excel (cours à 2 décimales, taux à 4). Pour éviter des écarts de quelques euros, affiche plus de décimales dans Excel avant l'export.")
                .foregroundStyle(.secondary)
        }

        Section("Attributions") {
            ForEach(plan.grants, id: \.self) { grant in
                HStack {
                    Text(Fmt.date(grant.grantDate))
                        .frame(width: 110, alignment: .leading)
                    Text(grant.grantNumber.isEmpty ? "—" : "n° \(grant.grantNumber)")
                        .frame(width: 90, alignment: .leading)
                    Text("\(Fmt.qty(grant.totalShares)) actions · \(grant.lots.count) lots")
                    Spacer()
                    if existingIDs.contains(grant.grantNumber) {
                        Text("Déjà présente, ignorée")
                            .foregroundStyle(.secondary)
                    } else if grant.totalShares > 0, grant.lotsTotal != grant.totalShares {
                        Label("Écart", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                }
                .monospacedDigit()
            }
        }

        if !plan.sales.isEmpty {
            Section {
                ForEach(plan.sales, id: \.self) { sale in
                    LabeledContent(
                        "Vente du \(Fmt.date(sale.date))",
                        value: "\(Fmt.qty(sale.totalQuantity)) actions · \(sale.lines.count) lots"
                    )
                    .monospacedDigit()
                }
            } header: {
                Text("Ventes déduites des lots « Déjà vendues »")
            } footer: {
                Text("Chaque lot marqué comme vendu est considéré comme vendu en entier. Le cours et le taux de vente seront à compléter dans l'écran Ventes, à partir des relevés de ton broker.")
                    .foregroundStyle(.secondary)
            }
        }

        if !plan.warnings.isEmpty {
            Section("Points d'attention") {
                ForEach(plan.warnings, id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private func reportSection(_ report: CalendarImportApplier.Report) -> some View {
        Section {
            LabeledContent("Attributions créées", value: "\(report.grantsCreated)")
            LabeledContent("Lots créés", value: "\(report.lotsCreated)")
            LabeledContent("Ventes créées", value: "\(report.salesCreated)")
            if !report.skippedGrants.isEmpty {
                LabeledContent(
                    "Attributions déjà présentes",
                    value: report.skippedGrants.joined(separator: ", ")
                )
            }
            if !report.skippedSales.isEmpty {
                LabeledContent(
                    "Ventes déjà présentes",
                    value: report.skippedSales.map(Fmt.date).joined(separator: ", ")
                )
            }
            if report.unmatchedSaleLines > 0 {
                Label(
                    "\(report.unmatchedSaleLines) lignes de vente n'ont pas trouvé leur lot.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
            }
        } footer: {
            if report.salesCreated > 0 {
                Text("Complète maintenant le cours et le taux de chaque vente dans l'écran Ventes.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func runImport() {
        guard !isImporting, report == nil else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            report = try CalendarImportApplier.apply(plan, in: context)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
