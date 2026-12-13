import Foundation
import SwiftData

/// Enregistre dans la base le résultat d'un import CSV, sans créer de doublons.
@MainActor
enum CalendarImportApplier {
    struct Report {
        var grantsCreated = 0
        var lotsCreated = 0
        var salesCreated = 0
        var skippedGrants: [String] = []
        var skippedSales: [Date] = []
        var unmatchedSaleLines = 0
    }

    /// Attributions déjà présentes (même Grant ID), à ne pas réimporter.
    static func existingGrantIDs(in context: ModelContext) -> Set<String> {
        let grants = (try? context.fetch(FetchDescriptor<Grant>())) ?? []
        return Set(grants.map(\.grantNumber).filter { !$0.isEmpty })
    }

    static func apply(_ plan: CalendarImport, in context: ModelContext) throws -> Report {
        var report = Report()
        let calendar = Calendar.current
        let existingGrants = try context.fetch(FetchDescriptor<Grant>())
        let existingSales = try context.fetch(FetchDescriptor<Sale>())
        let existingIDs = Set(existingGrants.map(\.grantNumber).filter { !$0.isEmpty })

        /// Lots par Grant ID et jour de vesting, existants et créés, pour rattacher les ventes.
        var lotIndex: [String: VestLot] = [:]
        func key(_ grantNumber: String, _ date: Date) -> String {
            "\(grantNumber)|\(calendar.startOfDay(for: date).timeIntervalSince1970)"
        }
        for grant in existingGrants where !grant.grantNumber.isEmpty {
            for lot in grant.lots {
                lotIndex[key(grant.grantNumber, lot.vestDate)] = lot
            }
        }

        var seenIDs = existingIDs
        let existingUnnamed = Set(
            existingGrants.filter { $0.grantNumber.isEmpty }.map { calendar.startOfDay(for: $0.grantDate) }
        )
        for imported in plan.grants {
            // Une attribution sans lot n'est jamais créée.
            guard !imported.lots.isEmpty else { continue }
            if imported.grantNumber.isEmpty {
                // Sans Grant ID, on évite au moins de recréer une attribution du même jour.
                if existingUnnamed.contains(calendar.startOfDay(for: imported.grantDate)) {
                    report.skippedGrants.append(Fmt.date(imported.grantDate))
                    continue
                }
            } else {
                // Déjà en base, ou présente deux fois dans le fichier.
                if seenIDs.contains(imported.grantNumber) {
                    report.skippedGrants.append(imported.grantNumber)
                    continue
                }
                seenIDs.insert(imported.grantNumber)
            }
            let grant = Grant(
                grantDate: imported.grantDate,
                sharesGranted: imported.totalShares > 0 ? imported.totalShares : imported.lotsTotal,
                grantNumber: imported.grantNumber
            )
            context.insert(grant)
            report.grantsCreated += 1
            for importedLot in imported.lots {
                let lot = VestLot(
                    vestDate: importedLot.vestDate,
                    rawQuantity: importedLot.quantity,
                    fmvUSD: importedLot.fmvUSD,
                    eurPerUsd: importedLot.eurPerUsd
                )
                lot.fxSource = .imported
                context.insert(lot)
                lot.grant = grant
                report.lotsCreated += 1
                if !imported.grantNumber.isEmpty {
                    lotIndex[key(imported.grantNumber, importedLot.vestDate)] = lot
                }
            }
        }

        let existingSaleDays = Set(existingSales.map { calendar.startOfDay(for: $0.saleDate) })
        for importedSale in plan.sales {
            if existingSaleDays.contains(calendar.startOfDay(for: importedSale.date)) {
                report.skippedSales.append(importedSale.date)
                continue
            }
            let sale = Sale(saleDate: importedSale.date, priceUSD: 0, eurPerUsd: 0)
            sale.fxSource = .imported
            sale.note = "Importée : cours et taux de vente à compléter."
            context.insert(sale)
            report.salesCreated += 1
            for importedLine in importedSale.lines {
                guard let lot = lotIndex[key(importedLine.grantNumber, importedLine.vestDate)] else {
                    report.unmatchedSaleLines += 1
                    continue
                }
                let line = SaleLine(rawQuantity: importedLine.quantity)
                context.insert(line)
                line.sale = sale
                line.lot = lot
            }
        }

        try context.save()
        return report
    }
}
