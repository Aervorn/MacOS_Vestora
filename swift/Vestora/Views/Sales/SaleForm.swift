import SwiftData
import SwiftUI

/// Saisie d'une vente réelle et de sa répartition par lot.
///
/// Les quantités et le cours se saisissent comme le broker les affiche aujourd'hui (ajustés des splits).
struct SaleForm: View {
    let sale: Sale?

    @Environment(\.modelContext) private var context
    @Query(sort: \VestLot.vestDate) private var lots: [VestLot]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]
    @Query private var allLines: [SaleLine]

    @State private var saleDate = Date.now
    @State private var priceUSD: Decimal?
    @State private var eurPerUsd: Decimal?
    @State private var feesUSD: Decimal?
    @State private var otherFeesEUR: Decimal?
    @State private var note = ""
    @State private var broker = ""
    @State private var repatriationRate: Decimal?
    @State private var repatriationDate = Date.now
    @State private var quantities: [UUID: Decimal] = [:]
    @State private var autoTotal: Decimal?
    @State private var loaded = false

    private var splits: [SplitEvent] { actions.splitEvents }
    private var lineFacts: [SaleLineFacts] { allLines.compactMap(\.facts) }

    /// Lots proposés : cessibles et non épuisés à la date de vente, plus ceux déjà renseignés dans cette vente.
    private var candidateLots: [VestLot] {
        lots.filter { lot in
            if quantities[lot.uuid] != nil { return true }
            let facts = lot.facts
            guard PositionMath.isSellable(facts, asOf: saleDate) else { return false }
            let available = PositionMath.remainingQuantity(
                facts, at: saleDate, lines: lineFacts, splits: splits, excludingSale: sale?.uuid
            )
            return available > 0
        }
    }

    private var issues: [SaleIssue] {
        PositionMath.validateSale(
            saleDate: saleDate,
            priceUSD: priceUSD ?? 0,
            eurPerUsd: eurPerUsd ?? 0,
            allocations: quantities,
            lots: lots.map(\.facts),
            existingLines: lineFacts,
            splits: splits,
            editingSale: sale?.uuid
        )
    }

    private var totalQuantity: Decimal {
        quantities.values.reduce(Decimal(0), +)
    }

    var body: some View {
        FormSheet(title: sale == nil ? "Nouvelle vente" : "Modifier la vente", canSave: issues.isEmpty, onSave: save) {
            Section("Ordre exécuté") {
                DatePicker("Date de vente", selection: $saleDate, displayedComponents: .date)
                TextField("Broker", text: $broker, prompt: Text("facultatif"))
                DecimalField(label: "Cours de vente", value: $priceUSD, unit: "$")
                DecimalField(label: "Taux de change", value: $eurPerUsd, unit: "€ / $", prompt: "ex. 0,8712")
                DecimalField(label: "Frais du broker", value: $feesUSD, unit: "$")
                DecimalField(label: "Frais de change et virement", value: $otherFeesEUR, unit: "€")
                TextField("Note", text: $note, prompt: Text("facultatif"))
            }

            Section {
                DecimalField(label: "Taux obtenu au rapatriement", value: $repatriationRate, unit: "€ / $",
                             prompt: "facultatif")
                if repatriationRate != nil {
                    DatePicker("Date du rapatriement", selection: $repatriationDate, displayedComponents: .date)
                    if let gain = fxGain {
                        LabeledContent(gain >= 0 ? "Gain de change" : "Perte de change") {
                            Text(Fmt.eur(gain))
                                .monospacedDigit()
                                .foregroundStyle(gain >= 0 ? .green : .red)
                        }
                    }
                }
            } header: {
                Text("Rapatriement vers ta banque")
            } footer: {
                Text("L'impôt se calcule au taux du jour de la vente. Le taux obtenu en convertissant les dollars plus tard donne ce que tu as vraiment reçu en euros.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    DecimalField(label: "Répartir", value: $autoTotal, unit: "actions")
                    Button("Du plus ancien au plus récent") { allocate() }
                        .disabled((autoTotal ?? 0) <= 0)
                }
                if candidateLots.isEmpty {
                    Text("Aucun lot acquis à cette date.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(candidateLots) { lot in
                        SaleLotRow(
                            lot: lot,
                            available: PositionMath.remainingQuantity(
                                lot.facts, at: saleDate, lines: lineFacts, splits: splits, excludingSale: sale?.uuid
                            ),
                            quantity: quantityBinding(lot.uuid)
                        )
                    }
                }
            } header: {
                Text("Lots vendus")
            } footer: {
                Text("Seuls les lots cessibles à la date de vente (2 ans après l'attribution) peuvent être vendus.")
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Quantité totale") {
                    Text(Fmt.qty(totalQuantity)).monospacedDigit()
                }
                if let price = priceUSD, let rate = eurPerUsd, rate > 0 {
                    LabeledContent("Produit brut") {
                        Text(Fmt.eur(PositionMath.grossProceedsEUR(rawQuantity: totalQuantity, priceUSD: price, eurPerUsd: rate)))
                            .monospacedDigit()
                    }
                }
                ForEach(Array(Set(issues.map(\.message))).sorted(), id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        }
        .frame(minWidth: 600, minHeight: 620)
        .onAppear(perform: load)
    }

    private var fxGain: Decimal? {
        guard let price = priceUSD, let rate = eurPerUsd, let repatriation = repatriationRate,
              rate > 0, repatriation > 0 else { return nil }
        return (totalQuantity * price - (feesUSD ?? 0)) * (repatriation - rate)
    }

    private func quantityBinding(_ id: UUID) -> Binding<Decimal?> {
        Binding(
            get: { quantities[id] },
            set: { quantities[id] = $0 }
        )
    }

    private func allocate() {
        guard let total = autoTotal, total > 0 else { return }
        quantities = PositionMath.allocateOldestFirst(
            total: total,
            saleDate: saleDate,
            lots: lots.map(\.facts),
            existingLines: lineFacts,
            splits: splits,
            editingSale: sale?.uuid
        )
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let sale else {
            // Nouvelle vente : le broker de la vente la plus récente.
            var descriptor = FetchDescriptor<Sale>(sortBy: [SortDescriptor(\.saleDate, order: .reverse)])
            descriptor.fetchLimit = 1
            broker = (try? context.fetch(descriptor))?.first?.broker ?? ""
            return
        }
        saleDate = sale.saleDate
        priceUSD = sale.priceUSD == 0 ? nil : sale.priceUSD
        eurPerUsd = sale.eurPerUsd == 0 ? nil : sale.eurPerUsd
        feesUSD = sale.feesUSD == 0 ? nil : sale.feesUSD
        otherFeesEUR = sale.otherFeesEUR == 0 ? nil : sale.otherFeesEUR
        note = sale.note
        broker = sale.broker
        repatriationRate = sale.repatriationEurPerUsd
        repatriationDate = sale.repatriationDate ?? sale.saleDate
        var loadedQuantities: [UUID: Decimal] = [:]
        for line in sale.lines {
            if let lot = line.lot {
                loadedQuantities[lot.uuid, default: 0] += line.rawQuantity
            }
        }
        quantities = loadedQuantities
    }

    private func save() {
        guard let priceUSD, let eurPerUsd else { return }
        let target: Sale
        if let sale {
            target = sale
            for line in sale.lines {
                context.delete(line)
            }
            target.saleDate = saleDate
            target.priceUSD = priceUSD
            target.eurPerUsd = eurPerUsd
        } else {
            target = Sale(saleDate: saleDate, priceUSD: priceUSD, eurPerUsd: eurPerUsd)
            context.insert(target)
        }
        target.fxSource = .manual
        target.feesUSD = feesUSD ?? 0
        target.otherFeesEUR = otherFeesEUR ?? 0
        target.note = note
        target.broker = broker.trimmingCharacters(in: .whitespacesAndNewlines)
        target.repatriationEurPerUsd = (repatriationRate ?? 0) > 0 ? repatriationRate : nil
        target.repatriationDate = target.repatriationEurPerUsd == nil ? nil : repatriationDate

        let lotsByID = Dictionary(uniqueKeysWithValues: lots.map { ($0.uuid, $0) })
        for (lotID, quantity) in quantities where quantity > 0 {
            guard let lot = lotsByID[lotID] else { continue }
            let line = SaleLine(rawQuantity: quantity)
            context.insert(line)
            line.sale = target
            line.lot = lot
        }
        try? context.save()
    }
}

/// Un lot dans le formulaire de vente : disponible à la date de vente et quantité vendue.
private struct SaleLotRow: View {
    let lot: VestLot
    let available: Decimal
    @Binding var quantity: Decimal?

    private var missingData: Bool { lot.fmvUSD == nil || lot.eurPerUsd == nil }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Lot du \(Fmt.date(lot.vestDate))")
                    if let id = lot.grant?.grantNumber, !id.isEmpty {
                        Text("n° \(id)").foregroundStyle(.secondary)
                    }
                }
                Text(missingData ? "Cours ou taux au vesting manquant" : "\(Fmt.qty(available)) cessibles restantes")
                    .font(.caption)
                    .foregroundStyle(missingData ? Color.orange : Color.secondary)
            }
            Spacer()
            TextField("Quantité", value: $quantity, format: InputFormat.decimal, prompt: Text("0"))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 110)
            Button("Tout") { quantity = available }
                .disabled(available <= 0 || missingData)
        }
        .monospacedDigit()
    }
}
