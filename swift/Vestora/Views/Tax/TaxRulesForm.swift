import SwiftData
import SwiftUI

/// Modification des paramètres fiscaux d'une année. Les taux se saisissent en pourcentage.
struct TaxRulesForm: View {
    let year: Int
    let initial: TaxRules

    @Environment(\.modelContext) private var context
    @Query private var parameters: [TaxYearParameters]

    /// Tranche en cours de saisie : plafond en €, taux en %.
    private struct BracketDraft: Identifiable {
        let id = UUID()
        var upTo: Decimal?
        var ratePercent: Decimal?
    }

    @State private var brackets: [BracketDraft] = []
    @State private var quotientCap: Decimal?
    @State private var threshold: Decimal?
    @State private var allowancePercent: Decimal?
    @State private var socialPatrimonyPercent: Decimal?
    @State private var socialActivityPercent: Decimal?
    @State private var salaryContributionPercent: Decimal?
    @State private var flatTaxPercent: Decimal?
    @State private var cdhrEnabled = false
    @State private var cdhrPercent: Decimal?
    @State private var loaded = false
    @State private var official: OfficialBareme.Result?
    @State private var officialMessage: String?
    @State private var checking = false

    private var stored: TaxYearParameters? { parameters.first { $0.year == year } }

    var body: some View {
        FormSheet(title: "Paramètres fiscaux \(String(year))", canSave: canSave, sensitive: false, onSave: save) {
            Section {
                HStack {
                    Button {
                        Task { await checkOfficial() }
                    } label: {
                        Label("Vérifier sur service-public.gouv.fr", systemImage: "checkmark.shield")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(checking)
                    if checking { ProgressView().controlSize(.small) }
                    Spacer()
                    if let official, official.year == year, !matchesDrafts(official.brackets) {
                        Button("Reprendre ce barème") { loadBrackets(official.brackets) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                if let officialMessage {
                    Text(officialMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Barème officiel")
            }

            Section {
                ForEach($brackets) { $bracket in
                    let isLast = bracket.id == brackets.last?.id
                    HStack {
                        if isLast {
                            Text("Au-delà").frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            TextField("Jusqu'à", value: $bracket.upTo, format: InputFormat.decimal, prompt: Text("plafond"))
                                .multilineTextAlignment(.trailing)
                            Text("€").foregroundStyle(.secondary)
                        }
                        TextField("Taux", value: $bracket.ratePercent, format: InputFormat.decimal, prompt: Text("taux"))
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                        Text("%").foregroundStyle(.secondary)
                        Button {
                            brackets.removeAll { $0.id == bracket.id }
                        } label: {
                            Label("Supprimer", systemImage: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Supprimer la tranche")
                        .disabled(brackets.count <= 1)
                    }
                    .labelsHidden()
                }
                Button {
                    brackets.insert(BracketDraft(upTo: nil, ratePercent: nil), at: max(brackets.count - 1, 0))
                } label: {
                    Label("Ajouter une tranche", systemImage: "plus.circle")
                }
                DecimalField(label: "Plafond du quotient familial", value: $quotientCap, unit: "€ / ½ part")
            } header: {
                Text("Barème de l'impôt sur le revenu (par part)")
            }

            Section("Gain d'acquisition") {
                DecimalField(label: "Seuil annuel", value: $threshold, unit: "€")
                DecimalField(label: "Abattement sous le seuil", value: $allowancePercent, unit: "%")
                DecimalField(label: "Contribution salariale au-delà", value: $salaryContributionPercent, unit: "%")
            }

            Section("Taux") {
                DecimalField(label: "Prélèvements sociaux (patrimoine)", value: $socialPatrimonyPercent, unit: "%")
                DecimalField(label: "Prélèvements sociaux (activité)", value: $socialActivityPercent, unit: "%")
                DecimalField(label: "Impôt forfaitaire sur la plus-value", value: $flatTaxPercent, unit: "%")
                Toggle("Contribution différentielle (CDHR)", isOn: $cdhrEnabled)
                if cdhrEnabled {
                    DecimalField(label: "Taux minimal d'imposition", value: $cdhrPercent, unit: "%")
                }
            }

            Section {
                HStack {
                    Button("Revenir aux valeurs par défaut") { load(TaxRules.defaults(for: year)) }
                    Spacer()
                }
            } footer: {
                Text("Les seuils de la CEHR (250 000 € / 500 000 € pour une personne seule, le double pour un couple) ne sont pas modifiables ici.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 560, minHeight: 620)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            load(initial)
        }
    }

    private var canSave: Bool {
        guard !brackets.isEmpty, brackets.allSatisfy({ $0.ratePercent != nil }) else { return false }
        // Plafonds renseignés et croissants, sauf la dernière tranche.
        let caps = brackets.dropLast().map(\.upTo)
        guard caps.allSatisfy({ $0 != nil }) else { return false }
        let values = caps.compactMap { $0 }
        guard zip(values, values.dropFirst()).allSatisfy({ $0 < $1 }) else { return false }
        return quotientCap != nil && threshold != nil && allowancePercent != nil
            && socialPatrimonyPercent != nil && socialActivityPercent != nil
            && salaryContributionPercent != nil && flatTaxPercent != nil
            && (!cdhrEnabled || cdhrPercent != nil)
    }

    /// Lit le barème publié sur service-public.gouv.fr et le compare aux tranches saisies.
    private func checkOfficial() async {
        checking = true
        defer { checking = false }
        do {
            var request = URLRequest(url: OfficialBareme.url)
            request.timeoutInterval = 20
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let result = OfficialBareme.parse(html: String(decoding: data, as: UTF8.self)) else {
                officialMessage = "Le barème n'a pas été reconnu sur la page : sa présentation a peut-être changé."
                return
            }
            official = result
            let summary = result.brackets.map { bracket in
                bracket.upTo.map { "\(Fmt.pct(bracket.rate)) jusqu'à \(Fmt.eurPublic($0))" } ?? "\(Fmt.pct(bracket.rate)) au-delà"
            }.joined(separator: " · ")
            if result.year != year {
                officialMessage = "La page donne le barème des revenus \(String(result.year)), pas celui de \(String(year)) : \(summary)."
            } else if matchesDrafts(result.brackets) {
                officialMessage = "Le barème saisi est identique au barème officiel des revenus \(String(year))."
            } else {
                officialMessage = "Barème officiel des revenus \(String(year)) : \(summary)."
            }
        } catch {
            officialMessage = "Page inaccessible : \(error.localizedDescription)"
        }
    }

    private func matchesDrafts(_ official: [TaxBracket]) -> Bool {
        guard official.count == brackets.count else { return false }
        return zip(official, brackets).enumerated().allSatisfy { index, pair in
            let (bracket, draft) = pair
            let isLast = index == brackets.count - 1
            return (isLast || bracket.upTo == draft.upTo) && bracket.rate * 100 == (draft.ratePercent ?? -1)
        }
    }

    private func loadBrackets(_ official: [TaxBracket]) {
        brackets = official.map { BracketDraft(upTo: $0.upTo, ratePercent: $0.rate * 100) }
        officialMessage = "Barème officiel repris : pense à enregistrer."
    }

    private func load(_ rules: TaxRules) {
        brackets = rules.brackets.map { BracketDraft(upTo: $0.upTo, ratePercent: $0.rate * 100) }
        quotientCap = rules.quotientCapPerHalfPart
        threshold = rules.acquisitionGainThreshold
        allowancePercent = rules.acquisitionGainAllowance * 100
        socialPatrimonyPercent = rules.socialRatePatrimony * 100
        socialActivityPercent = rules.socialRateActivity * 100
        salaryContributionPercent = rules.salaryContributionRate * 100
        flatTaxPercent = rules.flatTaxIncomeRate * 100
        cdhrEnabled = rules.cdhrRate != nil
        cdhrPercent = (rules.cdhrRate ?? Decimal(string: "0.20")!) * 100
    }

    private func save() {
        var rules = initial
        rules.year = year
        rules.brackets = brackets.enumerated().map { index, draft in
            TaxBracket(upTo: index == brackets.count - 1 ? nil : draft.upTo, rate: (draft.ratePercent ?? 0) / 100)
        }
        rules.quotientCapPerHalfPart = quotientCap ?? 0
        rules.acquisitionGainThreshold = threshold ?? 0
        rules.acquisitionGainAllowance = (allowancePercent ?? 0) / 100
        rules.socialRatePatrimony = (socialPatrimonyPercent ?? 0) / 100
        rules.socialRateActivity = (socialActivityPercent ?? 0) / 100
        rules.salaryContributionRate = (salaryContributionPercent ?? 0) / 100
        rules.flatTaxIncomeRate = (flatTaxPercent ?? 0) / 100
        rules.cdhrRate = cdhrEnabled ? (cdhrPercent ?? 0) / 100 : nil
        // Des paramètres revus à la main ne sont plus « provisoires ».
        rules.isProvisional = false

        if let stored {
            stored.rules = rules
        } else {
            context.insert(TaxYearParameters(rules: rules))
        }
        try? context.save()
    }
}
