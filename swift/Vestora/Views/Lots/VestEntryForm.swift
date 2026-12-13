import SwiftData
import SwiftUI

/// Saisie d'un vesting à partir du relevé du broker : cours (ou montant ÷ quantité) et taux,
/// appliqués à tous les lots de la date, y compris ceux en période de conservation.
struct VestEntryForm: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \VestLot.vestDate) private var allLots: [VestLot]

    private enum PriceMode: Hashable { case price, amount }

    @State private var date = Date.now
    @State private var mode: PriceMode = .price
    @State private var price: Decimal?
    @State private var amount: Decimal?
    @State private var quantity: Decimal?
    @State private var rate: Decimal?
    @State private var rateFromECB: Decimal?
    @State private var fetchingRate = false
    @State private var rateError: String?
    @State private var loaded = false

    private var lots: [VestLot] {
        let day = Calendar.current.startOfDay(for: date)
        return allLots.filter { Calendar.current.startOfDay(for: $0.vestDate) == day }
    }

    private var operationDate: Date { MarketCalendar.operationDate(for: date) }

    private var effectivePrice: Decimal? {
        switch mode {
        case .price: return (price ?? 0) > 0 ? price : nil
        case .amount: return VestEntryMath.price(amount: amount ?? 0, quantity: quantity ?? 0)
        }
    }

    private var canSave: Bool {
        !lots.isEmpty && effectivePrice != nil && (rate ?? 0) > 0
    }

    /// Lots dont le cours ou le taux actuel serait remplacé par une autre valeur.
    private var overwritten: Int {
        lots.filter { lot in
            (lot.fmvUSD != nil && lot.fmvUSD != effectivePrice) || (lot.eurPerUsd != nil && lot.eurPerUsd != rate)
        }.count
    }

    var body: some View {
        FormSheet(title: "Saisir un vesting", canSave: canSave, onSave: save) {
            Section {
                DatePicker("Date du vesting", selection: $date, displayedComponents: .date)
                if lots.isEmpty {
                    Label("Aucun lot à cette date.", systemImage: "questionmark.circle")
                        .foregroundStyle(.orange)
                } else {
                    LabeledContent("Lots concernés") {
                        Text(lotsSummary)
                            .multilineTextAlignment(.trailing)
                    }
                }
                if operationDate != Calendar.current.startOfDay(for: date) {
                    LabeledContent("Opération") {
                        Text("\(Fmt.date(operationDate)) (week-end)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Picker("Le relevé indique", selection: $mode) {
                    Text("Le cours").tag(PriceMode.price)
                    Text("Le montant et la quantité").tag(PriceMode.amount)
                }
                .pickerStyle(.segmented)
                switch mode {
                case .price:
                    DecimalField(label: "Cours", value: $price, unit: "$", prompt: "ex. 123,45")
                case .amount:
                    DecimalField(label: "Montant", value: $amount, unit: "$", prompt: "ex. 4 567,80")
                    DecimalField(label: "Quantité", value: $quantity, unit: "actions", prompt: "ex. 30")
                    LabeledContent("Cours calculé") {
                        Text(effectivePrice.map(Fmt.usd) ?? "—")
                            .monospacedDigit()
                    }
                }
            } header: {
                Text("Cours du relevé")
            } footer: {
                Text("Le cours par action du relevé, ou le montant d'une ligne divisé par sa quantité si le relevé ne donne que le montant. Valeurs ajustées des splits.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    DecimalField(label: "Taux de change", value: $rate, unit: "€ / $", prompt: "ex. 0,8712")
                    Button {
                        Task { await fetchRate() }
                    } label: {
                        if fetchingRate {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Taux BCE")
                        }
                    }
                    .help("Taux BCE du \(Fmt.date(operationDate))")
                    .disabled(fetchingRate)
                }
                if let rateError {
                    Label(rateError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Taux de change")
            } footer: {
                Text("Nombre d'euros pour 1 $. Le bouton reprend le taux de référence BCE du jour de l'opération.")
                    .foregroundStyle(.secondary)
            }

            if let price = effectivePrice, let rate, rate > 0, !lots.isEmpty {
                Section("Résultat") {
                    LabeledContent("Valeur au vesting") {
                        Text("\(Fmt.eurPublic(price * rate)) par action · \(Fmt.eur(totalQuantity * price * rate)) au total")
                            .monospacedDigit()
                    }
                    if overwritten > 0 {
                        Label(
                            "\(overwritten) \(overwritten > 1 ? "lots ont" : "lot a") déjà des valeurs différentes, qui seront remplacées.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)
                    }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 600)
        .onAppear(perform: load)
        .onChange(of: date) { prefill() }
    }

    private var totalQuantity: Decimal {
        lots.reduce(Decimal(0)) { $0 + $1.rawQuantity }
    }

    private var lotsSummary: String {
        let parts = lots
            .sorted { ($0.grant?.grantDate ?? .distantPast) < ($1.grant?.grantDate ?? .distantPast) }
            .map { lot in
                let id = lot.grant?.grantNumber ?? ""
                return id.isEmpty ? "\(Fmt.qty(lot.rawQuantity)) actions" : "n° \(id) : \(Fmt.qty(lot.rawQuantity))"
            }
        return "\(lots.count) \(lots.count > 1 ? "lots" : "lot") · \(Fmt.qty(totalQuantity)) actions\n" + parts.joined(separator: " · ")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        date = VestEntryMath.suggestedDate(lots: allLots.map(\.facts))
        prefill()
    }

    /// Reprend les valeurs déjà saisies pour la date, si tous les lots concordent.
    private func prefill() {
        let prices = Set(lots.compactMap(\.fmvUSD))
        let rates = Set(lots.compactMap(\.eurPerUsd))
        mode = .price
        price = prices.count == 1 ? prices.first : nil
        rate = rates.count == 1 ? rates.first : nil
        amount = nil
        quantity = nil
        rateFromECB = nil
        rateError = nil
    }

    private func fetchRate() async {
        fetchingRate = true
        defer { fetchingRate = false }
        do {
            let result = try await MarketDataClient().ecbEurPerUsd(on: operationDate)
            rate = result.eurPerUsd
            rateFromECB = result.eurPerUsd
            rateError = nil
        } catch {
            rateError = "Taux BCE indisponible : \(error.localizedDescription)"
        }
    }

    private func save() {
        guard let price = effectivePrice, let rate else { return }
        for lot in lots {
            lot.fmvUSD = price
            lot.eurPerUsd = rate
            lot.fxSource = rate == rateFromECB ? .ecb : .manual
        }
        try? context.save()
    }
}
