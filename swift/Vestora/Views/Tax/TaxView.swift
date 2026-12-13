import AppKit
import SwiftData
import SwiftUI

/// Impôt dû au titre des ventes d'une année : chiffres clés, situation du foyer, assiettes,
/// détail des impôts et montants à déclarer.
struct TaxView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Sale.saleDate) private var sales: [Sale]
    @Query private var profiles: [TaxYearProfile]
    @Query private var parameters: [TaxYearParameters]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]

    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var yearInitialized = false
    @State private var editingRules = false

    /// Années où une vente a eu lieu (l'année en cours seulement s'il n'y en a aucune).
    private var years: [Int] {
        let saleYears = Set(sales.map { TaxYear.year(of: $0.saleDate) })
        guard !saleYears.isEmpty else { return [Calendar.current.component(.year, from: .now)] }
        return saleYears.sorted()
    }

    private var profile: TaxYearProfile? { profiles.first { $0.year == year } }
    private var storedParameters: TaxYearParameters? { parameters.first { $0.year == year } }
    private var rules: TaxRules { storedParameters?.rules ?? TaxRules.defaults(for: year) }

    private var salesOfYear: [Sale] {
        sales.filter { TaxYear.year(of: $0.saleDate) == year }
    }

    var body: some View {
        let preparation = TaxYear.prepare(sales: sales.map(\.saleFacts), year: year, splits: actions.splitEvents)
        let household = profile?.household(rules: rules) ?? Household(netTaxableIncome: 0, parts: 1, isCouple: false)
        let result = TaxEngine.compute(sales: preparation.shares, household: household, rules: rules)
        let notice = TaxEngine.notice(for: result, household: household, rules: rules)

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if !preparation.issues.isEmpty {
                    IssuesBanner(issues: preparation.issues)
                }

                KeyFigures(result: result, fxGain: salesOfYear.reduce(Decimal(0)) { $0 + $1.fxGainEUR })

                Grid(horizontalSpacing: 20, verticalSpacing: 20) {
                    GridRow {
                        TaxCard("Foyer fiscal \(String(year))", systemImage: "person.2", role: .input) {
                            if let profile {
                                if profile.boxes.isEmpty {
                                    HouseholdFields(profile: profile)
                                } else {
                                    HouseholdFromDeclaration(household: household, profile: profile)
                                }
                            }
                        }
                        TaxCard("Assiettes", systemImage: "square.stack.3d.down.right", role: .result) {
                            BasesCard(result: result, rules: rules)
                        }
                        TaxCard("Détail des impôts", systemImage: "building.columns", role: .result) {
                            TaxesCard(result: result, rules: rules)
                        }
                    }
                    GridRow {
                        TaxCard("Avis d'imposition \(String(year + 1)) estimé", systemImage: "envelope.open", role: .result) {
                            NoticeCard(notice: notice, year: year, reference: profile?.noticeReference)
                        }
                        TaxCard("Ventes de \(String(year))", systemImage: "arrow.up.right.circle", role: .result) {
                            SalesCard(sales: salesOfYear)
                        }
                        TaxCard("À déclarer en \(String(year + 1))", systemImage: "doc.text", role: .result) {
                            DeclarationCard(result: result)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                if let profile, result.taxableAcquisitionGain > 0 {
                    TaxCard("Système du quotient (article 163-0 A)", systemImage: "divide.circle", role: .input) {
                        QuotientCard(
                            profile: profile,
                            estimate: TaxEngine.quotient(for: result, household: household, rules: rules,
                                                         priorIncomes: profile.priorIncomes)
                        )
                    }
                }

                TaxCard("Paramètres fiscaux \(String(year))", systemImage: "slider.horizontal.3", role: .settings) {
                    ParametersCard(rules: rules, stored: storedParameters) { editingRules = true }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Fiscalité")
        .onAppear {
            if !yearInitialized {
                yearInitialized = true
                if let latest = sales.map({ TaxYear.year(of: $0.saleDate) }).max() {
                    year = latest
                }
            }
            ensureProfile()
        }
        .onChange(of: year) { ensureProfile() }
        .onChange(of: years) {
            if !years.contains(year), let latest = years.last { year = latest }
        }
        .sheet(isPresented: $editingRules) {
            TaxRulesForm(year: year, initial: rules)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Impôts sur les ventes de \(String(year))")
                    .font(.largeTitle.weight(.semibold))
                Text("Calcul à partir des valeurs du broker, de la situation du foyer et des paramètres de l'année.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Année", selection: $year) {
                ForEach(years, id: \.self) { year in
                    Text(String(year)).tag(year)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    /// Crée la fiche du foyer de l'année, en reprenant celle de l'année précédente si elle existe.
    private func ensureProfile() {
        guard !profiles.contains(where: { $0.year == year }) else { return }
        let new = TaxYearProfile(year: year)
        if let previous = profiles.filter({ $0.year < year }).max(by: { $0.year < $1.year }) {
            new.netTaxableIncome = previous.netTaxableIncome
            new.parts = previous.parts
            new.isCouple = previous.isCouple
        }
        context.insert(new)
        try? context.save()
    }
}

// MARK: - Mise en page

/// Cadre titré, sur toute la hauteur de sa ligne.
private struct TaxCard<Content: View>: View {
    let title: String
    let systemImage: String
    let role: CardRole?
    let content: Content

    init(_ title: String, systemImage: String, role: CardRole? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor))
            if let role {
                RoundedRectangle(cornerRadius: 14).fill(role.fill)
            }
        }
        .overlay {
            if let role {
                RoundedRectangle(cornerRadius: 14).strokeBorder(role.border)
            } else {
                RoundedRectangle(cornerRadius: 14).strokeBorder(.separator.opacity(0.6))
            }
        }
    }
}

/// Ligne « libellé … montant ».
private struct AmountRow: View {
    enum Style { case normal, deduction, subtotal, detail }

    let label: String
    let value: Decimal
    var style: Style = .normal
    var note: String? = nil

    init(_ label: String, _ value: Decimal, style: Style = .normal, note: String? = nil) {
        self.label = label
        self.value = value
        self.style = style
        self.note = note
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, style == .detail ? 14 : 0)
            Spacer(minLength: 12)
            Text(style == .deduction ? "− \(Fmt.eur(value))" : Fmt.eur(value))
                .monospacedDigit()
        }
        .font(style == .subtotal ? .body.weight(.semibold) : .body)
        .foregroundStyle(style == .detail || style == .deduction ? .secondary : .primary)
    }
}

// MARK: - Chiffres clés

private struct KeyFigures: View {
    let result: TaxResult
    /// Gain ou perte de change au rapatriement des dollars (hors impôt).
    var fxGain: Decimal = 0

    private var effectiveRate: Decimal {
        result.grossProceeds > 0 ? result.totalTax / result.grossProceeds : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Grid(horizontalSpacing: 16) {
                GridRow {
                FigureTile(title: "Produit brut des ventes", value: result.grossProceeds,
                           caption: result.fees > 0 ? "dont \(Fmt.eur(result.fees)) de frais" : "aucun frais saisi")
                FigureTile(title: "Gain d'acquisition imposable", value: result.acquisitionGain,
                           caption: "valeur au vesting des actions vendues")
                FigureTile(title: "Plus-value de cession", value: result.capitalGain,
                           caption: "au-delà de la valeur au vesting")
                TotalTile(total: result.totalTax, rate: effectiveRate)
                FigureTile(title: "Net après frais et impôts", value: result.netProceeds + fxGain,
                           caption: fxGain == 0 ? "ce qu'il te reste"
                               : "dont \(fxGain > 0 ? "gain" : "perte") de change de \(Fmt.eur(abs(fxGain)))",
                           tint: .green)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if result.grossProceeds > 0 {
                CompositionBar(result: result)
            }
        }
    }
}

private struct FigureTile: View {
    let title: String
    let value: Decimal
    let caption: String
    var tint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(Fmt.eur(value))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint ?? .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(16)
        .frame(minWidth: 170, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator.opacity(0.6)))
    }
}

/// Le total des impôts, mis en avant.
private struct TotalTile: View {
    let total: Decimal
    let rate: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Total des impôts à payer")
                .font(.callout.weight(.medium))
            Text(Fmt.eur(total))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("soit \(Fmt.pct(rate)) du produit brut")
                .font(.caption.weight(.medium))
                .lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(minWidth: 170, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(colors: [.orange, .red], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .shadow(color: .red.opacity(0.25), radius: 8, y: 3)
    }
}

/// Répartition du produit brut : impôts, prélèvements, frais et net.
private struct CompositionBar: View {
    let result: TaxResult

    private struct Segment: Identifiable {
        let id: String
        let value: Decimal
        let color: Color
    }

    private var segments: [Segment] {
        [
            Segment(id: "Impôt sur le revenu", value: result.incomeTax, color: .red),
            Segment(id: "Prélèvements sociaux et contribution salariale", value: result.socialCharges, color: .orange),
            Segment(id: "CEHR et CDHR", value: result.cehr + result.cdhr, color: .purple),
            Segment(id: "Frais", value: result.fees, color: .gray),
            Segment(id: "Net", value: max(result.netProceeds, 0), color: .green),
        ].filter { $0.value > 0 }
    }

    private func ratio(_ value: Decimal) -> Double {
        guard result.grossProceeds > 0 else { return 0 }
        return NSDecimalNumber(decimal: value / result.grossProceeds).doubleValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        segment.color
                            .frame(width: max(0, geometry.size.width * ratio(segment.value) - 2))
                            .help("\(segment.id) : \(Fmt.eur(segment.value))")
                    }
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())

            HStack(spacing: 18) {
                ForEach(segments) { segment in
                    HStack(spacing: 6) {
                        Circle().fill(segment.color).frame(width: 9, height: 9)
                        Text("\(segment.id) \(Fmt.pct(Decimal(ratio(segment.value))))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct IssuesBanner: View {
    let issues: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(issues, id: \.self) { issue in
                Label(issue, systemImage: "exclamationmark.triangle.fill")
            }
        }
        .foregroundStyle(.orange)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Cadres

/// Situation du foyer pour l'année.
private struct HouseholdFields: View {
    @Bindable var profile: TaxYearProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DecimalField(
                label: "Revenu net imposable hors RSU",
                value: Binding(get: { profile.netTaxableIncome }, set: { profile.netTaxableIncome = $0 ?? 0 }),
                unit: "€",
                prompt: "ex. 120 000"
            )
            DecimalField(
                label: "Nombre de parts",
                value: Binding(get: { profile.parts }, set: { profile.parts = max($0 ?? 1, 1) }),
                unit: "parts",
                prompt: "ex. 3"
            )
            DecimalField(
                label: "Moins-values reportables",
                value: Binding(get: { profile.carriedLosses }, set: { profile.carriedLosses = $0 ?? 0 }),
                unit: "€"
            )
            Toggle("Couple soumis à imposition commune", isOn: $profile.isCouple)
            Divider().padding(.vertical, 4)
            DecimalField(
                label: "Réductions d'impôt (dons…)",
                value: Binding(get: { profile.taxReductions }, set: { profile.taxReductions = $0 ?? 0 }),
                unit: "€"
            )
            DecimalField(
                label: "Crédits d'impôt (garde d'enfants…)",
                value: Binding(get: { profile.taxCredits }, set: { profile.taxCredits = $0 ?? 0 }),
                unit: "€"
            )
            DecimalField(
                label: "Prélèvement à la source payé",
                value: Binding(get: { profile.withholdingPaid }, set: { profile.withholdingPaid = $0 ?? 0 }),
                unit: "€"
            )
            Spacer(minLength: 0)
            Text("Revenu du foyer sans les ventes d'actions (salaires après abattement de 10 %, autres revenus). Pour une année passée, il figure sur l'avis d'imposition, comme les réductions, les crédits et le prélèvement à la source.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BasesCard: View {
    let result: TaxResult
    let rules: TaxRules

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AmountRow("Gain d'acquisition", result.acquisitionGainGross, note: "valeur au vesting")
            if result.lossesOnAcquisitionGain > 0 {
                AmountRow("Moins-values imputées", result.lossesOnAcquisitionGain, style: .deduction)
            }
            AmountRow("Gain d'acquisition imposable", result.acquisitionGain, style: .subtotal)
            AmountRow("jusqu'à \(Fmt.eurPublic(rules.acquisitionGainThreshold))", result.acquisitionGainUnderThreshold, style: .detail)
            AmountRow("abattement de \(Fmt.pct(rules.acquisitionGainAllowance))", result.allowance, style: .deduction)
            if result.acquisitionGainOverThreshold > 0 {
                AmountRow("au-delà, imposé comme un salaire", result.acquisitionGainOverThreshold, style: .detail)
            }
            Divider()
            AmountRow("Plus-value de cession", result.capitalGainGross)
            if result.carriedLossesUsed > 0 {
                AmountRow("Moins-values reportées", result.carriedLossesUsed, style: .deduction)
            }
            AmountRow("Plus-value imposable", result.capitalGain, style: .subtotal)
            Spacer(minLength: 0)
            Text("RFR estimé avec les ventes : \(Fmt.eur(result.estimatedRFR))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct TaxesCard: View {
    let result: TaxResult
    let rules: TaxRules

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AmountRow("Impôt sur le revenu au barème", result.progressiveTax,
                      note: "tranche marginale de \(Fmt.pct(result.marginalRate))")
            AmountRow("Impôt sur la plus-value", result.flatTax, note: "taux forfaitaire de \(Fmt.pct(rules.flatTaxIncomeRate))")
            AmountRow("Impôt sur le revenu", result.incomeTax, style: .subtotal)
            Divider()
            AmountRow("Prélèvements sociaux (patrimoine)", result.socialPatrimony, style: .detail)
            if result.socialActivity > 0 {
                AmountRow("Prélèvements sociaux (activité)", result.socialActivity, style: .detail)
            }
            if result.salaryContribution > 0 {
                AmountRow("Contribution salariale", result.salaryContribution, style: .detail)
            }
            AmountRow("Prélèvements sociaux", result.socialCharges, style: .subtotal)
            if result.cehr > 0 || result.cdhr > 0 {
                Divider()
                if result.cehr > 0 { AmountRow("CEHR", result.cehr, note: "contribution exceptionnelle") }
                if result.cdhr > 0 { AmountRow("CDHR (estimation)", result.cdhr, note: "contribution différentielle") }
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text("Total")
                    .font(.title3.weight(.bold))
                Spacer()
                Text(Fmt.eur(result.totalTax))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.red)
            }
            Spacer(minLength: 0)
            Text("Impôt sur le revenu calculé par différence, avec et sans les ventes. Non pris en compte : CSG déductible l'année suivante, lissage de la CEHR, option pour le barème sur la plus-value.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SalesCard: View {
    let sales: [Sale]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sales.isEmpty {
                Text("Aucune vente cette année : le calcul est vide.")
                    .foregroundStyle(.secondary)
            }
            ForEach(sales) { sale in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fmt.longDate(sale.saleDate)).fontWeight(.medium)
                        if sale.isIncomplete {
                            Text("\(Fmt.qty(sale.totalRawQuantity)) actions · cours ou taux à compléter")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text("\(Fmt.qty(sale.totalRawQuantity)) actions à \(Fmt.usd(sale.priceUSD)) · \(Fmt.rate(sale.eurPerUsd)) € / $")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !sale.isIncomplete {
                        Text(Fmt.eur(sale.grossProceedsEUR)).monospacedDigit()
                    }
                }
            }
        }
    }
}

private struct DeclarationCard: View {
    let result: TaxResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BoxRow(box: "1TZ", label: "Gain d'acquisition après abattement", value: result.declarationGainAfterAllowance)
            BoxRow(box: "1WZ", label: "Abattement", value: result.declarationAllowance)
            if result.acquisitionGainOverThreshold > 0 {
                BoxRow(box: "Salaires", label: "Fraction au-delà de 300 000 €", value: result.acquisitionGainOverThreshold)
            }
            BoxRow(box: "3VG", label: "Plus-value de cession", value: result.capitalGain)
            Spacer(minLength: 0)
            Text("Déclaration 2042-C : vérifie les numéros de case dans la notice de l'année.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BoxRow: View {
    let box: String
    let label: String
    let value: Decimal

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(box)
                .font(.callout.weight(.semibold).monospaced())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(.tint)
            Text(label)
            Spacer()
            Text(Fmt.eur(value))
                .monospacedDigit()
                .fontWeight(.semibold)
                .textSelection(.enabled)
        }
    }
}

private struct ParametersCard: View {
    let rules: TaxRules
    let stored: TaxYearParameters?
    let onEdit: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 36) {
            parameter("Barème", rules.brackets.map { Fmt.pct($0.rate) }.joined(separator: " · "))
            parameter("Quotient familial", "\(Fmt.eurPublic(rules.quotientCapPerHalfPart)) / demi-part")
            parameter("Prélèvements sociaux", "\(Fmt.pct(rules.socialRatePatrimony)) patrimoine · \(Fmt.pct(rules.socialRateActivity)) activité")
            parameter("Plus-value", "\(Fmt.pct(rules.flatTaxIncomeRate)) + prélèvements")
            parameter("CDHR", rules.cdhrRate.map { Fmt.pct($0) } ?? "non applicable")
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 6) {
                Button(action: onEdit) {
                    Label("Modifier…", systemImage: "slider.horizontal.3")
                        .labelStyle(.titleAndIcon)
                }
                if rules.isProvisional {
                    Label("Provisoires : reprises de l'année précédente", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if let stored {
                    Text("Modifiés le \(Fmt.date(stored.updatedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func parameter(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .monospacedDigit()
                .lineLimit(2)
        }
        .layoutPriority(-1)
    }
}

/// Estimation de l'avis d'imposition du foyer, à comparer avec le vrai.
private struct NoticeCard: View {
    let notice: NoticeEstimate
    let year: Int
    let reference: NoticeReference?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AmountRow("Impôt au barème", notice.progressiveTax,
                      note: "revenu imposable de \(Fmt.eur(notice.taxableIncome)), ventes comprises")
            if notice.reductionsUsed > 0 {
                AmountRow("Réductions d'impôt", notice.reductionsUsed, style: .deduction,
                          note: notice.reductionsCapped ? "limitées à l'impôt au barème" : nil)
            }
            AmountRow("Impôt proportionnel (12,8 %)", notice.flatTax, note: "plus-value et autres revenus de capitaux")
            if notice.credits > 0 {
                AmountRow("Crédits d'impôt", notice.credits, style: .deduction)
            }
            if notice.highIncomeContributions > 0 {
                AmountRow("CEHR et CDHR", notice.highIncomeContributions)
            }
            AmountRow("Impôt sur le revenu net", notice.netIncomeTax, style: .subtotal)
            AmountRow("Prélèvements sociaux", notice.socialCharges)
            AmountRow("Prélèvement à la source déjà payé", notice.withholdingPaid, style: .deduction)
            if notice.advances > 0 {
                AmountRow("Avances perçues sur les crédits", notice.advances, note: "rajoutées au solde")
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text(notice.balance >= 0 ? "Solde à payer" : "Remboursement")
                    .font(.title3.weight(.bold))
                Spacer()
                Text(Fmt.eur(abs(notice.balance)))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(notice.balance >= 0 ? .red : .green)
            }
            if let due = reference?.totalDue {
                Text("Avis réel : \(Fmt.eur(due)) restant à payer (écart \(Fmt.eur(notice.balance - due)))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                Text("prélevé à partir de septembre \(String(year + 1))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text("Calcul à partir des cases saisies dans Revenus du foyer. Non pris en compte : décote, acomptes, réductions réintégrées dans la CDHR.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Foyer décrit par les cases de la déclaration (écran Revenus du foyer).
private struct HouseholdFromDeclaration: View {
    let household: Household
    @Bindable var profile: TaxYearProfile

    var body: some View {
        let declaration = household.declaration ?? DeclarationSummary()
        VStack(alignment: .leading, spacing: 8) {
            AmountRow("Revenu imposable hors ventes", household.netTaxableIncome, style: .subtotal,
                      note: "salaires après abattement de 10 %, charges déduites")
            if declaration.flatIncome > 0 {
                AmountRow("Revenus de capitaux à 12,8 %", declaration.flatIncome)
            }
            AmountRow("Prélèvement à la source", declaration.withholding)
            LabeledContent("Parts", value: Fmt.number(household.parts))
            LabeledContent("Situation", value: household.isCouple ? "imposition commune" : "personne seule")
            DecimalField(
                label: "Moins-values reportables",
                value: Binding(get: { profile.carriedLosses }, set: { profile.carriedLosses = $0 ?? 0 }),
                unit: "€"
            )
            Spacer(minLength: 0)
            Text("D'après les \(profile.boxes.count) cases saisies dans l'écran Revenus du foyer, où tu peux les modifier.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Option pour le système du quotient : conditions et économie possible.
private struct QuotientCard: View {
    @Bindable var profile: TaxYearProfile
    let estimate: QuotientEstimate

    var body: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Revenus nets imposables des 3 années précédentes")
                    .font(.callout.weight(.medium))
                DecimalField(label: "Revenu \(String(profile.year - 1))", value: $profile.priorIncome1, unit: "€")
                DecimalField(label: "Revenu \(String(profile.year - 2))", value: $profile.priorIncome2, unit: "€")
                DecimalField(label: "Revenu \(String(profile.year - 3))", value: $profile.priorIncome3, unit: "€")
                Text("Le « revenu net imposable » de chaque avis d'imposition, ventes comprises.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 10) {
                Text("Conditions")
                    .font(.callout.weight(.medium))
                condition(
                    met: estimate.exceedsAverage,
                    title: "Gain supérieur à la moyenne des 3 années",
                    detail: estimate.averagePriorIncome.map {
                        "\(Fmt.eur(estimate.exceptionalIncome)) pour une moyenne de \(Fmt.eur($0))"
                    } ?? "Saisis les 3 revenus pour vérifier."
                )
                condition(
                    met: nil,
                    title: "Revenu non susceptible d'être perçu chaque année",
                    detail: "À apprécier. Le tribunal administratif de Paris l'a admis pour un plan ponctuel (30 mai 2023). Des attributions ou des ventes régulières jouent contre, et l'administration le refuse souvent : c'est une réclamation à argumenter."
                )
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 8) {
                Text("Impôt au barème sur le gain d'acquisition")
                    .font(.callout.weight(.medium))
                AmountRow("Sans le quotient", estimate.taxWithout)
                AmountRow("Avec le quotient", estimate.taxWith)
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text("Économie possible")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Text(Fmt.eur(estimate.savings))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.green)
                }
                Text("Non incluse dans les totaux ci-dessus. Les prélèvements sociaux, la CEHR et la CDHR ne changent pas.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func condition(met: Bool?, title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: met == true ? "checkmark.circle.fill" : met == false ? "xmark.circle.fill" : "questionmark.circle.fill")
                .foregroundStyle(met == true ? Color.green : met == false ? Color.red : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
