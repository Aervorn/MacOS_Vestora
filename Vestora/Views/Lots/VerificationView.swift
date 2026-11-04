import SwiftData
import SwiftUI

/// Ce qu'on remplace par la référence pour une date de vesting.
enum ReplacementScope: Sendable {
    case price, rate, both

    var includesPrice: Bool { self != .rate }
    var includesRate: Bool { self != .price }
}

/// Compare, date de vesting par date de vesting, les cours et taux saisis ou importés
/// avec des valeurs de référence : cours de l'action (Twelve Data) selon la règle choisie,
/// taux BCE du jour de l'opération (Frankfurter). Permet de remplacer les valeurs en écart.
struct VerificationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \VestLot.vestDate) private var lots: [VestLot]

    /// Réglages mémorisés : tolérances en pourcentage et règle de cours.
    @AppStorage("verification.priceTolerancePercent") private var priceTolerancePercent = Verification.defaultPriceTolerancePercent
    @AppStorage("verification.rateTolerancePercent") private var rateTolerancePercent = Verification.defaultRateTolerancePercent
    @AppStorage("verification.priceRule") private var priceReferenceRaw = PriceReference.delivery.rawValue

    @State private var prices: PriceHistory?
    @State private var rates: DailySeries?
    @State private var checks: [VestDateCheck] = []
    @State private var loading = true
    @State private var notes: [String] = []
    @State private var onlyGaps = false
    @State private var bulkScope: ReplacementScope?
    @State private var replacedCount = 0

    private var priceReference: PriceReference { PriceReference(rawValue: priceReferenceRaw) ?? .delivery }
    private var priceTolerance: Decimal { Verification.ratio(percent: priceTolerancePercent) }
    private var rateTolerance: Decimal { Verification.ratio(percent: rateTolerancePercent) }

    private func hasGap(_ check: VestDateCheck) -> Bool {
        check.hasGap(priceTolerance: priceTolerance, rateTolerance: rateTolerance)
    }

    private var shown: [VestDateCheck] { onlyGaps ? checks.filter(hasGap) : checks }
    private var gapCount: Int { checks.filter(hasGap).count }

    /// Dates dont le cours ou le taux est hors tolérance et peut être remplacé.
    private func fixable(_ scope: ReplacementScope) -> [VestDateCheck] {
        checks.filter { check in
            let price = scope.includesPrice && check.referencePrice != nil
                && (check.inconsistentEntries || check.priceStatus(tolerance: priceTolerance) == .gap)
            let rate = scope.includesRate && check.referenceRate != nil
                && (check.inconsistentEntries || check.rateStatus(tolerance: rateTolerance) == .gap)
            return price || rate
        }
    }

    private var matches: [(reference: PriceReference, matches: Int, total: Int)] {
        Verification.referenceMatches(checks)
    }

    private var closeSummary: [(offset: Int?, count: Int)] {
        Verification.closeOffsetSummary(checks)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Vérification des cours et des taux")
                .font(.headline)
                .padding(.top, 16)

            if loading {
                Spacer()
                ProgressView("Récupération des valeurs de référence…")
                Spacer()
            } else {
                controls
                List {
                    CheckHeaderRow(priceReference: priceReference)
                    ForEach(shown) { check in
                        CheckRow(
                            check: check,
                            priceTolerance: priceTolerance,
                            rateTolerance: rateTolerance
                        ) { scope in
                            replace([check], scope: scope)
                        }
                    }
                }
            }

            Divider()
            footer
        }
        .frame(minWidth: 1240, minHeight: 640)
        .task { await run() }
        .onChange(of: priceReferenceRaw) { recompute() }
        .confirmationDialog(
            bulkScope == .rate ? "Remplacer les taux en écart par le taux BCE ?" : "Remplacer les cours en écart par la référence ?",
            isPresented: Binding(get: { bulkScope != nil }, set: { if !$0 { bulkScope = nil } }),
            presenting: bulkScope
        ) { scope in
            Button("Remplacer (\(fixable(scope).count) dates)") { replace(fixable(scope), scope: scope) }
        } message: { scope in
            Text(scope == .rate
                ? "Seuls les taux hors tolérance sont remplacés. Règle la tolérance à 0 % pour aligner tous les taux sur la BCE."
                : "Attention : le cours retenu par le broker est la valeur officielle. Ne remplace les cours que si la référence choisie correspond à la règle du broker.")
        }
    }

    // MARK: - En-tête et pied

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(checks.isEmpty
                    ? "Aucun lot valorisé à vérifier."
                    : "\(checks.count) dates de vesting vérifiées · \(gapCount == 0 ? "aucun écart" : "\(gapCount) avec écart")")
                if replacedCount > 0 {
                    Label("\(replacedCount) lots mis à jour", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                }
                Spacer()
                Toggle("Écarts seulement", isOn: $onlyGaps)
                    .toggleStyle(.checkbox)
                Menu("Remplacer les écarts") {
                    Button("Taux hors tolérance (\(fixable(.rate).count))…") { bulkScope = .rate }
                        .disabled(fixable(.rate).isEmpty)
                    Button("Cours hors tolérance (\(fixable(.price).count))…") { bulkScope = .price }
                        .disabled(fixable(.price).isEmpty)
                }
                .fixedSize()
            }
            HStack(spacing: 16) {
                Picker("Cours de référence", selection: $priceReferenceRaw) {
                    ForEach(PriceReference.allCases) { reference in
                        Text(reference.label).tag(reference.rawValue)
                    }
                }
                .fixedSize()
                ToleranceField(label: "Tolérance cours", percent: $priceTolerancePercent)
                ToleranceField(label: "Tolérance taux", percent: $rateTolerancePercent)
                Spacer()
                Button("Valeurs par défaut") {
                    priceTolerancePercent = Verification.defaultPriceTolerancePercent
                    rateTolerancePercent = Verification.defaultRateTolerancePercent
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                if !closeSummary.isEmpty {
                    let total = closeSummary.reduce(0) { $0 + $1.count }
                    let text = closeSummary
                        .map { item in
                            let label = item.offset.map { "clôture \(Verification.offsetLabel($0))" } ?? "aucune clôture identique"
                            return "\(label) : \(item.count)/\(total)"
                        }
                        .joined(separator: " · ")
                    Label("Tes cours égalent (à 0,05 % près) : \(text)", systemImage: "calendar.badge.checkmark")
                        .foregroundStyle(.secondary)
                }
                if let best = matches.first, best.total > 0 {
                    let summary = matches
                        .filter { $0.matches > 0 }
                        .map { "\($0.reference.label) : \($0.matches)/\($0.total)" }
                        .joined(separator: " · ")
                    Label(
                        best.matches == 0
                            ? "Aucune référence ne correspond à tes cours à 0,05 % près."
                            : "Correspondance de tes cours, à 0,05 % près : \(summary)",
                        systemImage: "magnifyingglass"
                    )
                    .foregroundStyle(.secondary)
                }
                ForEach(notes, id: \.self) { note in
                    Label(note, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
                Text("Un vesting tombant un week-end est traité le lundi suivant (J). Le broker valorise les actions à la clôture de leur jour de livraison, entre J et J+3.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Fermer") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    // MARK: - Chargement

    private var entries: [(facts: LotFacts, grantID: String)] {
        lots
            .filter { $0.fmvUSD != nil || $0.eurPerUsd != nil }
            .map { (facts: $0.facts, grantID: $0.grant?.grantNumber ?? "") }
    }

    private func recompute() {
        checks = Verification.checks(lots: entries, prices: prices, priceReference: priceReference, rates: rates)
    }

    private func run() async {
        let entries = self.entries
        guard let first = entries.map({ $0.facts.vestDate }).min(),
              let last = entries.map({ $0.facts.vestDate }).max() else {
            loading = false
            return
        }

        let client = MarketDataClient()
        var problems: [String] = []

        do {
            rates = try await client.ecbEurPerUsd(on: entries.map { MarketCalendar.operationDate(for: $0.facts.vestDate) })
        } catch {
            problems.append("Taux BCE indisponibles : \(error.localizedDescription)")
        }

        if let key = Keychain.read(Keychain.Account.twelveData), let stock = TrackedStock.active {
            // Quelques jours avant pour la clôture de la veille, quelques jours après pour les week-ends.
            let start = Calendar.current.date(byAdding: .day, value: -7, to: first) ?? first
            let end = Calendar.current.date(byAdding: .day, value: 10, to: last) ?? last
            do {
                prices = try await client.history(symbol: stock.symbol, from: start, to: end, apiKey: key)
            } catch {
                problems.append("Cours \(stock.symbol) indisponibles : \(error.localizedDescription)")
            }
        } else if TrackedStock.active == nil {
            problems.append("Cours non vérifiés : choisis l'action suivie dans les Réglages.")
        } else {
            problems.append("Cours non vérifiés : ajoute une clé Twelve Data (gratuite) dans les Réglages.")
        }

        recompute()
        notes = problems
        loading = false
    }

    // MARK: - Remplacement

    /// Remplace, pour tous les lots de la date, le cours et/ou le taux par la référence.
    private func apply(_ check: VestDateCheck, scope: ReplacementScope) -> Int {
        let calendar = Calendar.current
        var count = 0
        for lot in lots where calendar.startOfDay(for: lot.vestDate) == check.date {
            guard lot.fmvUSD != nil || lot.eurPerUsd != nil else { continue }
            var changed = false
            if scope.includesPrice, let reference = check.referencePrice?.value, lot.fmvUSD != reference {
                lot.fmvUSD = reference
                changed = true
            }
            if scope.includesRate, let reference = check.referenceRate?.value, lot.eurPerUsd != reference {
                lot.eurPerUsd = reference
                lot.fxSource = .ecb
                changed = true
            }
            if changed { count += 1 }
        }
        return count
    }

    private func replace(_ selection: [VestDateCheck], scope: ReplacementScope) {
        for check in selection {
            replacedCount += apply(check, scope: scope)
        }
        try? context.save()
        recompute()
    }
}

/// Champ de tolérance en pourcentage.
private struct ToleranceField: View {
    let label: String
    @Binding var percent: Double

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
            Text("±").foregroundStyle(.secondary)
            TextField(label, value: $percent, format: .number.precision(.fractionLength(0...3)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
            Text("%").foregroundStyle(.secondary)
        }
    }
}

/// Largeurs des colonnes de la vérification.
private enum CheckColumn {
    static let date: CGFloat = 100
    static let grants: CGFloat = 150
    static let value: CGFloat = 80
    static let reference: CGFloat = 100
    static let match: CGFloat = 120
    static let gap: CGFloat = 70
    static let action: CGFloat = 110
    static let rowHeight: CGFloat = 26
}

private struct CheckHeaderRow: View {
    let priceReference: PriceReference

    var body: some View {
        HStack(spacing: 10) {
            Text("Vesting").frame(width: CheckColumn.date, alignment: .leading)
            Text("Opération").frame(width: CheckColumn.date, alignment: .leading)
            Text("Attributions").frame(width: CheckColumn.grants, alignment: .leading)
            Text("Cours saisi").frame(width: CheckColumn.value, alignment: .trailing)
            Text(priceReference.shortLabel).frame(width: CheckColumn.reference, alignment: .trailing)
            Text("Écart").frame(width: CheckColumn.gap, alignment: .trailing)
            Text("Clôture identique").frame(width: CheckColumn.match, alignment: .leading)
            Text("Taux saisi").frame(width: CheckColumn.value, alignment: .trailing)
            Text("BCE").frame(width: CheckColumn.value, alignment: .trailing)
            Text("Écart").frame(width: CheckColumn.gap, alignment: .trailing)
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct CheckRow: View {
    let check: VestDateCheck
    let priceTolerance: Decimal
    let rateTolerance: Decimal
    let onReplace: (ReplacementScope) -> Void

    private var priceStatus: VestDateCheck.Status { check.priceStatus(tolerance: priceTolerance) }
    private var rateStatus: VestDateCheck.Status { check.rateStatus(tolerance: rateTolerance) }

    /// Le bouton n'apparaît que pour une valeur hors tolérance (ou des lots divergents).
    private var canReplacePrice: Bool {
        check.referencePrice != nil && (check.inconsistentEntries || priceStatus == .gap)
    }

    private var canReplaceRate: Bool {
        check.referenceRate != nil && (check.inconsistentEntries || rateStatus == .gap)
    }

    /// Infobulle : toutes les références de cours de la date, pour comparer.
    private var candidatesHelp: String {
        let lines = PriceReference.allCases.compactMap { reference in
            check.priceCandidates[reference].map { "\(reference.label) : \(Fmt.usd($0))" }
        }
        return lines.isEmpty ? "Pas de référence" : lines.joined(separator: "\n")
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(Fmt.date(check.date))
                .frame(width: CheckColumn.date, alignment: .leading)
            Text(check.operationDate == check.date ? "—" : Fmt.date(check.operationDate))
                .foregroundStyle(.secondary)
                .help("Jour réel de l'opération : lundi suivant pour un vesting un week-end")
                .frame(width: CheckColumn.date, alignment: .leading)
            Text(check.grantIDs.isEmpty ? "\(check.lotCount) lots" : check.grantIDs.joined(separator: ", "))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(check.grantIDs.joined(separator: ", "))
                .foregroundStyle(.secondary)
                .frame(width: CheckColumn.grants, alignment: .leading)

            if check.inconsistentEntries {
                Label("Valeurs différentes selon les lots de cette date", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .frame(width: 3 * CheckColumn.value + CheckColumn.reference + CheckColumn.match + 2 * CheckColumn.gap + 60, alignment: .leading)
            } else {
                Text(check.enteredPrice.map(Fmt.usd) ?? "—")
                    .frame(width: CheckColumn.value, alignment: .trailing)
                Text(check.referencePrice.map { Fmt.usd($0.value) } ?? "—")
                    .frame(width: CheckColumn.reference, alignment: .trailing)
                    .help(candidatesHelp)
                GapText(gap: check.priceGap, status: priceStatus)
                Text(check.closeMatch.map { "\(Verification.offsetLabel($0.offset)) · \(Fmt.date($0.date))" } ?? "—")
                    .foregroundStyle(check.closeMatch == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .help("Séance, de J−3 à J+5 autour de l'opération, dont la clôture est égale au cours saisi")
                    .frame(width: CheckColumn.match, alignment: .leading)
                Text(check.enteredRate.map(Fmt.rate) ?? "—")
                    .frame(width: CheckColumn.value, alignment: .trailing)
                Text(check.referenceRate.map { Fmt.rate($0.value) } ?? "—")
                    .frame(width: CheckColumn.value, alignment: .trailing)
                GapText(gap: check.rateGap, status: rateStatus)
            }

            Group {
                if canReplacePrice || canReplaceRate {
                    Menu("Remplacer") {
                        if canReplacePrice && canReplaceRate {
                            Button("Cours et taux") { onReplace(.both) }
                        }
                        if canReplacePrice {
                            Button("Cours seulement") { onReplace(.price) }
                        }
                        if canReplaceRate {
                            Button("Taux seulement") { onReplace(.rate) }
                        }
                    }
                    .menuStyle(.button)
                    .fixedSize()
                } else if check.referencePrice != nil || check.referenceRate != nil {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                        .help("Dans la tolérance")
                }
            }
            .frame(width: CheckColumn.action, height: CheckColumn.rowHeight, alignment: .trailing)
            Spacer(minLength: 0)
        }
        .monospacedDigit()
    }
}

private struct GapText: View {
    let gap: Decimal?
    let status: VestDateCheck.Status

    var body: some View {
        Text(gap.map(Fmt.percent) ?? "—")
            .foregroundStyle(color)
            .fontWeight(status == .gap ? .semibold : .regular)
            .frame(width: CheckColumn.gap, alignment: .trailing)
    }

    private var color: Color {
        switch status {
        case .ok: .green
        case .gap: .orange
        case .missingReference: .secondary
        }
    }
}
