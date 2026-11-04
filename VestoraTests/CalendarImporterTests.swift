import Foundation
import Testing

/// Extrait fictif au format du classeur « Suivi RSUs » exporté en CSV :
/// en-tête sur plusieurs lignes, cellules fusionnées vides, montants avec symboles, lots à venir à zéro.
private let sampleCSV = """
;;;;;;;;;;
"Date \nd'attribution";Grant ID;"Date \nd'acquisition";Taux de change;Nombre d'actions;;Valeur d'acquisition;;"Gain\nd'acquisition (€)";Vendable;Date de vente
;;;;;;Dollar;Euro;;;
15/03/2021;111111;15/03/2022;0,9000 €;1 000;250;$60,00;54,00 €;13 500,00 €;Déjà vendues;22/08/2024
;;15/06/2022;0,9500 €;;250;$50,00;47,50 €;11 875,00 €;;
;;15/09/2022;1,0000 €;;250;$50,00;50,00 €;12 500,00 €;Déjà vendues;15/05/2025
;;15/12/2022;0,9400 €;;250;$56,00;52,64 €;13 160,00 €;Oui;
15/12/2024;222222;15/12/2025;0,8508 €;100;25;$339,81;289,13 €;7 228,25 €;15/12/2026;
;;15/03/2026;0,8712 €;;25;$324,92;283,07 €;7 076,75 €;;
;;15/06/2026;0,0000 €;;25;$0,00;0,00 €;0,00 €;;
;;15/09/2026;0,0000 €;;24;$0,00;0,00 €;0,00 €;;
;;;;;;;;;;
"""

@Suite("Import CSV")
struct CalendarImporterTests {
    @Test func lectureDesNombres() {
        #expect(CalendarImporter.parseNumber("0,8247 €") == dec("0.8247"))
        #expect(CalendarImporter.parseNumber("$47,07") == dec("47.07"))
        #expect(CalendarImporter.parseNumber("2 400") == 2400)
        #expect(CalendarImporter.parseNumber("2\u{202F}400") == 2400)
        #expect(CalendarImporter.parseNumber("29 892,88 €") == dec("29892.88"))
        #expect(CalendarImporter.parseNumber("1,234.56") == dec("1234.56"))
        #expect(CalendarImporter.parseNumber("1.234,56") == dec("1234.56"))
        #expect(CalendarImporter.parseNumber("Oui") == nil)
    }

    @Test func lectureDesDates() {
        #expect(CalendarImporter.parseDate("15/03/2026") == day(2026, 3, 15))
        #expect(CalendarImporter.parseDate("2026-03-15") == day(2026, 3, 15))
        #expect(CalendarImporter.parseDate("31/02/2026") == nil)
        #expect(CalendarImporter.parseDate("Oui") == nil)
    }

    @Test func cellulesEntreGuillemetsSurPlusieursLignes() {
        let rows = CalendarImporter.parseRows("\"a\nb\";c\n\"d \"\"e\"\"\";f\n", delimiter: ";")
        #expect(rows == [["a\nb", "c"], ["d \"e\"", "f"]])
    }

    @Test func detectionDuSeparateur() {
        #expect(CalendarImporter.detectDelimiter(sampleCSV) == ";")
        #expect(CalendarImporter.detectDelimiter("a,b,c\n1,2,3\n") == ",")
    }

    @Test func attributionsEtLots() throws {
        let plan = try CalendarImporter.parse(sampleCSV)
        #expect(plan.grants.count == 2)

        let first = plan.grants[0]
        #expect(first.grantNumber == "111111")
        #expect(first.grantDate == day(2021, 3, 15))
        #expect(first.totalShares == 1000)
        #expect(first.lots.count == 4)
        #expect(first.lots[0].fmvUSD == 60)
        #expect(first.lots[0].eurPerUsd == dec("0.9"))

        let second = plan.grants[1]
        #expect(second.lots.count == 4)
        #expect(second.lots[2].fmvUSD == nil)
        #expect(second.lots[2].eurPerUsd == nil)
        #expect(plan.pricedLotCount == 6)
    }

    @Test func ventesDeduitesDesCellulesFusionnees() throws {
        let plan = try CalendarImporter.parse(sampleCSV)
        let first = plan.grants[0]
        // « Déjà vendues 22/08/2024 » couvre les deux premiers lots,
        // « Déjà vendues 15/05/2025 » le troisième, « Oui » le quatrième.
        #expect(first.lots.map(\.soldOn) == [day(2024, 8, 22), day(2024, 8, 22), day(2025, 5, 15), nil])
        // Une date dans « Vendable » signifie « cessible à partir de », pas « vendu ».
        #expect(plan.grants[1].lots.allSatisfy { $0.soldOn == nil })

        #expect(plan.sales.count == 2)
        #expect(plan.sales[0].date == day(2024, 8, 22))
        #expect(plan.sales[0].totalQuantity == 500)
        #expect(plan.sales[1].totalQuantity == 250)
    }

    @Test func ecartEntreTotalEtLots() throws {
        let plan = try CalendarImporter.parse(sampleCSV)
        // 25 + 25 + 25 + 24 = 99 pour 100 attribuées.
        #expect(plan.warnings.contains { $0.contains("222222") })
        #expect(!plan.warnings.contains { $0.contains("111111") })
    }

    @Test func fichierSansEnTete() {
        #expect(throws: CalendarImportError.self) {
            try CalendarImporter.parse("a;b;c\n1;2;3\n")
        }
    }
}
