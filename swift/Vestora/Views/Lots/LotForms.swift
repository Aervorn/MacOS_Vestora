import SwiftData
import SwiftUI

/// Création ou modification d'une attribution.
struct GrantForm: View {
    let grant: Grant?

    @Environment(\.modelContext) private var context
    @State private var grantDate = Date.now
    @State private var grantNumber = ""
    @State private var shares: Decimal?
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        FormSheet(
            title: grant == nil ? "Nouvelle attribution" : "Modifier l'attribution",
            canSave: (shares ?? 0) > 0,
            onSave: save
        ) {
            DatePicker("Date d'attribution", selection: $grantDate, displayedComponents: .date)
            TextField("Numéro d'attribution", text: $grantNumber, prompt: Text("Grant ID du broker, ex. 123456"))
            DecimalField(label: "Actions attribuées", value: $shares, unit: "actions", prompt: "ex. 400")
            TextField("Note", text: $note, prompt: Text("facultatif"))
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let grant else { return }
        grantDate = grant.grantDate
        grantNumber = grant.grantNumber
        shares = grant.sharesGranted
        note = grant.note
    }

    private func save() {
        guard let shares else { return }
        let id = grantNumber.trimmingCharacters(in: .whitespaces)
        if let grant {
            grant.grantDate = grantDate
            grant.grantNumber = id
            grant.sharesGranted = shares
            grant.note = note
        } else {
            context.insert(Grant(grantDate: grantDate, sharesGranted: shares, grantNumber: id, note: note))
        }
        try? context.save()
    }
}

/// Création ou modification d'un vesting.
struct LotForm: View {
    let grant: Grant?
    let lot: VestLot?

    @Environment(\.modelContext) private var context
    @State private var vestDate = Date.now
    @State private var quantity: Decimal?
    @State private var fmvUSD: Decimal?
    @State private var eurPerUsd: Decimal?
    @State private var loaded = false

    private var pricesAreConsistent: Bool {
        switch (fmvUSD, eurPerUsd) {
        case (nil, nil): true
        case let (fmv?, rate?): fmv > 0 && rate > 0
        default: false
        }
    }

    private var canSave: Bool { (quantity ?? 0) > 0 && pricesAreConsistent }

    var body: some View {
        FormSheet(title: lot == nil ? "Nouveau vesting" : "Modifier le vesting", canSave: canSave, onSave: save) {
            Section {
                DatePicker("Date de vesting", selection: $vestDate, displayedComponents: .date)
                DecimalField(label: "Quantité acquise", value: $quantity, unit: "actions")
            }
            Section {
                DecimalField(label: "Cours au vesting", value: $fmvUSD, unit: "$")
                DecimalField(label: "Taux de change", value: $eurPerUsd, unit: "€ / $", prompt: "ex. 0,8712")
                if let fmv = fmvUSD, let rate = eurPerUsd, fmv > 0, rate > 0 {
                    LabeledContent("Valeur au vesting") {
                        Text("\(Fmt.eurPublic(fmv * rate)) par action · \(Fmt.eur((quantity ?? 0) * fmv * rate)) au total")
                            .monospacedDigit()
                    }
                }
            } footer: {
                Text("Valeurs en actions d'aujourd'hui, comme les affiche ton broker. Le taux est le nombre d'euros pour 1 $. Laisse le cours et le taux vides pour un vesting à venir.")
                    .foregroundStyle(.secondary)
            }
            if lot?.hasSales == true {
                Text("Ce lot a déjà été vendu en partie : une modification change le calcul de ces ventes.")
                    .foregroundStyle(.orange)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let lot else { return }
        vestDate = lot.vestDate
        quantity = lot.rawQuantity
        fmvUSD = lot.fmvUSD
        eurPerUsd = lot.eurPerUsd
    }

    private func save() {
        guard let quantity else { return }
        let target: VestLot
        if let lot {
            target = lot
            target.vestDate = vestDate
            target.rawQuantity = quantity
        } else {
            target = VestLot(vestDate: vestDate, rawQuantity: quantity)
            context.insert(target)
            target.grant = grant
        }
        if target.fmvUSD != fmvUSD || target.eurPerUsd != eurPerUsd {
            target.fxSource = .manual
        }
        target.fmvUSD = fmvUSD
        target.eurPerUsd = eurPerUsd
        try? context.save()
    }
}

/// Création en une fois des vestings d'une attribution :
/// un premier vesting (par défaut 25 % un an après l'attribution), puis des vestings trimestriels.
struct ScheduleForm: View {
    let grant: Grant

    @Environment(\.modelContext) private var context
    @State private var firstDate = Date.now
    @State private var firstSharePercent: Decimal? = 25
    @State private var quarterlyCount = 12
    @State private var total: Decimal?
    @State private var loaded = false

    private var entries: [VestingSchedule.Entry] {
        VestingSchedule.make(
            total: total ?? 0,
            firstVestDate: firstDate,
            firstShare: (firstSharePercent ?? 0) / 100,
            quarterlyCount: quarterlyCount
        )
    }

    private var existingDays: Set<Date> {
        Set(grant.lots.map { Calendar.current.startOfDay(for: $0.vestDate) })
    }

    private var newEntries: [VestingSchedule.Entry] {
        entries.filter { !existingDays.contains(Calendar.current.startOfDay(for: $0.date)) }
    }

    var body: some View {
        FormSheet(title: "Calendrier de vesting", canSave: !newEntries.isEmpty, onSave: save) {
            Section {
                DecimalField(label: "Actions à répartir", value: $total, unit: "actions")
                DatePicker("Premier vesting", selection: $firstDate, displayedComponents: .date)
                DecimalField(label: "Part du premier vesting", value: $firstSharePercent, unit: "%")
                Stepper("Vestings trimestriels ensuite : \(quarterlyCount)", value: $quarterlyCount, in: 0...40)
            } footer: {
                Text("Le broker arrondit les quantités à sa façon : vérifie-les ensuite et corrige-les au besoin. Les cours et les taux se complètent au fil des vestings.")
                    .foregroundStyle(.secondary)
            }
            if !entries.isEmpty {
                Section("Aperçu") {
                    ForEach(entries, id: \.date) { entry in
                        LabeledContent(Fmt.date(entry.date)) {
                            HStack {
                                if existingDays.contains(Calendar.current.startOfDay(for: entry.date)) {
                                    Text("existe déjà").foregroundStyle(.secondary)
                                }
                                Text("\(Fmt.qty(entry.quantity)) actions").monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .frame(minHeight: 560)
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        total = grant.sharesGranted - grant.lotsTotal
        firstDate = Calendar.current.date(byAdding: .year, value: 1, to: grant.grantDate) ?? grant.grantDate
    }

    private func save() {
        for entry in newEntries {
            let lot = VestLot(vestDate: entry.date, rawQuantity: entry.quantity)
            context.insert(lot)
            lot.grant = grant
        }
        try? context.save()
    }
}
