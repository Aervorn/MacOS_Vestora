import Foundation
import SwiftData

/// Passage entre la base SwiftData et le contenu d'une sauvegarde.
@MainActor
enum BackupSnapshot {
    /// Réglages sauvegardés (la clé Twelve Data reste dans le trousseau, hors archive).
    private enum Kind { case bool, int, string }

    private static var settingKeys: [(key: String, kind: Kind)] {
        [
            (AppPreferences.appearanceKey, .string),
            (AppPreferences.navigationKey, .string),
            (AppPreferences.lockKey, .bool),
            (MenuBarContent.visibleKey, .bool),
            (MenuBarContent.storageKey, .string),
            (MarketStore.intervalKey, .int),
            (NewsView.maxAgeKey, .int),
            (TrackedStock.symbolKey, .string),
            (TrackedStock.nameKey, .string),
        ]
    }

    // MARK: - Lecture

    static func make(from context: ModelContext, now: Date = .now) throws -> BackupPayload {
        let grants = try context.fetch(FetchDescriptor<Grant>())
            .sorted { ($0.grantDate, $0.uuid.uuidString) < ($1.grantDate, $1.uuid.uuidString) }
        let sales = try context.fetch(FetchDescriptor<Sale>())
            .sorted { ($0.saleDate, $0.uuid.uuidString) < ($1.saleDate, $1.uuid.uuidString) }
        let actions = try context.fetch(FetchDescriptor<CorporateAction>())
            .sorted { ($0.date, $0.uuid.uuidString) < ($1.date, $1.uuid.uuidString) }
        let profiles = try context.fetch(FetchDescriptor<TaxYearProfile>()).sorted { $0.year < $1.year }
        let parameters = try context.fetch(FetchDescriptor<TaxYearParameters>()).sorted { $0.year < $1.year }

        return BackupPayload(
            createdAt: now,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            grants: grants.map { record($0) },
            sales: sales.map { record($0) },
            corporateActions: actions.map {
                .init(uuid: $0.uuid, date: $0.date, ratio: ExactDecimal($0.ratio), note: $0.note)
            },
            taxProfiles: profiles.map { record($0) },
            taxParameters: parameters.map { .init(year: $0.year, rulesData: $0.rulesData, updatedAt: $0.updatedAt) },
            settings: readSettings()
        )
    }

    private static func record(_ grant: Grant) -> BackupPayload.GrantRecord {
        .init(
            uuid: grant.uuid, grantNumber: grant.grantNumber, grantDate: grant.grantDate,
            sharesGranted: ExactDecimal(grant.sharesGranted), note: grant.note,
            lots: grant.lots
                .sorted { ($0.vestDate, $0.uuid.uuidString) < ($1.vestDate, $1.uuid.uuidString) }
                .map { lot in
                    .init(uuid: lot.uuid, vestDate: lot.vestDate, rawQuantity: ExactDecimal(lot.rawQuantity),
                          fmvUSD: lot.fmvUSD.exact, eurPerUsd: lot.eurPerUsd.exact, fxSource: lot.fxSourceRaw)
                }
        )
    }

    private static func record(_ sale: Sale) -> BackupPayload.SaleRecord {
        .init(
            uuid: sale.uuid, saleDate: sale.saleDate, priceUSD: ExactDecimal(sale.priceUSD),
            eurPerUsd: ExactDecimal(sale.eurPerUsd), fxSource: sale.fxSourceRaw,
            feesUSD: ExactDecimal(sale.feesUSD), otherFeesEUR: ExactDecimal(sale.otherFeesEUR), note: sale.note,
            broker: sale.broker,
            repatriationEurPerUsd: sale.repatriationEurPerUsd.exact, repatriationDate: sale.repatriationDate,
            lines: sale.lines
                .sorted { $0.uuid.uuidString < $1.uuid.uuidString }
                .map { .init(uuid: $0.uuid, rawQuantity: ExactDecimal($0.rawQuantity), lotUUID: $0.lot?.uuid) }
        )
    }

    private static func record(_ profile: TaxYearProfile) -> BackupPayload.TaxProfileRecord {
        .init(
            year: profile.year,
            netTaxableIncome: ExactDecimal(profile.netTaxableIncome),
            parts: ExactDecimal(profile.parts),
            isCouple: profile.isCouple,
            carriedLosses: ExactDecimal(profile.carriedLosses),
            taxReductions: ExactDecimal(profile.taxReductions),
            taxCredits: ExactDecimal(profile.taxCredits),
            withholdingPaid: ExactDecimal(profile.withholdingPaid),
            priorIncome1: profile.priorIncome1.exact,
            priorIncome2: profile.priorIncome2.exact,
            priorIncome3: profile.priorIncome3.exact,
            boxesData: profile.boxesData,
            children: profile.children,
            advanceReceived: ExactDecimal(profile.advanceReceived),
            priorReferenceIncome1: profile.priorReferenceIncome1.exact,
            priorReferenceIncome2: profile.priorReferenceIncome2.exact,
            noticeData: profile.noticeData
        )
    }

    private static func readSettings() -> [String: SettingValue] {
        let defaults = UserDefaults.standard
        var settings: [String: SettingValue] = [:]
        for (key, kind) in settingKeys where defaults.object(forKey: key) != nil {
            switch kind {
            case .bool: settings[key] = .bool(defaults.bool(forKey: key))
            case .int: settings[key] = .int(defaults.integer(forKey: key))
            case .string: defaults.string(forKey: key).map { settings[key] = .string($0) }
            }
        }
        return settings
    }

    // MARK: - Restauration

    /// Remplace toutes les données par celles de la sauvegarde, en un seul enregistrement :
    /// en cas d'échec, rien n'est modifié.
    static func replaceAll(in context: ModelContext, with payload: BackupPayload) throws {
        do {
            for line in try context.fetch(FetchDescriptor<SaleLine>()) { context.delete(line) }
            for sale in try context.fetch(FetchDescriptor<Sale>()) { context.delete(sale) }
            for lot in try context.fetch(FetchDescriptor<VestLot>()) { context.delete(lot) }
            for grant in try context.fetch(FetchDescriptor<Grant>()) { context.delete(grant) }
            for action in try context.fetch(FetchDescriptor<CorporateAction>()) { context.delete(action) }
            for profile in try context.fetch(FetchDescriptor<TaxYearProfile>()) { context.delete(profile) }
            for parameters in try context.fetch(FetchDescriptor<TaxYearParameters>()) { context.delete(parameters) }

            var lotsByID: [UUID: VestLot] = [:]
            for record in payload.grants {
                let grant = Grant(grantDate: record.grantDate, sharesGranted: record.sharesGranted.value,
                                  grantNumber: record.grantNumber, note: record.note)
                grant.uuid = record.uuid
                context.insert(grant)
                for lotRecord in record.lots {
                    let lot = VestLot(vestDate: lotRecord.vestDate, rawQuantity: lotRecord.rawQuantity.value,
                                      fmvUSD: lotRecord.fmvUSD?.value, eurPerUsd: lotRecord.eurPerUsd?.value)
                    lot.uuid = lotRecord.uuid
                    lot.fxSourceRaw = lotRecord.fxSource
                    context.insert(lot)
                    lot.grant = grant
                    lotsByID[lot.uuid] = lot
                }
            }

            for record in payload.sales {
                let sale = Sale(saleDate: record.saleDate, priceUSD: record.priceUSD.value,
                                eurPerUsd: record.eurPerUsd.value)
                sale.uuid = record.uuid
                sale.fxSourceRaw = record.fxSource
                sale.feesUSD = record.feesUSD.value
                sale.otherFeesEUR = record.otherFeesEUR.value
                sale.note = record.note
                sale.broker = record.broker ?? ""
                sale.repatriationEurPerUsd = record.repatriationEurPerUsd?.value
                sale.repatriationDate = record.repatriationDate
                context.insert(sale)
                for lineRecord in record.lines {
                    let line = SaleLine(rawQuantity: lineRecord.rawQuantity.value)
                    line.uuid = lineRecord.uuid
                    context.insert(line)
                    line.sale = sale
                    line.lot = lineRecord.lotUUID.flatMap { lotsByID[$0] }
                }
            }

            for record in payload.corporateActions {
                let action = CorporateAction(date: record.date, ratio: record.ratio.value, note: record.note)
                action.uuid = record.uuid
                context.insert(action)
            }

            for record in payload.taxProfiles {
                let profile = TaxYearProfile(year: record.year)
                profile.netTaxableIncome = record.netTaxableIncome.value
                profile.parts = record.parts.value
                profile.isCouple = record.isCouple
                profile.carriedLosses = record.carriedLosses.value
                profile.taxReductions = record.taxReductions.value
                profile.taxCredits = record.taxCredits.value
                profile.withholdingPaid = record.withholdingPaid.value
                profile.priorIncome1 = record.priorIncome1?.value
                profile.priorIncome2 = record.priorIncome2?.value
                profile.priorIncome3 = record.priorIncome3?.value
                profile.boxesData = record.boxesData
                profile.children = record.children
                profile.advanceReceived = record.advanceReceived.value
                profile.priorReferenceIncome1 = record.priorReferenceIncome1?.value
                profile.priorReferenceIncome2 = record.priorReferenceIncome2?.value
                profile.noticeData = record.noticeData
                context.insert(profile)
            }

            for record in payload.taxParameters {
                let parameters = TaxYearParameters(rules: TaxRules.defaults(for: record.year))
                parameters.year = record.year
                parameters.rulesData = record.rulesData
                parameters.updatedAt = record.updatedAt
                context.insert(parameters)
            }

            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Réécrit les réglages sauvegardés. Les écrans qui lisent `@AppStorage` suivent d'eux-mêmes ;
    /// `AppPreferences` est relu ensuite.
    static func applySettings(_ settings: [String: SettingValue]) {
        let defaults = UserDefaults.standard
        let allowed = Set(settingKeys.map(\.key))
        for (key, value) in settings where allowed.contains(key) {
            switch value {
            case .bool(let flag): defaults.set(flag, forKey: key)
            case .int(let number): defaults.set(number, forKey: key)
            case .string(let text): defaults.set(text, forKey: key)
            }
        }
    }
}
