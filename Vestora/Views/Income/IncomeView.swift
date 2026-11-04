import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Revenus du foyer, année par année : cases de la déclaration (saisies ou importées du PDF),
/// ce que l'app en déduit, et comparaison avec l'avis d'imposition.
struct IncomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TaxYearProfile.year) private var profiles: [TaxYearProfile]
    @Query private var parameters: [TaxYearParameters]
    @Query(sort: \Sale.saleDate) private var sales: [Sale]
    @Query(sort: \CorporateAction.date) private var actions: [CorporateAction]

    @State private var year = Calendar.current.component(.year, from: .now) - 1
    @State private var importKind: ImportKind?
    @State private var showingImporter = false
    @State private var pendingDeclaration: PendingDeclaration?
    @State private var pendingNotice: PendingNotice?
    @State private var importError: String?

    enum ImportKind { case declaration, notice }

    struct PendingDeclaration: Identifiable {
        let id = UUID()
        var year: Int
        var result: DeclarationImport.Result
    }

    struct PendingNotice: Identifiable {
        let id = UUID()
        var year: Int
        var reference: NoticeReference
    }

    private var years: [Int] {
        let current = Calendar.current.component(.year, from: .now)
        // Années futures : seulement si la fiche contient déjà des cases.
        var set = Set(profiles.filter { $0.year <= current || !$0.boxes.isEmpty }.map(\.year))
        set.formUnion(sales.map { TaxYear.year(of: $0.saleDate) })
        set.formUnion([current - 1, current])
        return set.sorted()
    }

    private var profile: TaxYearProfile? { profiles.first { $0.year == year } }
    private var rules: TaxRules { parameters.first { $0.year == year }?.rules ?? TaxRules.defaults(for: year) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Revenus du foyer \(String(year))")
                        .font(.largeTitle.weight(.semibold))
                    Spacer()
                    YearButtons(years: years, selection: $year)
                }
                Text("Les cases de ta déclaration, hors ventes d'actions : l'app calcule elle-même les abattements, réductions et crédits qu'elles donnent.")
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        importKind = .declaration
                        showingImporter = true
                    } label: {
                        Label("Importer la déclaration…", systemImage: "doc.badge.arrow.up")
                            .labelStyle(.titleAndIcon)
                            .font(.title3)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    Button {
                        importKind = .notice
                        showingImporter = true
                    } label: {
                        Label("Importer l'avis d'imposition…", systemImage: "envelope.open")
                            .labelStyle(.titleAndIcon)
                            .font(.title3)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                if let importError {
                    Label(importError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                if let profile {
                    content(profile)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Revenus du foyer")
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.pdf]) { result in
            handleImport(result)
        }
        .sheet(item: $pendingDeclaration) { pending in
            DeclarationImportSheet(pending: pending, existing: profiles.first { $0.year == pending.year }?.boxes ?? []) { replace in
                applyDeclaration(pending, replace: replace)
            }
        }
        .sheet(item: $pendingNotice) { pending in
            NoticeImportSheet(pending: pending) { applyNotice(pending) }
        }
        .onAppear { ensureProfile(year) }
        .onChange(of: year) { ensureProfile(year) }
    }

    @ViewBuilder
    private func content(_ profile: TaxYearProfile) -> some View {
        let rules = self.rules
        let summary = DeclarationSummary.compute(boxes: profile.boxes, rules: rules)
        let household = profile.household(rules: rules)
        let preparation = TaxYear.prepare(sales: sales.map(\.saleFacts), year: year, splits: actions.splitEvents)
        let result = TaxEngine.compute(sales: preparation.shares, household: household, rules: rules)
        let notice = TaxEngine.notice(for: result, household: household, rules: rules)

        Grid(horizontalSpacing: 20, verticalSpacing: 20) {
            GridRow {
                PanelCard("Foyer", systemImage: "person.2", role: .input) {
                    HouseholdCard(
                        profile: profile,
                        estimate1: profile.priorReferenceIncome1 == nil ? estimatedReferenceIncome(year - 1) : nil,
                        estimate2: profile.priorReferenceIncome2 == nil ? estimatedReferenceIncome(year - 2) : nil
                    )
                }
                PanelCard("Ce que l'app en déduit", systemImage: "function", role: .result) {
                    SummaryCard(summary: summary, notice: notice, rules: rules)
                }
                PanelCard("Comparaison avec l'avis", systemImage: "checkmark.seal", role: .result) {
                    ComparisonCard(notice: notice, reference: profile.noticeReference,
                                   hasSales: !preparation.shares.isEmpty)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)

        PanelCard("Cases de la déclaration", systemImage: "list.bullet.rectangle", role: .input) {
            BoxesEditor(profile: profile)
        }
    }

    // MARK: - Fiches par année

    private func profileFor(_ year: Int) -> TaxYearProfile {
        if let existing = profiles.first(where: { $0.year == year }) { return existing }
        let new = TaxYearProfile(year: year)
        if let previous = profiles.filter({ $0.year < year }).max(by: { $0.year < $1.year }) {
            new.parts = previous.parts
            new.isCouple = previous.isCouple
            new.children = previous.children
        }
        context.insert(new)
        try? context.save()
        return new
    }

    private func ensureProfile(_ year: Int) {
        _ = profileFor(year)
        autofillReferenceIncomes()
    }

    /// Reprend le revenu fiscal de référence des avis déjà importés dans les fiches des deux années suivantes,
    /// quand il n'a pas été saisi.
    private func autofillReferenceIncomes() {
        var changed = false
        for profile in profiles {
            if profile.priorReferenceIncome1 == nil,
               let rfr = profiles.first(where: { $0.year == profile.year - 1 })?.noticeReference?.referenceIncome {
                profile.priorReferenceIncome1 = rfr
                changed = true
            }
            if profile.priorReferenceIncome2 == nil,
               let rfr = profiles.first(where: { $0.year == profile.year - 2 })?.noticeReference?.referenceIncome {
                profile.priorReferenceIncome2 = rfr
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    /// Revenu fiscal de référence calculé par l'app pour une année dont les cases sont saisies.
    private func estimatedReferenceIncome(_ year: Int) -> Decimal? {
        guard let profile = profiles.first(where: { $0.year == year }), !profile.boxes.isEmpty else { return nil }
        let rules = parameters.first { $0.year == year }?.rules ?? TaxRules.defaults(for: year)
        let household = profile.household(rules: rules)
        let preparation = TaxYear.prepare(sales: sales.map(\.saleFacts), year: year, splits: actions.splitEvents)
        let result = TaxEngine.compute(sales: preparation.shares, household: household, rules: rules)
        return result.estimatedRFR.rounded(0)
    }

    // MARK: - Import

    private func handleImport(_ result: Result<URL, Error>) {
        importError = nil
        guard case let .success(url) = result else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let text = PDFText.layoutText(of: url) else {
            importError = "Impossible de lire ce PDF."
            return
        }
        let detectedYear = Self.detectYear(in: text) ?? year
        switch importKind {
        case .declaration:
            var parsed = DeclarationImport.parse(text)
            if parsed.boxes.isEmpty, let plain = PDFText.plainText(of: url) {
                parsed = DeclarationImport.parse(plain)
            }
            guard !parsed.boxes.isEmpty || !parsed.skippedShareBoxes.isEmpty else {
                importError = "Aucune case trouvée : est-ce bien le récapitulatif de la déclaration en ligne ?"
                return
            }
            pendingDeclaration = PendingDeclaration(year: detectedYear, result: parsed)
        case .notice:
            // D'abord la lecture par position (intitulé et montant à la même hauteur), puis le texte.
            var reference = PDFText.lineFinder(for: url).map { NoticeImport.parse(lineFor: $0) } ?? NoticeReference()
            let fromText = NoticeImport.parse(text)
            reference.fill(from: fromText)
            guard reference.taxableIncome != nil || reference.referenceIncome != nil else {
                importError = "Aucun montant reconnu : est-ce bien un avis d'impôt sur le revenu ? Si oui, envoie-moi le texte copié depuis Aperçu pour que j'adapte la lecture."
                return
            }
            pendingNotice = PendingNotice(year: detectedYear, reference: reference)
        case nil:
            break
        }
    }

    /// « DÉCLARATION DES REVENUS 2024 » ou « sur les revenus de 2024 ».
    static func detectYear(in text: String) -> Int? {
        for pattern in [#"REVENUS\s+(20[0-9]{2})"#, #"revenus de\s+(20[0-9]{2})"#] {
            let regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            if let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                return Int(text[range])
            }
        }
        return nil
    }

    private func applyDeclaration(_ pending: PendingDeclaration, replace: Bool) {
        let profile = profileFor(pending.year)
        var boxes = replace ? [] : profile.boxes
        for box in pending.result.boxes {
            boxes.removeAll { $0.code == box.code }
            boxes.append(box)
        }
        profile.boxes = boxes
        if let advance = pending.result.advanceReceived { profile.advanceReceived = advance }
        if let children = pending.result.children { profile.children = children }
        try? context.save()
        autofillReferenceIncomes()
        year = pending.year
    }

    private func applyNotice(_ pending: PendingNotice) {
        let profile = profileFor(pending.year)
        profile.noticeReference = pending.reference
        if let parts = pending.reference.parts { profile.parts = parts }
        // Le RFR de l'année sert au lissage de la CEHR des deux années suivantes.
        // (les fiches des années suivantes existantes ; les autres le reprendront à leur création).
        try? context.save()
        autofillReferenceIncomes()
        year = pending.year
    }
}

// MARK: - Cadres

private struct YearButtons: View {
    let years: [Int]
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(years, id: \.self) { year in
                Button {
                    selection = year
                } label: {
                    Text(String(year))
                        .font(.callout.weight(year == selection ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .foregroundStyle(year == selection ? Color.white : Color.primary)
                        .background(year == selection ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct HouseholdCard: View {
    @Bindable var profile: TaxYearProfile
    /// Estimations de l'app, proposées quand le revenu fiscal de référence manque.
    var estimate1: Decimal?
    var estimate2: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DecimalField(label: "Nombre de parts",
                         value: Binding(get: { profile.parts }, set: { profile.parts = max($0 ?? 1, 1) }),
                         unit: "parts")
            Toggle("Couple soumis à imposition commune", isOn: $profile.isCouple)
            Stepper("Enfants à charge : \(profile.children)", value: $profile.children, in: 0...12)
            DecimalField(label: "Avance de 60 % reçue en janvier",
                         value: Binding(get: { profile.advanceReceived }, set: { profile.advanceReceived = $0 ?? 0 }),
                         unit: "€")
            Divider()
            Text("Revenu fiscal de référence des années précédentes")
                .font(.callout.weight(.medium))
            DecimalField(label: "Année \(String(profile.year - 1))", value: $profile.priorReferenceIncome1, unit: "€")
            if let estimate1 {
                suggestion(estimate1) { profile.priorReferenceIncome1 = estimate1 }
            }
            DecimalField(label: "Année \(String(profile.year - 2))", value: $profile.priorReferenceIncome2, unit: "€")
            if let estimate2 {
                suggestion(estimate2) { profile.priorReferenceIncome2 = estimate2 }
            }
            Spacer(minLength: 0)
            Text("Le revenu fiscal de référence des deux années précédentes sert au lissage de la contribution sur les hauts revenus. Il se remplit seul avec les avis importés ; sinon, l'app propose son estimation à partir des cases de ces années.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func suggestion(_ value: Decimal, apply: @escaping () -> Void) -> some View {
        HStack {
            Text("Estimation de l'app : \(Fmt.eur(value))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Reprendre", action: apply)
                .controlSize(.small)
        }
    }
}

private struct SummaryCard: View {
    let summary: DeclarationSummary
    let notice: NoticeEstimate
    let rules: TaxRules

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if summary.salary1Gross > 0 {
                row("Salaires déclarant 1", summary.salary1Gross,
                    note: "abattement de 10 % : − \(Fmt.eur(summary.salary1Deduction))")
            }
            if summary.salary2Gross > 0 {
                row("Salaires déclarant 2", summary.salary2Gross,
                    note: "abattement de 10 % : − \(Fmt.eur(summary.salary2Deduction))")
            }
            if summary.otherIncome > 0 { row("Autres revenus au barème", summary.otherIncome) }
            if summary.deductions > 0 { row("Charges déductibles", -summary.deductions) }
            row("Revenu imposable hors ventes", summary.netTaxableIncome, bold: true)
            if summary.flatIncome > 0 {
                row("Revenus de capitaux à 12,8 %", summary.flatIncome,
                    note: "prélèvements sociaux sur \(Fmt.eur(summary.socialBase))")
            }
            Divider()
            if summary.donationsHardship + summary.donationsOther > 0 {
                row("Dons", summary.donationsHardship + summary.donationsOther, note: "réduction de 75 % ou 66 %")
            }
            if !summary.childcare.isEmpty {
                let retained = summary.childcare.reduce(Decimal(0)) { $0 + min($1, rules.childcareCapPerChild) }
                row("Frais de garde déclarés", summary.childcare.reduce(0, +),
                    note: "retenus \(Fmt.eur(retained)) (plafond de \(Fmt.eurPublic(rules.childcareCapPerChild)) par enfant), crédit de 50 %")
            }
            if summary.homeEmployment > 0 {
                row("Emploi à domicile", summary.homeEmployment, note: "crédit de 50 %")
            }
            row("Réductions retenues", notice.reductionsUsed)
            row("Crédits d'impôt", notice.credits, note: "garde, emploi à domicile, impôt étranger, prélèvement déjà versé")
            row("Prélèvement à la source payé", summary.withholding)
        }
    }

    private func row(_ label: String, _ value: Decimal, note: String? = nil, bold: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).fontWeight(bold ? .semibold : .regular)
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Fmt.eur(value)).monospacedDigit().fontWeight(bold ? .semibold : .regular)
        }
    }
}

private struct ComparisonCard: View {
    let notice: NoticeEstimate
    let reference: NoticeReference?
    let hasSales: Bool

    var body: some View {
        if let reference {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("").frame(maxWidth: .infinity, alignment: .leading)
                    Text("App").frame(width: 100, alignment: .trailing)
                    Text("Avis").frame(width: 100, alignment: .trailing)
                    Text("Écart").frame(width: 80, alignment: .trailing)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                row("Revenu imposable", notice.taxableIncome, reference.taxableIncome)
                row("Impôt au barème", notice.progressiveTax, reference.progressiveTax)
                row("Réductions", notice.reductionsUsed, reference.reductions)
                row("Impôt proportionnel", notice.flatTax, reference.flatTax)
                row("Impôt sur le revenu net", notice.netIncomeTax, reference.netIncomeTax)
                row("Prélèvements sociaux", notice.socialCharges, reference.socialCharges)
                row("Reste à payer", notice.balance, reference.totalDue, bold: true)
                row("Revenu fiscal de référence", notice.referenceIncome, reference.referenceIncome)
                Spacer(minLength: 0)
                Text(hasSales
                     ? "Les ventes d'actions sont calculées avec les cours de tes relevés : un écart sur le revenu imposable vient souvent de là (montants déclarés à l'époque différents)."
                     : "Aucune vente d'actions cette année-là.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .monospacedDigit()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Importe l'avis d'imposition de cette année pour comparer, ligne par ligne, le calcul de l'app avec le vrai.")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ label: String, _ app: Decimal, _ avis: Decimal?, bold: Bool = false) -> some View {
        let gap = avis.map { app.rounded(0) - $0 }
        let tolerance: Decimal = 2
        return HStack {
            Text(label).fontWeight(bold ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Fmt.eur(app.rounded(0))).frame(width: 100, alignment: .trailing)
            Text(avis.map { Fmt.eur($0) } ?? "—").frame(width: 100, alignment: .trailing)
            Group {
                if let gap {
                    if abs(gap) <= tolerance {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Text(Fmt.eur(gap)).foregroundStyle(.orange)
                    }
                } else {
                    Text("")
                }
            }
            .frame(width: 80, alignment: .trailing)
        }
        .font(.callout)
    }
}

// MARK: - Cases

private struct BoxesEditor: View {
    @Bindable var profile: TaxYearProfile

    @State private var newCode = ""
    @State private var newAmount: Decimal?
    @State private var newKind: BoxKind = .otherIncome
    @State private var newNote = ""

    private var grouped: [String: [DeclarationBox]] {
        Dictionary(grouping: profile.boxes) { $0.kind.section }
    }

    /// Sections non vides, dans l'ordre de la déclaration.
    private var sectionNames: [String] {
        let present = Set(grouped.keys)
        return BoxKind.allCases.map(\.section)
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .filter { present.contains($0) }
    }

    private var normalizedCode: String { newCode.trimmingCharacters(in: .whitespaces).uppercased() }
    private var isKnown: Bool { BoxCatalog.entry(for: normalizedCode) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if profile.boxes.isEmpty {
                Text("Aucune case. Importe ta déclaration (bouton en haut) ou ajoute les cases une à une.")
                    .foregroundStyle(.secondary)
            }
            ForEach(sectionNames, id: \.self) { section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach((grouped[section] ?? []).sorted { $0.code < $1.code }) { box in
                        row(box)
                    }
                }
            }

            Divider()

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField("Code", text: $newCode, prompt: Text("ex. 7UF"))
                    .frame(width: 70)
                    .textFieldStyle(.roundedBorder)
                Text(isKnown ? (BoxCatalog.entry(for: normalizedCode)?.label ?? "") : "")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isKnown, BoxCatalog.isValidCode(normalizedCode) {
                    TextField("Intitulé", text: $newNote, prompt: Text("intitulé"))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 180)
                    Menu(newKind.label) {
                        ForEach(BoxKind.allCases.filter { $0 != .shareSale }) { kind in
                            Button(kind.label) { newKind = kind }
                        }
                    }
                    .fixedSize()
                }
                TextField("Montant", value: $newAmount, format: InputFormat.decimal, prompt: Text("montant"))
                    .multilineTextAlignment(.trailing)
                    .privacyMasked()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                Text("€").foregroundStyle(.secondary)
                Button {
                    add()
                } label: {
                    Label("Ajouter la case", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(!BoxCatalog.isValidCode(normalizedCode) || newAmount == nil
                          || BoxCatalog.entry(for: normalizedCode)?.kind == .shareSale)
            }
            if BoxCatalog.entry(for: normalizedCode)?.kind == .shareSale {
                Text("Case de vente d'actions : l'app la calcule à partir de tes ventes, inutile de la saisir.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func row(_ box: DeclarationBox) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(box.code)
                .font(.callout.weight(.semibold).monospaced())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(.tint)
                .frame(width: 56, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(box.label)
                if BoxCatalog.entry(for: box.code) == nil {
                    Text(box.kind.label).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Montant", value: Binding(
                get: { box.amount },
                set: { newValue in update(box.code) { $0.amount = newValue } }
            ), format: InputFormat.decimal)
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .privacyMasked()
            .frame(width: 120)
            .monospacedDigit()
            Text("€").foregroundStyle(.secondary)
            Button(role: .destructive) {
                profile.boxes = profile.boxes.filter { $0.code != box.code }
            } label: {
                Label("Retirer", systemImage: "trash")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.borderless)
        }
    }

    private func update(_ code: String, _ change: (inout DeclarationBox) -> Void) {
        var boxes = profile.boxes
        guard let index = boxes.firstIndex(where: { $0.code == code }) else { return }
        change(&boxes[index])
        profile.boxes = boxes
    }

    private func add() {
        guard let amount = newAmount, BoxCatalog.isValidCode(normalizedCode) else { return }
        var boxes = profile.boxes.filter { $0.code != normalizedCode }
        var box = DeclarationBox(code: normalizedCode, amount: amount)
        if !isKnown {
            box.customKind = newKind
            box.note = newNote
        }
        boxes.append(box)
        profile.boxes = boxes
        newCode = ""
        newAmount = nil
        newNote = ""
    }
}

// MARK: - Aperçus d'import

private struct DeclarationImportSheet: View {
    let pending: IncomeView.PendingDeclaration
    let existing: [DeclarationBox]
    let onApply: (_ replace: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var replace = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Déclaration des revenus \(String(pending.year))")
                .font(.title2.weight(.semibold))
            Text("\(pending.result.boxes.count) cases trouvées. Vérifie-les avant de les enregistrer.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(pending.result.boxes) { box in
                        let previous = existing.first { $0.code == box.code }
                        HStack {
                            Text(box.code).font(.callout.weight(.semibold).monospaced()).frame(width: 50, alignment: .leading)
                            Text(box.label).frame(maxWidth: .infinity, alignment: .leading)
                            if let previous, previous.amount != box.amount {
                                Text("avant \(Fmt.eur(previous.amount))").font(.caption).foregroundStyle(.orange)
                            } else if previous == nil {
                                Text("nouvelle").font(.caption).foregroundStyle(.green)
                            }
                            Text(Fmt.eur(box.amount)).monospacedDigit().frame(width: 110, alignment: .trailing)
                        }
                    }
                }
            }
            .frame(minHeight: 200, maxHeight: 360)
            if !pending.result.skippedShareBoxes.isEmpty {
                Text("Écartées, car calculées à partir de tes ventes : "
                     + pending.result.skippedShareBoxes.map { "\($0.code) (\(Fmt.eur($0.amount)))" }.joined(separator: ", "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let advance = pending.result.advanceReceived {
                Text("Avance de 60 % reçue en janvier : \(Fmt.eur(advance))").font(.callout)
            }
            if let children = pending.result.children {
                Text("Enfants à charge : \(children)").font(.callout)
            }
            Toggle("Remplacer les cases déjà saisies pour \(String(pending.year))", isOn: $replace)
            HStack {
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    onApply(replace)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640)
    }
}

private struct NoticeImportSheet: View {
    let pending: IncomeView.PendingNotice
    let onApply: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let reference = pending.reference
        VStack(alignment: .leading, spacing: 12) {
            Text("Avis d'imposition sur les revenus \(String(pending.year))")
                .font(.title2.weight(.semibold))
            Text("Montants relevés, pour comparer avec le calcul de l'app :")
                .foregroundStyle(.secondary)
            Group {
                line("Revenu imposable", reference.taxableIncome)
                line("Impôt au barème", reference.progressiveTax)
                line("Réductions d'impôt", reference.reductions)
                line("Impôt proportionnel", reference.flatTax)
                line("Impôt sur le revenu net", reference.netIncomeTax)
                line("Prélèvements sociaux", reference.socialCharges)
                line("Reste à payer", reference.totalDue)
                line("Revenu fiscal de référence", reference.referenceIncome)
            }
            Text("Le revenu fiscal de référence sera aussi repris pour le lissage de la contribution sur les hauts revenus de \(String(pending.year + 1)) et \(String(pending.year + 2)).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    onApply()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func line(_ label: String, _ value: Decimal?) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value.map { Fmt.eur($0) } ?? "non trouvé")
                .monospacedDigit()
                .foregroundStyle(value == nil ? .orange : .primary)
        }
    }
}
