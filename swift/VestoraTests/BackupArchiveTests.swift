import Foundation
import Testing

/// Itérations réduites : la vraie valeur (600 000) rendrait les tests lents.
private let fastIterations: UInt32 = 1_000

private func samplePayload() -> BackupPayload {
    let lotID = UUID()
    return BackupPayload(
        createdAt: day(2026, 11, 4),
        appVersion: "0.1.0",
        grants: [
            .init(uuid: UUID(), grantNumber: "G-1", grantDate: day(2022, 3, 15),
                  sharesGranted: ExactDecimal(dec("400")), note: "Attribution 2022",
                  lots: [
                      .init(uuid: lotID, vestDate: day(2023, 3, 15), rawQuantity: ExactDecimal(dec("100")),
                            fmvUSD: ExactDecimal(dec("123.4567")), eurPerUsd: ExactDecimal(dec("0.9312345678901234567")),
                            fxSource: "ecb"),
                  ]),
        ],
        sales: [
            .init(uuid: UUID(), saleDate: day(2025, 6, 2), priceUSD: ExactDecimal(dec("250.1")),
                  eurPerUsd: ExactDecimal(dec("0.88")), fxSource: "manual",
                  feesUSD: ExactDecimal(dec("4.95")), otherFeesEUR: ExactDecimal(dec("12")), note: "",
                  broker: "Broker A",
                  repatriationEurPerUsd: nil, repatriationDate: nil,
                  lines: [.init(uuid: UUID(), rawQuantity: ExactDecimal(dec("40")), lotUUID: lotID)]),
        ],
        settings: ["appearance.mode": .string("dark"), "security.lockEnabled": .bool(true),
                   "market.refreshMinutes": .int(5)]
    )
}

@Suite("Sauvegarde chiffrée")
struct BackupArchiveTests {
    @Test func allerRetourAvecLeBonMotDePasse() throws {
        let payload = samplePayload()
        let data = try BackupArchive.seal(payload, password: "correct horse", iterations: fastIterations)
        #expect(try BackupArchive.open(data, password: "correct horse") == payload)
    }

    @Test func lesDecimauxGardentToutesLeursDecimales() throws {
        let data = try BackupArchive.seal(samplePayload(), password: "pw", iterations: fastIterations)
        let restored = try BackupArchive.open(data, password: "pw")
        #expect(restored.grants[0].lots[0].eurPerUsd?.value == dec("0.9312345678901234567"))
    }

    @Test func mauvaisMotDePasseRefuse() throws {
        let data = try BackupArchive.seal(samplePayload(), password: "un", iterations: fastIterations)
        #expect(throws: BackupError.wrongPasswordOrDamaged) {
            try BackupArchive.open(data, password: "deux")
        }
    }

    @Test func fichierModifieRefuse() throws {
        var data = try BackupArchive.seal(samplePayload(), password: "pw", iterations: fastIterations)
        data[data.count - 20] ^= 0x01
        #expect(throws: BackupError.wrongPasswordOrDamaged) {
            try BackupArchive.open(data, password: "pw")
        }
    }

    @Test func enTeteModifieRefuse() throws {
        var data = try BackupArchive.seal(samplePayload(), password: "pw", iterations: fastIterations)
        data[20] ^= 0x01 // dans le sel
        #expect(throws: BackupError.wrongPasswordOrDamaged) {
            try BackupArchive.open(data, password: "pw")
        }
    }

    @Test func leContenuNApparaitPasEnClair() throws {
        let data = try BackupArchive.seal(samplePayload(), password: "pw", iterations: fastIterations)
        #expect(data.range(of: Data("Attribution 2022".utf8)) == nil)
        #expect(data.range(of: Data("G-1".utf8)) == nil)
    }

    @Test func deuxArchivesDuMemeContenuDiffèrent() throws {
        let payload = samplePayload()
        let first = try BackupArchive.seal(payload, password: "pw", iterations: fastIterations)
        let second = try BackupArchive.seal(payload, password: "pw", iterations: fastIterations)
        #expect(first != second)
    }

    @Test func fichierQuelconqueRefuse() {
        #expect(throws: BackupError.notAnArchive) {
            try BackupArchive.open(Data("bonjour, ceci n'est pas une archive".utf8), password: "pw")
        }
    }

    @Test func motDePasseVideRefuse() {
        #expect(throws: BackupError.emptyPassword) {
            try BackupArchive.seal(samplePayload(), password: "", iterations: fastIterations)
        }
    }

    @Test func motDePasseNormalise() throws {
        let composed = "caf\u{E9}"
        let decomposed = "cafe\u{301}"
        let data = try BackupArchive.seal(samplePayload(), password: composed, iterations: fastIterations)
        #expect(throws: Never.self) { try BackupArchive.open(data, password: decomposed) }
    }

    @Test func versionFutureRefusee() throws {
        var payload = samplePayload()
        payload.formatVersion = BackupPayload.currentVersion + 1
        let data = try BackupArchive.seal(payload, password: "pw", iterations: fastIterations)
        #expect(throws: BackupError.newerFormat) {
            try BackupArchive.open(data, password: "pw")
        }
    }

    @Test func empreinteIndependanteDeLaDate() {
        var other = samplePayload()
        let payload = other
        other.createdAt = day(2027, 1, 1)
        other.appVersion = "9.9"
        #expect(other.fingerprint == payload.fingerprint)
        other.grants[0].note = "modifiée"
        #expect(other.fingerprint != payload.fingerprint)
    }

    @Test func resume() {
        let summary = samplePayload().summary
        #expect(summary.grants == 1)
        #expect(summary.lots == 1)
        #expect(summary.sales == 1)
        #expect(summary.settings == 3)
    }
}

@Suite("Nommage et rotation des sauvegardes")
struct BackupNamingTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    @Test func nomEtDateAllerRetour() {
        let date = Date(timeIntervalSince1970: 1_793_800_212) // seconde entière
        let name = BackupNaming.fileName(for: date, timeZone: paris)
        #expect(name.hasPrefix("Vestora ") && name.hasSuffix(".vestora"))
        #expect(BackupNaming.date(fromFileName: name, timeZone: paris) == date)
    }

    @Test func mentionApresLaDate() {
        let date = Date(timeIntervalSince1970: 1_793_800_212)
        let name = BackupNaming.fileName(for: date, note: "avant restauration", timeZone: paris)
        #expect(name.hasSuffix(" avant restauration.vestora"))
        #expect(BackupNaming.date(fromFileName: name, timeZone: paris) == date)
    }

    @Test func fichierResteDansICloud() {
        let name = ".Vestora 2026-11-04 15-30-12.vestora.icloud"
        #expect(BackupNaming.archiveName(fromFileName: name) == "Vestora 2026-11-04 15-30-12.vestora")
        #expect(BackupNaming.date(fromFileName: name, timeZone: paris) != nil)
    }

    @Test func autresFichiersIgnores() {
        #expect(BackupNaming.date(fromFileName: "Notes.txt") == nil)
        #expect(BackupNaming.date(fromFileName: "Vestora export.vestora") == nil)
        #expect(BackupNaming.date(fromFileName: ".DS_Store") == nil)
    }

    @Test func rotationGardeLesPlusRecentes() {
        let files = (1...35).map { (id: $0, date: day(2026, 1, $0 <= 31 ? $0 : 31).addingTimeInterval(Double($0))) }
        let deleted = BackupRotation.filesToDelete(files.shuffled(), keep: 30)
        #expect(deleted == [1, 2, 3, 4, 5])
    }

    @Test func rotationSousLaLimite() {
        let files = (1...3).map { (id: $0, date: day(2026, 1, $0)) }
        #expect(BackupRotation.filesToDelete(files, keep: 30).isEmpty)
    }
}
